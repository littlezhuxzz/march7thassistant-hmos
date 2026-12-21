"""HarmonyOS OCR backend selector: MindSpore Lite NPU / Core Vision Kit / ONNX CPU.

Keeps upstream ``repo/`` untouched by wrapping ``module.ocr.ocr`` at runtime.
Supports hot-switching between:
  * ``mslite_npu``: full-chain PP-OCRv4 on Kirin NPU via MindSpore Lite Kit + NNRt
  * ``core_vision``: HarmonyOS Core Vision Kit (``textRecognition``)
  * ``onnx_cpu``: RapidOCR (ONNXRuntime CPU)

Automatically falls back to RapidOCR (ONNX CPU) when an accelerated backend is
unavailable or raises at runtime.
"""
from __future__ import annotations

import math
import os
import threading
import time
from pathlib import Path
from typing import Any

import numpy as np
from PIL import Image

from .host_http import DEFAULT_HOST_TOKEN, DEFAULT_HOST_URL, HostClient

CORE_VISION_MODE = "core_vision_kit"
MSLITE_NPU_MODE = "mslite_npu"
ONNX_CPU_MODE = "onnx_cpu"
MIN_CORE_VISION_SIDE = 128
MAX_CORE_VISION_ASPECT = 9.0
MAX_CORE_VISION_WIDTH = 9999
MAX_CORE_VISION_HEIGHT = 15209


class CoreVisionError(RuntimeError):
    """Raised when Core Vision Kit OCR initialization or inference fails."""


def parse_ocr_engine_mode(raw: Any) -> str | None:
    if not isinstance(raw, str):
        return None
    value = raw.strip().lower()
    if value in ("mslite_npu", "mslite", "ppocr_npu", "ppocrv4_npu", "mindspore", "mindspore_npu"):
        return "mslite_npu"
    if value in ("core_vision", "core_vision_kit", "corevision", "cvk", "hybrid"):
        return "core_vision"
    if value in ("onnx_cpu", "onnx", "cpu", "rapidocr"):
        return "onnx_cpu"
    return None


def normalize_ocr_engine_mode(raw: str | None = None) -> str:
    parsed = parse_ocr_engine_mode(raw if raw is not None else os.environ.get("M7A_OCR_ENGINE", ""))
    return parsed if parsed is not None else "onnx_cpu"


def _to_rgba_array(img: Any) -> np.ndarray:
    """Convert PIL Image / path / numpy ndarray (RGB/RGBA/L) to contiguous RGBA uint8."""
    if isinstance(img, Image.Image):
        rgba = img.convert("RGBA") if img.mode != "RGBA" else img
        return np.ascontiguousarray(np.asarray(rgba, dtype=np.uint8))
    if isinstance(img, (str, os.PathLike)):
        with Image.open(os.path.abspath(img)) as opened:
            rgba = opened.convert("RGBA")
            return np.ascontiguousarray(np.asarray(rgba, dtype=np.uint8))
    arr = np.asarray(img)
    if arr.ndim == 2:
        pil = Image.fromarray(arr.astype(np.uint8, copy=False), mode="L").convert("RGBA")
        return np.ascontiguousarray(np.asarray(pil, dtype=np.uint8))
    if arr.ndim != 3:
        raise CoreVisionError(f"unsupported image shape: {arr.shape}")
    if arr.shape[2] == 4:
        return np.ascontiguousarray(arr.astype(np.uint8, copy=False))
    if arr.shape[2] == 3:
        h, w, _ = arr.shape
        out = np.empty((h, w, 4), dtype=np.uint8)
        out[:, :, :3] = arr
        out[:, :, 3] = 255
        return out
    raise CoreVisionError(f"unsupported channel count: {arr.shape}")


