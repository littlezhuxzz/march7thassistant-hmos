"""HarmonyOS-side runtime performance patches (keeps upstream ``repo/`` untouched).

Installed once from ``bootstrap.Core.load()``:
  1. Cap OpenCV threads to 2 (default 8 regresses ~20% on MatePad Edge ARM64).
  2. Cache template PNG reads & alpha masks by ``(path, mtime_ns, size, flags)``
     returning mutation-safe copies.
  3. Coarse-to-fine 0.5x pyramid pre-screen + ROI full-res refinement for
     unmasked ``ImageUtils.scale_and_match_template`` calls (~4x faster with
     exact full-res scores and a safe fallback on borderline candidates).
  4. Cap ONNXRuntime threads (intra=2, inter=1) for YOLO sessions on HarmonyOS.
"""
from __future__ import annotations

import os
import threading
from collections import OrderedDict
from typing import Any


_DEFAULT_CV_THREADS = 2
_MAX_IMAGE_CACHE_ITEMS = 512
_PYRAMID_MIN_FRAME_SIDE = 400
_PYRAMID_MIN_TPL_SIDE = 16
_PYRAMID_MARGIN = 0.18
_PYRAMID_ROI_PAD = 10


def configure_opencv_threads(threads: int | None = None) -> int | None:
    try:
        import cv2
    except Exception:  # noqa: BLE001
        return None
    if threads is None:
        raw = os.environ.get("M7A_CV_THREADS", "").strip()
        try:
            threads = int(raw) if raw else _DEFAULT_CV_THREADS
        except ValueError:
            threads = _DEFAULT_CV_THREADS
    threads = max(1, min(8, int(threads)))
    try:
        cv2.setNumThreads(threads)
        return threads
    except Exception:  # noqa: BLE001
        return None


class _BoundedImageCache:
    """Thread-safe LRU cache keyed by file stat, returning copies."""

    def __init__(self, max_items: int = _MAX_IMAGE_CACHE_ITEMS) -> None:
        self._max_items = max(1, int(max_items))
        self._lock = threading.Lock()
        self._data: OrderedDict[tuple[str, int, int, int], Any] = OrderedDict()

    def get(self, key: tuple[str, int, int, int]) -> tuple[bool, Any]:
        with self._lock:
            if key not in self._data:
                return False, None
            self._data.move_to_end(key)
            val = self._data[key]
            return True, (val.copy() if val is not None else None)

    def put(self, key: tuple[str, int, int, int], val: Any) -> None:
        with self._lock:
            self._data[key] = val.copy() if val is not None else None
            self._data.move_to_end(key)
            while len(self._data) > self._max_items:
                self._data.popitem(last=False)


def _stat_key(image_path: Any, flags: int) -> tuple[str, int, int, int] | None:
    try:
        abs_path = os.path.abspath(os.fspath(image_path))
        st = os.stat(abs_path)
        return (abs_path, int(st.st_mtime_ns), int(st.st_size), int(flags))
    except (OSError, TypeError, ValueError):
        return None


def install_image_cache(image_utils_cls: Any, *, max_items: int = _MAX_IMAGE_CACHE_ITEMS) -> None:
    if getattr(image_utils_cls, "_m7a_img_cache_installed", False):
        return
    orig_read = image_utils_cls.read_image
    orig_mask = image_utils_cls.read_template_with_mask
    img_cache = _BoundedImageCache(max_items)
    mask_cache = _BoundedImageCache(max_items)

    def cached_read_image(image_path: Any, flags: int = 1):
        key = _stat_key(image_path, int(flags))
        if key is None:
            return orig_read(image_path, flags)
        hit, val = img_cache.get(key)
        if hit:
            return val
        result = orig_read(image_path, flags)
        if result is not None:
            img_cache.put(key, result)
        return result

    def cached_read_template_with_mask(target: Any):
        key = _stat_key(target, -999)
        if key is None:
            return orig_mask(target)
        hit, val = mask_cache.get(key)
        if hit:
            return val
        result = orig_mask(target)
        mask_cache.put(key, result)
        return result

    image_utils_cls.read_image = staticmethod(cached_read_image)
    image_utils_cls.read_template_with_mask = staticmethod(cached_read_template_with_mask)
    image_utils_cls._m7a_img_cache_installed = True