def prepare_image_for_core_vision(
    rgba: np.ndarray,
    *,
    min_side: int = MIN_CORE_VISION_SIDE,
    max_aspect: float = MAX_CORE_VISION_ASPECT,
) -> tuple[np.ndarray, float, int, int, int, int]:
    """Ensure image satisfies Core Vision Kit limits (>100px, aspect <10:1).

    Returns ``(prepared_rgba, scale, pad_left, pad_top, orig_w, orig_h)``.
    Edge-pixel replication avoids harsh white/black borders on dark/light game UI.
    """
    orig_h, orig_w = int(rgba.shape[0]), int(rgba.shape[1])
    if orig_w <= 0 or orig_h <= 0:
        raise CoreVisionError(f"empty image: {orig_w}x{orig_h}")

    scale = 1.0
    working = rgba
    # Upscale tiny single-line digit crops before padding so text stays sharp.
    if min(orig_w, orig_h) < 72 and max(orig_w, orig_h) * 2 <= 4096:
        scale = 2.0
        new_w = max(1, int(round(orig_w * scale)))
        new_h = max(1, int(round(orig_h * scale)))
        pil = Image.fromarray(rgba, mode="RGBA").resize((new_w, new_h), resample=Image.BICUBIC)
        working = np.ascontiguousarray(np.asarray(pil, dtype=np.uint8))

    cur_h, cur_w = int(working.shape[0]), int(working.shape[1])
    target_w = max(cur_w, min_side, int(math.ceil(cur_h / max_aspect)))
    target_h = max(cur_h, min_side, int(math.ceil(cur_w / max_aspect)))

    if target_w > MAX_CORE_VISION_WIDTH or target_h > MAX_CORE_VISION_HEIGHT:
        shrink = min(MAX_CORE_VISION_WIDTH / float(target_w), MAX_CORE_VISION_HEIGHT / float(target_h))
        if shrink < 1.0:
            scale *= shrink
            new_w = max(1, int(round(orig_w * scale)))
            new_h = max(1, int(round(orig_h * scale)))
            pil = Image.fromarray(rgba, mode="RGBA").resize((new_w, new_h), resample=Image.BILINEAR)
            working = np.ascontiguousarray(np.asarray(pil, dtype=np.uint8))
            cur_h, cur_w = int(working.shape[0]), int(working.shape[1])
            target_w = min(MAX_CORE_VISION_WIDTH, max(cur_w, min_side, int(math.ceil(cur_h / max_aspect))))
            target_h = min(MAX_CORE_VISION_HEIGHT, max(cur_h, min_side, int(math.ceil(cur_w / max_aspect))))

    pad_w = max(0, target_w - cur_w)
    pad_h = max(0, target_h - cur_h)
    pad_left = pad_w // 2
    pad_right = pad_w - pad_left
    pad_top = pad_h // 2
    pad_bottom = pad_h - pad_top

    if pad_w > 0 or pad_h > 0:
        working = np.ascontiguousarray(
            np.pad(working, ((pad_top, pad_bottom), (pad_left, pad_right), (0, 0)), mode="edge")
        )
    return working, scale, pad_left, pad_top, orig_w, orig_h


def unmap_box(
    raw_box: Any,
    scale: float,
    pad_left: int,
    pad_top: int,
    orig_w: int,
    orig_h: int,
) -> list[list[float]]:
    if not isinstance(raw_box, list) or len(raw_box) < 4:
        return [[0.0, 0.0], [float(orig_w), 0.0], [float(orig_w), float(orig_h)], [0.0, float(orig_h)]]
    inv = 1.0 / scale if scale > 0 else 1.0
    points: list[list[float]] = []
    for pt in raw_box[:4]:
        try:
            x = (float(pt[0]) - pad_left) * inv
            y = (float(pt[1]) - pad_top) * inv
        except (TypeError, ValueError, IndexError):
            x, y = 0.0, 0.0
        x = max(0.0, min(float(orig_w), x))
        y = max(0.0, min(float(orig_h), y))
        points.append([x, y])
    return points


class CoreVisionOcrClient:
    """Thread-safe loopback client for HostOcr (/ocr/init, /ocr, /ocr/status)."""

    def __init__(
        self,
        *,
        host_url: str | None = None,
        token: str | None = None,
        files_dir: str | None = None,
        timeout: float = 10.0,
        fallback_on_empty: bool = False,
        client: HostClient | None = None,
    ) -> None:
        self.client = client or HostClient(
            base_url=host_url or os.environ.get("M7A_HOST_URL", DEFAULT_HOST_URL),
            token=token if token is not None else os.environ.get("M7A_HOST_TOKEN", DEFAULT_HOST_TOKEN),
            default_timeout=timeout,
        )
        base_files = files_dir or os.environ.get("PYEMBED_FILES_DIR") or os.environ.get("M7A_DATA_DIR") or ""
        self.tmp_dir = Path(base_files) / "tmp" if base_files else None
        self.tmp_path = (self.tmp_dir / "m7a_ocr_input.rgba") if self.tmp_dir is not None else None
        self.timeout = float(timeout)
        self.fallback_on_empty = bool(fallback_on_empty)
        self.ready = False
        self.supported_languages: list[str] = []
        self.last_error: str | None = None
        self.last_stats: dict[str, Any] = {}
        self._lock = threading.Lock()

    def init_service(self) -> dict[str, Any]:
        with self._lock:
            res = self.client.request_json("POST", "/ocr/init", {}, timeout=max(5.0, self.timeout))
            if res.get("ok") is True:
                self.ready = True
                langs = res.get("supportedLanguages")
                self.supported_languages = list(langs) if isinstance(langs, list) else []
                self.last_error = None
                return res
            self.ready = False
            self.last_error = str(res.get("error") or res.get("message") or res.get("code") or "ocr_init_failed")
            raise CoreVisionError(f"Core Vision Kit init failed: {self.last_error}")

    def status(self) -> dict[str, Any]:
        return self.client.request_json("GET", "/ocr/status", timeout=3.0)

    def recognize(self, img: Any, *, direction_detection: bool = False) -> list[dict[str, Any]]:
        if self.tmp_path is None or self.tmp_dir is None:
            raise CoreVisionError("PYEMBED_FILES_DIR/M7A_DATA_DIR is not set for CoreVisionOcrClient")
        rgba = _to_rgba_array(img)
        prepared, scale, pad_left, pad_top, orig_w, orig_h = prepare_image_for_core_vision(rgba)
        h, w, _ = prepared.shape
        payload = {
            "path": str(self.tmp_path),
            "format": "rgba",
            "width": w,
            "height": h,
            "directionDetection": bool(direction_detection),
        }
        with self._lock:
            self.tmp_dir.mkdir(parents=True, exist_ok=True)
            stage_tmp = self.tmp_path.with_name(self.tmp_path.name + ".tmp")
            with open(stage_tmp, "wb") as fh:
                fh.write(prepared.tobytes())
            os.replace(stage_tmp, self.tmp_path)
            t0 = time.monotonic()
            res = self.client.request_json("POST", "/ocr", payload, timeout=self.timeout)
            roundtrip_ms = round((time.monotonic() - t0) * 1000.0, 2)

        if res.get("ok") is not True:
            err = str(res.get("error") or res.get("message") or res.get("code") or "ocr_failed")
            self.last_error = err
            raise CoreVisionError(f"Core Vision Kit /ocr failed: {err}")

        self.ready = True
        self.last_error = None
        self.last_stats = {
            "width": w,
            "height": h,
            "orig_width": orig_w,
            "orig_height": orig_h,
            "scale": scale,
            "decode_ms": res.get("decodeMs"),
            "infer_ms": res.get("inferMs"),
            "elapsed_ms": res.get("elapsedMs"),
            "roundtrip_ms": roundtrip_ms,
        }
        raw_lines = res.get("lines") or []
        out: list[dict[str, Any]] = []
        for item in raw_lines:
            if not isinstance(item, dict):
                continue
            txt = str(item.get("txt") or "").strip()
            if not txt:
                continue
            box = unmap_box(item.get("box"), scale, pad_left, pad_top, orig_w, orig_h)
            # Core Vision Kit does not expose a confidence score field.
            out.append({"box": box, "txt": txt, "score": 1.0})
        return out