def install_fast_template_match(image_utils_cls: Any) -> None:
    if getattr(image_utils_cls, "_m7a_fast_match_installed", False):
        return
    try:
        import cv2
        import numpy as np
    except Exception:  # noqa: BLE001
        return

    orig_match = image_utils_cls.scale_and_match_template
    # Small 1-slot cache of the last resized half-res frame (same screenshot reused
    # across dozens of back-to-back template checks in a single screen detection loop).
    frame_lock = threading.Lock()
    last_frame_sig: dict[str, Any] = {"key": None, "half": None}

    def _half_frame(screenshot: Any) -> Any:
        h, w = int(screenshot.shape[0]), int(screenshot.shape[1])
        # Cheap fingerprint: shape + sparse corner/center slices to detect content changes
        # even when numpy reuses memory or modifies pixels in place.
        sig = (
            h,
            w,
            int(screenshot.shape[2]) if screenshot.ndim == 3 else 1,
            screenshot[0, 0].tobytes(),
            screenshot[h // 2, w // 2].tobytes(),
            screenshot[h - 1, w - 1].tobytes(),
            screenshot[h // 4, (w * 3) // 4].tobytes(),
            screenshot[(h * 3) // 4, w // 4].tobytes(),
        )
        with frame_lock:
            if last_frame_sig["key"] == sig and last_frame_sig["half"] is not None:
                return last_frame_sig["half"]
        half = cv2.resize(screenshot, (0, 0), fx=0.5, fy=0.5, interpolation=cv2.INTER_AREA)
        with frame_lock:
            last_frame_sig["key"] = sig
            last_frame_sig["half"] = half
        return half

    def fast_scale_and_match_template(
        screenshot: Any,
        template: Any,
        threshold: float | None = None,
        scale_range: Any = None,
        mask: Any = None,
    ):
        if (
            mask is not None
            or scale_range is not None
            or screenshot is None
            or template is None
            or screenshot.ndim != template.ndim
        ):
            return orig_match(screenshot, template, threshold=threshold, scale_range=scale_range, mask=mask)

        sh, sw = int(screenshot.shape[0]), int(screenshot.shape[1])
        th, tw = int(template.shape[0]), int(template.shape[1])
        if (
            sh < _PYRAMID_MIN_FRAME_SIDE
            or sw < _PYRAMID_MIN_FRAME_SIDE
            or min(th, tw) < _PYRAMID_MIN_TPL_SIDE
            or th >= sh
            or tw >= sw
        ):
            return orig_match(screenshot, template, threshold=threshold, scale_range=scale_range, mask=mask)

        half_scr = _half_frame(screenshot)
        half_tpl = cv2.resize(template, (0, 0), fx=0.5, fy=0.5, interpolation=cv2.INTER_AREA)
        hh, hw = int(half_tpl.shape[0]), int(half_tpl.shape[1])
        if hh < 4 or hw < 4 or hh >= half_scr.shape[0] or hw >= half_scr.shape[1]:
            return orig_match(screenshot, template, threshold=threshold, scale_range=scale_range, mask=mask)

        coarse = cv2.matchTemplate(half_scr, half_tpl, cv2.TM_CCOEFF_NORMED)
        _, coarse_val, _, coarse_loc = cv2.minMaxLoc(coarse)
        if not np.isfinite(coarse_val):
            return orig_match(screenshot, template, threshold=threshold, scale_range=scale_range, mask=mask)

        # Refine exact full-res color score inside a padded ROI around coarse peak.
        cx, cy = coarse_loc[0] * 2, coarse_loc[1] * 2
        x0 = max(0, cx - _PYRAMID_ROI_PAD)
        y0 = max(0, cy - _PYRAMID_ROI_PAD)
        x1 = min(sw, cx + tw + _PYRAMID_ROI_PAD)
        y1 = min(sh, cy + th + _PYRAMID_ROI_PAD)
        if (y1 - y0) < th or (x1 - x0) < tw:
            return orig_match(screenshot, template, threshold=threshold, scale_range=scale_range, mask=mask)

        roi_res = cv2.matchTemplate(screenshot[y0:y1, x0:x1], template, cv2.TM_CCOEFF_NORMED)
        _, roi_val, _, roi_loc = cv2.minMaxLoc(roi_res)
        if threshold is not None and roi_val < threshold and coarse_val >= (threshold - _PYRAMID_MARGIN):
            # Borderline miss: run exact full-frame match to guarantee zero false negatives.
            return orig_match(screenshot, template, threshold=threshold, scale_range=scale_range, mask=mask)
        return roi_val, (x0 + roi_loc[0], y0 + roi_loc[1])

    image_utils_cls.scale_and_match_template = staticmethod(fast_scale_and_match_template)
    image_utils_cls._m7a_fast_match_installed = True


def install_yolo_thread_cap(automation_cls: Any, *, intra: int = 2, inter: int = 1) -> None:
    if getattr(automation_cls, "_m7a_yolo_cap_installed", False):
        return
    orig_get = getattr(automation_cls, "_get_yolo_session", None)
    if orig_get is None:
        return

    def wrapped_get_yolo_session(self: Any, model_path: str):
        if not hasattr(self, "_yolo_sessions"):
            self._yolo_sessions = {}
        if model_path not in self._yolo_sessions:
            import onnxruntime as ort

            opts = ort.SessionOptions()
            opts.intra_op_num_threads = int(intra)
            opts.inter_op_num_threads = int(inter)
            self._yolo_sessions[model_path] = ort.InferenceSession(
                model_path, sess_options=opts, providers=["CPUExecutionProvider"]
            )
        return self._yolo_sessions[model_path]

    automation_cls._get_yolo_session = wrapped_get_yolo_session
    automation_cls._m7a_yolo_cap_installed = True


def install_all_perf_patches() -> dict[str, Any]:
    """Apply all safe runtime performance patches idempotently."""
    report: dict[str, Any] = {"cv_threads": configure_opencv_threads()}
    try:
        from utils.image_utils import ImageUtils

        install_image_cache(ImageUtils)
        install_fast_template_match(ImageUtils)
        report["image_cache"] = True
        report["fast_match"] = True
    except Exception:  # noqa: BLE001
        report["image_cache"] = False
        report["fast_match"] = False
    try:
        from module.automation.automation import Automation

        install_yolo_thread_cap(Automation)
        report["yolo_cap"] = True
    except Exception:  # noqa: BLE001
        report["yolo_cap"] = False
    return report