def install_core_vision_ocr(
    ocr_obj: Any,
    cv_client: CoreVisionOcrClient,
    *,
    mslite_client: Any = None,
    mslite_builder: Any = None,
    runtime_params: Any = None,
    logger: Any = None,
    prefer_core_vision: bool = True,
    preferred_mode: str | None = None,
) -> CoreVisionOcrClient:
    """Attach switchable HarmonyOS OCR backends onto a repo ``OCR`` instance.

    Modes:
      * ``mslite_npu`` — PP-OCRv4 via MindSpore Lite Kit + NNRt (Kirin NPU)
      * ``core_vision`` — HarmonyOS Core Vision Kit (``textRecognition``)
      * ``onnx_cpu`` — RapidOCR (ONNXRuntime CPU)

    Calling this again updates the preferred mode and clients idempotently.
    """
    target_mode = (
        normalize_ocr_engine_mode(preferred_mode)
        if preferred_mode is not None
        else ("core_vision" if prefer_core_vision else "onnx_cpu")
    )

    if getattr(ocr_obj, "_m7a_cv_installed", False):
        ocr_obj._m7a_preferred_mode = target_mode
        ocr_obj._m7a_cv_preferred = target_mode == "core_vision"
        if mslite_client is not None:
            ocr_obj._m7a_mslite_client = mslite_client
        if mslite_builder is not None:
            ocr_obj._m7a_mslite_builder = mslite_builder
        if runtime_params is not None:
            ocr_obj._m7a_cv_runtime_params = runtime_params
        return getattr(ocr_obj, "_m7a_cv_client")

    orig_instance_ocr = ocr_obj.instance_ocr
    orig_infer = ocr_obj._infer
    orig_exit_ocr = ocr_obj.exit_ocr
    log = logger or getattr(ocr_obj, "logger", None)

    ocr_obj._m7a_cv_installed = True
    ocr_obj._m7a_cv_client = cv_client
    ocr_obj._m7a_mslite_client = mslite_client
    ocr_obj._m7a_mslite_builder = mslite_builder
    ocr_obj._m7a_mslite_instance = None
    ocr_obj._m7a_mslite_active = False
    ocr_obj._m7a_preferred_mode = target_mode
    ocr_obj._m7a_cv_preferred = target_mode == "core_vision"
    ocr_obj._m7a_cv_active = False
    ocr_obj._m7a_cv_runtime_params = runtime_params
    ocr_obj._m7a_cv_onnx_ready = False
    ocr_obj._m7a_orig_instance_ocr = orig_instance_ocr
    ocr_obj._m7a_orig_infer = orig_infer
    ocr_obj._m7a_orig_exit_ocr = orig_exit_ocr

    def _warn(msg: str) -> None:
        if log is not None and hasattr(log, "warning"):
            try:
                log.warning(msg)
            except Exception:
                pass

    def _info(msg: str) -> None:
        if log is not None and hasattr(log, "info"):
            try:
                log.info(msg)
            except Exception:
                pass

    def _fallback_to_onnx(log_level: str = "error", force_cpu: bool = False) -> None:
        ocr_obj._m7a_cv_active = False
        ocr_obj._m7a_mslite_active = False
        if ocr_obj.ocr is None or ocr_obj.ocr is getattr(ocr_obj, "_m7a_mslite_instance", None):
            ocr_obj.ocr = None
            orig_instance_ocr(
                log_level=log_level,
                force_cpu=force_cpu,
                force_onnx=True,
                runtime_params=getattr(ocr_obj, "_m7a_cv_runtime_params", None),
            )
        ocr_obj._m7a_cv_onnx_ready = (
            ocr_obj.ocr is not None and ocr_obj.ocr is not getattr(ocr_obj, "_m7a_mslite_instance", None)
        )

    def _build_mslite_instance() -> Any:
        ms_cli = getattr(ocr_obj, "_m7a_mslite_client", None)
        if ms_cli is None:
            raise RuntimeError("MindSpore Lite client is not configured")
        if not getattr(ms_cli, "ready", False):
            ms_cli.init_service()
        inst = getattr(ocr_obj, "_m7a_mslite_instance", None)
        if inst is None:
            builder = getattr(ocr_obj, "_m7a_mslite_builder", None)
            if builder is None:
                from .mslite_ocr import build_mslite_rapidocr

                builder = build_mslite_rapidocr
            inst = builder(getattr(ocr_obj, "_m7a_cv_runtime_params", None), ms_cli)
            ocr_obj._m7a_mslite_instance = inst
        return inst

    def wrapped_instance_ocr(
        log_level: str = "error",
        force_cpu: bool = False,
        force_onnx: bool = False,
        *,
        runtime_params: Any = None,
        ncnn_config: Any = None,
    ) -> None:
        if runtime_params is not None:
            ocr_obj._m7a_cv_runtime_params = runtime_params
        pref = getattr(ocr_obj, "_m7a_preferred_mode", "core_vision" if getattr(ocr_obj, "_m7a_cv_preferred", False) else "onnx_cpu")

        if pref == "mslite_npu":
            try:
                inst = _build_mslite_instance()
                ms_cli = getattr(ocr_obj, "_m7a_mslite_client", None)
                ocr_obj.ocr = inst
                ocr_obj._m7a_cv_active = False
                ocr_obj._m7a_mslite_active = True
                ocr_obj._m7a_cv_onnx_ready = False
                ocr_obj._use_dml = False
                ocr_obj._using_openvino = False
                ocr_obj._using_ncnn = False
                ocr_obj._resolved_mode = str(getattr(ms_cli, "mode", None) or MSLITE_NPU_MODE)
                if hasattr(ocr_obj, "_load_thresholds"):
                    ocr_obj._load_thresholds()
                return
            except Exception as exc:  # noqa: BLE001
                _warn(f"MindSpore Lite NPU OCR 不可用，已回退 ONNXRuntime(CPU)：{exc}")
                _fallback_to_onnx(log_level=log_level, force_cpu=force_cpu)
                return

        if pref == "core_vision":
            # Note: android_task.py always passes force_onnx=True when ncnn is absent;
            # keep Core Vision Kit primary unless its own init fails.
            try:
                if not cv_client.ready:
                    cv_client.init_service()
                ocr_obj._m7a_cv_active = True
                ocr_obj._m7a_mslite_active = False
                ocr_obj._use_dml = False
                ocr_obj._using_openvino = False
                ocr_obj._using_ncnn = False
                ocr_obj._resolved_mode = CORE_VISION_MODE
                if hasattr(ocr_obj, "_load_thresholds"):
                    ocr_obj._load_thresholds()
                return
            except Exception as exc:  # noqa: BLE001
                _warn(f"Core Vision Kit 不可用，已回退 ONNXRuntime(CPU)：{exc}")
                _fallback_to_onnx(log_level=log_level, force_cpu=force_cpu)
                return

        _fallback_to_onnx(log_level=log_level, force_cpu=force_cpu)

    def wrapped_infer(img: Any, recognition_only: bool = False) -> Any:
        pref = getattr(ocr_obj, "_m7a_preferred_mode", "core_vision" if getattr(ocr_obj, "_m7a_cv_preferred", False) else "onnx_cpu")

        if pref == "mslite_npu" and getattr(ocr_obj, "_m7a_mslite_active", False):
            try:
                return orig_infer(img, recognition_only)
            except Exception as exc:  # noqa: BLE001
                _warn(f"MindSpore Lite NPU OCR 推理失败，回退 ONNXRuntime(CPU)：{exc}")
                _fallback_to_onnx()
                return orig_infer(img, recognition_only)

        if (
            recognition_only
            or pref != "core_vision"
            or not getattr(ocr_obj, "_m7a_cv_active", False)
        ):
            _fallback_to_onnx()
            return orig_infer(img, recognition_only)

        try:
            results = cv_client.recognize(img)
            if not results and cv_client.fallback_on_empty:
                _info("Core Vision Kit 未检出文字，尝试 ONNXRuntime(CPU) 兜底")
                _fallback_to_onnx()
                return orig_infer(img, False)
            return results
        except Exception as exc:  # noqa: BLE001
            _warn(f"Core Vision Kit 推理失败，回退 ONNXRuntime(CPU)：{exc}")
            _fallback_to_onnx()
            return orig_infer(img, False)

    def wrapped_exit_ocr() -> None:
        if getattr(ocr_obj, "_m7a_mslite_active", False):
            # Keep resident NPU models alive across tasks to avoid ~1.5s rebuilds.
            if getattr(ocr_obj, "ocr_count", 0) > 0:
                avg_time = ocr_obj.ocr_time / ocr_obj.ocr_count
                if log is not None and hasattr(log, "debug"):
                    try:
                        log.debug(
                            f"共执行 {ocr_obj.ocr_count} 次 OCR（{ocr_obj._resolved_mode}），平均用时 {avg_time:.2f} 秒"
                        )
                    except Exception:
                        pass
                ocr_obj.ocr_time = 0.0
                ocr_obj.ocr_count = 0
            return
        had_onnx = ocr_obj.ocr is not None and ocr_obj.ocr is not getattr(ocr_obj, "_m7a_mslite_instance", None)
        ocr_obj._m7a_cv_onnx_ready = False
        orig_exit_ocr()
        if not had_onnx and getattr(ocr_obj, "ocr_count", 0) > 0:
            avg_time = ocr_obj.ocr_time / ocr_obj.ocr_count
            if log is not None and hasattr(log, "debug"):
                try:
                    log.debug(
                        f"共执行 {ocr_obj.ocr_count} 次 OCR（Core Vision Kit），平均用时 {avg_time:.2f} 秒"
                    )
                except Exception:
                    pass
            ocr_obj.ocr_time = 0.0
            ocr_obj.ocr_count = 0
        # Keep Core Vision Kit ready across tasks; HostOcr releases on app shutdown.

    ocr_obj.instance_ocr = wrapped_instance_ocr
    ocr_obj._infer = wrapped_infer
    ocr_obj.exit_ocr = wrapped_exit_ocr
    return cv_client


def _release_onnx_instance(ocr_obj: Any) -> None:
    inst = getattr(ocr_obj, "ocr", None)
    ms_inst = getattr(ocr_obj, "_m7a_mslite_instance", None)
    if inst is not None and inst is not ms_inst and hasattr(ocr_obj, "_m7a_orig_exit_ocr"):
        ocr_obj._m7a_orig_exit_ocr()
        ocr_obj._m7a_cv_onnx_ready = False


def _release_mslite_instance(ocr_obj: Any) -> None:
    ms_inst = getattr(ocr_obj, "_m7a_mslite_instance", None)
    if getattr(ocr_obj, "ocr", None) is ms_inst and ms_inst is not None:
        ocr_obj.ocr = None
    ocr_obj._m7a_mslite_instance = None
    ocr_obj._m7a_mslite_active = False
    ms_cli = getattr(ocr_obj, "_m7a_mslite_client", None)
    if ms_cli is not None and hasattr(ms_cli, "release"):
        ms_cli.release()


def set_ocr_preferred_mode(ocr_obj: Any, mode: str) -> None:
    """Switch the installed wrapper's preferred OCR backend at runtime."""
    normalized = normalize_ocr_engine_mode(mode)
    ocr_obj._m7a_preferred_mode = normalized
    ocr_obj._m7a_cv_preferred = normalized == "core_vision"

    if normalized == "mslite_npu":
        ocr_obj._m7a_cv_active = False
        _release_onnx_instance(ocr_obj)
    elif normalized == "core_vision":
        _release_mslite_instance(ocr_obj)
        _release_onnx_instance(ocr_obj)
    else:
        ocr_obj._m7a_cv_active = False
        _release_mslite_instance(ocr_obj)
