"""HarmonyOS MindSpore Lite Kit + NNRt (Kirin NPU) PP-OCRv4 backend.

Calls the in-process C ABI exported by ``libentry.so`` (``m7a_mslite_*``) via
``ctypes`` with zero HTTP/base64/temp-file overhead, while reusing RapidOCR's
exact ``DBPostProcess``, ``CTCLabelDecode``, ``CalRecBoxes`` and output format.
"""
from __future__ import annotations

import ctypes
import json
import math
import os
import threading
import time
from pathlib import Path
from typing import Any

import cv2
import numpy as np

DET_SLOT_640 = 0
DET_SLOT_960 = 1
REC_SLOT_160 = 2
REC_SLOT_320 = 3
REC_SLOT_640 = 4
REC_SLOT_B4_160 = 5
REC_SLOT_B8_160 = 6
REC_SLOT_B4_320 = 7
REC_SLOT_B8_320 = 8

REC_BATCH_SLOTS: dict[int, tuple[tuple[int, int], ...]] = {
    # width -> ((slot, batch_size), ...) sorted largest-first
    160: ((REC_SLOT_B8_160, 8), (REC_SLOT_B4_160, 4)),
    320: ((REC_SLOT_B8_320, 8), (REC_SLOT_B4_320, 4)),
}
REC_BATCH_META: dict[int, tuple[int, int]] = {
    # slot -> (batch_size, width)
    REC_SLOT_B4_160: (4, 160),
    REC_SLOT_B8_160: (8, 160),
    REC_SLOT_B4_320: (4, 320),
    REC_SLOT_B8_320: (8, 320),
}

DET_BUCKETS: tuple[tuple[int, int], ...] = (
    (DET_SLOT_640, 640),
    (DET_SLOT_960, 960),
)
REC_BUCKETS: tuple[tuple[int, int], ...] = (
    (REC_SLOT_160, 160),
    (REC_SLOT_320, 320),
    (REC_SLOT_640, 640),
)
REC_HEIGHT = 48
REC_VOCAB_SIZE = 6625
DET_640_MAX_SIDE_DEFAULT = 768

SLOT_SHAPES: dict[int, tuple[tuple[int, ...], tuple[int, ...]]] = {
    DET_SLOT_640: ((1, 3, 640, 640), (1, 1, 640, 640)),
    DET_SLOT_960: ((1, 3, 960, 960), (1, 1, 960, 960)),
    REC_SLOT_160: ((1, 3, 48, 160), (1, 20, REC_VOCAB_SIZE)),
    REC_SLOT_320: ((1, 3, 48, 320), (1, 40, REC_VOCAB_SIZE)),
    REC_SLOT_640: ((1, 3, 48, 640), (1, 80, REC_VOCAB_SIZE)),
}


class MsLiteOcrError(RuntimeError):
    """Raised when MindSpore Lite NPU OCR initialization or inference fails."""


# Minimum live crops required before preferring a padded batch call over b1
# (measured on Kirin X90A: b8_160=32.3ms vs b1=6.2ms -> break-even at 6;
#  b4_320=31.0ms vs b1=10.0ms -> break-even at 4; b4_160=18.8ms -> 4).
REC_BATCH_MIN_FILL: dict[tuple[int, int], int] = {
    (160, 8): 6,
    (160, 4): 4,
    (320, 4): 4,
    (320, 8): 6,
}


def plan_rec_batches(count: int, width: int, ready_slots: set[int]) -> list[tuple[int, int]]:
    """Plan cost-aware ``(slot, chunk_len)`` calls for ``count`` crops of ``width``.

    Uses a batched model only when it is faster on Kirin X90A than running the
    remaining crops individually on the b1 slot.
    """
    b1_slot = {160: REC_SLOT_160, 320: REC_SLOT_320, 640: REC_SLOT_640}.get(width)
    avail = [(slot, bs) for slot, bs in REC_BATCH_SLOTS.get(width, ()) if slot in ready_slots]
    plan: list[tuple[int, int]] = []
    rem = int(count)
    while rem > 0:
        if rem == 1 or not avail:
            if b1_slot is not None:
                plan.append((b1_slot, 1))
                rem -= 1
                continue
            slot, bs = avail[-1]
            take = min(rem, bs)
            plan.append((slot, take))
            rem -= take
            continue
        fitting = [
            (slot, bs)
            for slot, bs in avail
            if bs >= rem and (b1_slot is None or rem >= REC_BATCH_MIN_FILL.get((width, bs), bs))
        ]
        if fitting:
            slot, _bs = min(fitting, key=lambda x: x[1])
            plan.append((slot, rem))
            rem = 0
            continue
        full = [(slot, bs) for slot, bs in avail if rem >= bs]
        if full:
            slot, bs = full[0]
            plan.append((slot, bs))
            rem -= bs
            continue
        if b1_slot is not None:
            plan.append((b1_slot, 1))
            rem -= 1
        else:
            slot, _bs = avail[-1]
            plan.append((slot, rem))
            rem = 0
    return plan


def _det_640_max_side() -> int:
    raw = os.environ.get("M7A_MSLITE_DET640_MAX_SIDE", "").strip()
    if not raw:
        return DET_640_MAX_SIDE_DEFAULT
    try:
        return max(640, min(960, int(raw)))
    except ValueError:
        return DET_640_MAX_SIDE_DEFAULT


def choose_det_bucket(img_h: int, img_w: int, ready_slots: set[int]) -> tuple[int, int]:
    """Choose the smallest ready square det bucket for an image.

    Allows crops slightly above 640 px (up to ``DET_640_MAX_SIDE_DEFAULT`` = 768,
    overridable via ``M7A_MSLITE_DET640_MAX_SIDE``) to use ``det_640`` instead of
    jumping to ``det_960`` (2.25x more pixels in NPU det and DBPostProcess).
    """
    max_side = max(int(img_h), int(img_w))
    avail = [(slot, side) for slot, side in DET_BUCKETS if slot in ready_slots]
    if not avail:
        raise MsLiteOcrError("no MindSpore Lite det model slot is ready")
    det640_limit = _det_640_max_side()
    for slot, side in avail:
        limit = det640_limit if slot == DET_SLOT_640 else side
        if max_side <= limit:
            return slot, side
    return avail[-1]


def choose_rec_bucket(crop_h: int, crop_w: int, ready_slots: set[int]) -> tuple[int, int]:
    """Choose the smallest ready width bucket (fixed height 48) for a text crop."""
    avail = [(slot, width) for slot, width in REC_BUCKETS if slot in ready_slots]
    if not avail:
        raise MsLiteOcrError("no MindSpore Lite rec model slot is ready")
    raw_w = int(math.ceil(REC_HEIGHT * (float(crop_w) / max(1.0, float(crop_h)))))
    for slot, width in avail:
        if raw_w <= width:
            return slot, width
    return avail[-1]


def resize_det_u8(img_bgr: np.ndarray, side: int) -> tuple[np.ndarray, int, int]:
    """Resize BGR uint8 image to fit inside ``side x side`` without float32 copy."""
    ih, iw = int(img_bgr.shape[0]), int(img_bgr.shape[1])
    if ih <= 0 or iw <= 0:
        raise MsLiteOcrError(f"empty det image: {iw}x{ih}")
    scale = min(float(side) / float(iw), float(side) / float(ih))
    nw = max(1, min(side, int(round(iw * scale))))
    nh = max(1, min(side, int(round(ih * scale))))
    resized = cv2.resize(img_bgr, (nw, nh), interpolation=cv2.INTER_LINEAR)
    if resized.dtype != np.uint8 or not resized.flags["C_CONTIGUOUS"]:
        resized = np.ascontiguousarray(resized, dtype=np.uint8)
    return resized, nh, nw


def resize_rec_u8(strip_bgr: np.ndarray, width: int) -> tuple[np.ndarray, float]:
    """Resize BGR uint8 text crop to height 48 (<= ``width``) without float32 copy."""
    ih, iw = int(strip_bgr.shape[0]), int(strip_bgr.shape[1])
    if ih <= 0 or iw <= 0:
        raise MsLiteOcrError(f"empty rec crop: {iw}x{ih}")
    ratio = float(iw) / float(ih)
    resized_w = min(width, max(1, int(math.ceil(REC_HEIGHT * ratio))))
    resized = cv2.resize(strip_bgr, (resized_w, REC_HEIGHT), interpolation=cv2.INTER_LINEAR)
    if resized.dtype != np.uint8 or not resized.flags["C_CONTIGUOUS"]:
        resized = np.ascontiguousarray(resized, dtype=np.uint8)
    return resized, ratio


def decode_ctc_indices(
    token_indices: Any,
    token_probs: Any,
    characters: list[str],
    *,
    remove_duplicate: bool = True,
) -> tuple[str, float]:
    """Collapse argmax CTC token indices/probs identically to CTCLabelDecode.decode."""
    chars: list[str] = []
    confs: list[float] = []
    prev_idx = -1
    for raw_idx, raw_prob in zip(token_indices, token_probs):
        idx = int(raw_idx)
        is_dup = remove_duplicate and idx == prev_idx
        prev_idx = idx
        if is_dup or idx == 0 or idx < 0 or idx >= len(characters):
            continue
        chars.append(characters[idx])
        confs.append(round(float(raw_prob), 5))
    if not confs:
        return "", 0.0
    return "".join(chars), round(sum(confs) / len(confs), 5)


def letterbox_det_input(img_bgr: np.ndarray, side: int) -> tuple[np.ndarray, int, int]:
    """Letterbox a BGR image onto the top-left of a ``side x side`` canvas.

    Returns ``(nchw_float32, valid_h, valid_w)``. Slicing the output prob map
    to ``[:, :, :valid_h, :valid_w]`` maps directly back to ``img_bgr.shape``.
    """
    resized, nh, nw = resize_det_u8(img_bgr, side)
    canvas = np.zeros((side, side, 3), dtype=np.uint8)
    canvas[:nh, :nw, :] = resized
    arr = canvas.astype(np.float32).transpose(2, 0, 1) * (1.0 / 255.0)
    arr -= 0.5
    arr /= 0.5
    return np.ascontiguousarray(arr[np.newaxis, ...], dtype=np.float32), nh, nw


def prepare_rec_input(strip_bgr: np.ndarray, width: int) -> tuple[np.ndarray, float]:
    """Resize a BGR text line crop to height 48 and right-pad to ``width``."""
    resized, ratio = resize_rec_u8(strip_bgr, width)
    resized_w = int(resized.shape[1])
    arr = resized.astype(np.float32).transpose(2, 0, 1) * (1.0 / 255.0)
    arr -= 0.5
    arr /= 0.5
    padded = np.zeros((3, REC_HEIGHT, width), dtype=np.float32)
    padded[:, :, :resized_w] = arr
    return np.ascontiguousarray(padded[np.newaxis, ...], dtype=np.float32), ratio


def _load_native_entry(lib_path: str | None = None) -> Any:
    candidates: list[str] = []
    if lib_path:
        candidates.append(lib_path)
    lib_dir = os.environ.get("PYEMBED_LIBDIR", "").strip()
    if lib_dir:
        candidates.append(os.path.join(lib_dir, "libentry.so"))
    for path in candidates:
        if not path or not os.path.isfile(path):
            continue
        lib = ctypes.CDLL(path)
        lib.m7a_mslite_init.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]
        lib.m7a_mslite_init.restype = ctypes.c_int
        lib.m7a_mslite_run.argtypes = [
            ctypes.c_int,
            ctypes.c_void_p,
            ctypes.c_size_t,
            ctypes.c_void_p,
            ctypes.c_size_t,
            ctypes.c_char_p,
            ctypes.c_int,
        ]
        lib.m7a_mslite_run.restype = ctypes.c_int
        lib.m7a_mslite_status.argtypes = [ctypes.c_char_p, ctypes.c_int]
        lib.m7a_mslite_status.restype = ctypes.c_int
        lib.m7a_mslite_release.argtypes = []
        lib.m7a_mslite_release.restype = None
        if hasattr(lib, "m7a_mslite_run_det_u8"):
            lib.m7a_mslite_run_det_u8.argtypes = [
                ctypes.c_int,
                ctypes.c_void_p,
                ctypes.c_int,
                ctypes.c_int,
                ctypes.c_void_p,
                ctypes.c_size_t,
                ctypes.c_char_p,
                ctypes.c_int,
            ]
            lib.m7a_mslite_run_det_u8.restype = ctypes.c_int
        if hasattr(lib, "m7a_mslite_run_rec_u8"):
            lib.m7a_mslite_run_rec_u8.argtypes = [
                ctypes.c_int,
                ctypes.c_void_p,
                ctypes.c_int,
                ctypes.c_int,
                ctypes.c_void_p,
                ctypes.c_void_p,
                ctypes.c_int,
                ctypes.c_char_p,
                ctypes.c_int,
            ]
            lib.m7a_mslite_run_rec_u8.restype = ctypes.c_int
        if hasattr(lib, "m7a_mslite_run_rec_batch_u8"):
            lib.m7a_mslite_run_rec_batch_u8.argtypes = [
                ctypes.c_int,
                ctypes.c_void_p,
                ctypes.c_void_p,
                ctypes.c_int,
                ctypes.c_void_p,
                ctypes.c_void_p,
                ctypes.c_int,
                ctypes.c_char_p,
                ctypes.c_int,
            ]
            lib.m7a_mslite_run_rec_batch_u8.restype = ctypes.c_int
        return lib
    raise MsLiteOcrError(
        "libentry.so with MindSpore Lite OCR exports not found "
        f"(PYEMBED_LIBDIR={lib_dir!r})"
    )


class MsLiteOcrClient:
    """Thread-safe ctypes client for the resident native MindSpore Lite OCR engine."""

    def __init__(
        self,
        *,
        models_dir: str | os.PathLike[str] | None = None,
        native_lib: Any = None,
        lib_path: str | None = None,
    ) -> None:
        self.models_dir = self._resolve_models_dir(models_dir)
        self._lib_path = lib_path
        self._lib = native_lib
        self._lock = threading.Lock()
        self.ready = False
        self.mode = "unavailable"
        self.device = ""
        self.ready_slots: set[int] = set()
        self.last_status: dict[str, Any] = {}
        self.last_error: str | None = None

    @staticmethod
    def _resolve_models_dir(explicit: str | os.PathLike[str] | None) -> Path:
        if explicit:
            return Path(explicit)
        env_dir = os.environ.get("M7A_MSLITE_MODELS_DIR", "").strip()
        if env_dir:
            return Path(env_dir)
        workspace = os.environ.get("M7A_WORKSPACE", "").strip()
        if workspace:
            return Path(workspace) / "models" / "mslite"
        files_dir = os.environ.get("PYEMBED_FILES_DIR", "").strip()
        if files_dir:
            return Path(files_dir) / "python" / "app" / "models" / "mslite"
        return Path(__file__).resolve().parents[3] / "harmony" / "m7a" / "runtime-extra" / "app" / "models" / "mslite"

    def _ensure_lib(self) -> Any:
        if self._lib is None:
            self._lib = _load_native_entry(self._lib_path)
        return self._lib

    def _apply_status(self, raw_json: str) -> dict[str, Any]:
        try:
            data = json.loads(raw_json or "{}")
        except ValueError:
            data = {"ready": False, "error": f"invalid status json: {raw_json[:160]}"}
        if not isinstance(data, dict):
            data = {"ready": False, "error": "status payload is not an object"}
        self.last_status = data
        self.ready = bool(data.get("ready"))
        self.mode = str(data.get("mode") or "unavailable")
        self.device = str(data.get("device") or "")
        ready_slots: set[int] = set()
        for item in data.get("models") or ():
            if isinstance(item, dict) and item.get("ready") is True:
                try:
                    ready_slots.add(int(item["slot"]))
                except (KeyError, TypeError, ValueError):
                    pass
        self.ready_slots = ready_slots
        return data

    def init_service(self) -> dict[str, Any]:
        with self._lock:
            if not self.models_dir.is_dir():
                self.ready = False
                self.last_error = f"models dir not found: {self.models_dir}"
                raise MsLiteOcrError(self.last_error)
            lib = self._ensure_lib()
            buf = ctypes.create_string_buffer(8192)
            rc = int(lib.m7a_mslite_init(str(self.models_dir).encode("utf-8"), buf, len(buf)))
            data = self._apply_status(buf.value.decode("utf-8", errors="replace"))
            if rc != 0 or not self.ready:
                self.last_error = str(data.get("error") or f"m7a_mslite_init failed (rc={rc})")
                raise MsLiteOcrError(self.last_error)
            self.last_error = None
            return data

    def status(self) -> dict[str, Any]:
        with self._lock:
            if self._lib is None:
                return dict(self.last_status) if self.last_status else {
                    "loaded": False,
                    "initialized": False,
                    "ready": False,
                    "mode": "unavailable",
                    "device": "",
                    "readyCount": 0,
                    "npuCount": 0,
                }
            buf = ctypes.create_string_buffer(8192)
            self._lib.m7a_mslite_status(buf, len(buf))
            return self._apply_status(buf.value.decode("utf-8", errors="replace"))

    def run(self, slot: int, inp: np.ndarray) -> np.ndarray:
        if slot not in SLOT_SHAPES:
            raise MsLiteOcrError(f"invalid model slot: {slot}")
        in_shape, out_shape = SLOT_SHAPES[slot]
        arr = np.ascontiguousarray(inp, dtype=np.float32)
        if tuple(arr.shape) != in_shape:
            raise MsLiteOcrError(f"slot {slot} input shape mismatch: got {arr.shape}, want {in_shape}")
        out = np.empty(out_shape, dtype=np.float32)
        err_buf = ctypes.create_string_buffer(512)
        with self._lock:
            if not self.ready or self._lib is None:
                raise MsLiteOcrError("MindSpore Lite OCR engine is not ready")
            rc = int(
                self._lib.m7a_mslite_run(
                    int(slot),
                    arr.ctypes.data_as(ctypes.c_void_p),
                    arr.size,
                    out.ctypes.data_as(ctypes.c_void_p),
                    out.size,
                    err_buf,
                    len(err_buf),
                )
            )
        if rc != 0:
            msg = err_buf.value.decode("utf-8", errors="replace") or f"rc={rc}"
            self.last_error = msg
            raise MsLiteOcrError(f"MindSpore Lite run(slot={slot}) failed: {msg}")
        if not np.isfinite(out).all():
            raise MsLiteOcrError(f"MindSpore Lite run(slot={slot}) produced non-finite output")
        return out

    @property
    def has_det_u8(self) -> bool:
        try:
            lib = self._ensure_lib()
        except Exception:  # noqa: BLE001
            return False
        return hasattr(lib, "m7a_mslite_run_det_u8")

    @property
    def has_rec_u8(self) -> bool:
        try:
            lib = self._ensure_lib()
        except Exception:  # noqa: BLE001
            return False
        return hasattr(lib, "m7a_mslite_run_rec_u8")

    @property
    def has_rec_batch_u8(self) -> bool:
        try:
            lib = self._ensure_lib()
        except Exception:  # noqa: BLE001
            return False
        return hasattr(lib, "m7a_mslite_run_rec_batch_u8")

    def run_det_u8(self, slot: int, bgr_u8: np.ndarray) -> np.ndarray:
        """Run fused uint8-BGR det inference and return only ``(1, 1, valid_h, valid_w)``."""
        if slot not in (DET_SLOT_640, DET_SLOT_960):
            raise MsLiteOcrError(f"invalid det slot: {slot}")
        arr = np.ascontiguousarray(bgr_u8, dtype=np.uint8)
        if arr.ndim != 3 or arr.shape[2] != 3:
            raise MsLiteOcrError(f"det uint8 input must be HWC BGR, got {arr.shape}")
        vh, vw = int(arr.shape[0]), int(arr.shape[1])
        out = np.empty((1, 1, vh, vw), dtype=np.float32)
        err_buf = ctypes.create_string_buffer(512)
        with self._lock:
            if not self.ready or self._lib is None:
                raise MsLiteOcrError("MindSpore Lite OCR engine is not ready")
            rc = int(
                self._lib.m7a_mslite_run_det_u8(
                    int(slot),
                    arr.ctypes.data_as(ctypes.c_void_p),
                    vh,
                    vw,
                    out.ctypes.data_as(ctypes.c_void_p),
                    out.size,
                    err_buf,
                    len(err_buf),
                )
            )
        if rc != 0:
            msg = err_buf.value.decode("utf-8", errors="replace") or f"rc={rc}"
            self.last_error = msg
            raise MsLiteOcrError(f"MindSpore Lite run_det_u8(slot={slot}) failed: {msg}")
        if not np.isfinite(out).all():
            raise MsLiteOcrError(f"MindSpore Lite run_det_u8(slot={slot}) produced non-finite output")
        return out

    def run_rec_u8(self, slot: int, bgr_u8: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Run fused uint8-BGR rec inference and return ``(indices[T], probs[T])``."""
        if slot not in (REC_SLOT_160, REC_SLOT_320, REC_SLOT_640):
            raise MsLiteOcrError(f"invalid rec slot: {slot}")
        _, out_shape = SLOT_SHAPES[slot]
        steps = int(out_shape[1])
        arr = np.ascontiguousarray(bgr_u8, dtype=np.uint8)
        if arr.ndim != 3 or arr.shape[2] != 3 or int(arr.shape[0]) != REC_HEIGHT:
            raise MsLiteOcrError(f"rec uint8 input must be (48, W, 3), got {arr.shape}")
        vw = int(arr.shape[1])
        out_idx = np.empty((steps,), dtype=np.int32)
        out_prob = np.empty((steps,), dtype=np.float32)
        err_buf = ctypes.create_string_buffer(512)
        with self._lock:
            if not self.ready or self._lib is None:
                raise MsLiteOcrError("MindSpore Lite OCR engine is not ready")
            rc = int(
                self._lib.m7a_mslite_run_rec_u8(
                    int(slot),
                    arr.ctypes.data_as(ctypes.c_void_p),
                    REC_HEIGHT,
                    vw,
                    out_idx.ctypes.data_as(ctypes.c_void_p),
                    out_prob.ctypes.data_as(ctypes.c_void_p),
                    steps,
                    err_buf,
                    len(err_buf),
                )
            )
        if rc != 0:
            msg = err_buf.value.decode("utf-8", errors="replace") or f"rc={rc}"
            self.last_error = msg
            raise MsLiteOcrError(f"MindSpore Lite run_rec_u8(slot={slot}) failed: {msg}")
        if not np.isfinite(out_prob).all():
            raise MsLiteOcrError(f"MindSpore Lite run_rec_u8(slot={slot}) produced non-finite output")
        return out_idx, out_prob

    def run_rec_batch_u8(self, slot: int, crops_u8: list[np.ndarray]) -> tuple[np.ndarray, np.ndarray]:
        """Run fused batched uint8-BGR rec inference and return ``(indices[N,T], probs[N,T])``."""
        if slot not in REC_BATCH_META:
            raise MsLiteOcrError(f"invalid batched rec slot: {slot}")
        max_batch, max_w = REC_BATCH_META[slot]
        count = len(crops_u8)
        if count <= 0 or count > max_batch:
            raise MsLiteOcrError(f"invalid batch count {count} for slot {slot} (max {max_batch})")
        steps = max_w // 8
        valid_ws = np.empty((count,), dtype=np.int32)
        parts: list[bytes] = []
        for i, crop in enumerate(crops_u8):
            arr = np.ascontiguousarray(crop, dtype=np.uint8)
            if arr.ndim != 3 or arr.shape[2] != 3 or int(arr.shape[0]) != REC_HEIGHT or int(arr.shape[1]) <= 0 or int(arr.shape[1]) > max_w:
                raise MsLiteOcrError(f"rec batch crop[{i}] invalid shape {arr.shape} for width {max_w}")
            valid_ws[i] = int(arr.shape[1])
            parts.append(arr.tobytes())
        packed = np.frombuffer(b"".join(parts), dtype=np.uint8)
        out_idx = np.empty((count, steps), dtype=np.int32)
        out_prob = np.empty((count, steps), dtype=np.float32)
        err_buf = ctypes.create_string_buffer(512)
        with self._lock:
            if not self.ready or self._lib is None:
                raise MsLiteOcrError("MindSpore Lite OCR engine is not ready")
            rc = int(
                self._lib.m7a_mslite_run_rec_batch_u8(
                    int(slot),
                    packed.ctypes.data_as(ctypes.c_void_p),
                    valid_ws.ctypes.data_as(ctypes.c_void_p),
                    count,
                    out_idx.ctypes.data_as(ctypes.c_void_p),
                    out_prob.ctypes.data_as(ctypes.c_void_p),
                    steps,
                    err_buf,
                    len(err_buf),
                )
            )
        if rc != 0:
            msg = err_buf.value.decode("utf-8", errors="replace") or f"rc={rc}"
            self.last_error = msg
            raise MsLiteOcrError(f"MindSpore Lite run_rec_batch_u8(slot={slot}) failed: {msg}")
        if not np.isfinite(out_prob).all():
            raise MsLiteOcrError(f"MindSpore Lite run_rec_batch_u8(slot={slot}) produced non-finite output")
        return out_idx, out_prob

    def release(self) -> None:
        with self._lock:
            if self._lib is not None:
                try:
                    self._lib.m7a_mslite_release()
                except Exception:  # noqa: BLE001
                    pass
            self.ready = False
            self.mode = "unavailable"
            self.ready_slots = set()
            if self.last_status:
                self.last_status = {
                    **self.last_status,
                    "ready": False,
                    "mode": "unavailable",
                    "readyCount": 0,
                    "npuCount": 0,
                }


def default_rec_keys_path() -> Path:
    import rapidocr  # type: ignore[import-not-found]

    return Path(rapidocr.__file__).resolve().parent / "models" / "ppocr_keys_v1.txt"


def build_mslite_rapidocr(
    params: dict[str, Any] | None,
    client: MsLiteOcrClient,
    *,
    rec_keys_path: str | os.PathLike[str] | None = None,
) -> Any:
    """Build a RapidOCR subclass backed by ``MsLiteOcrClient`` (Kirin NPU)."""
    from rapidocr.cal_rec_boxes import CalRecBoxes
    from rapidocr.ch_ppocr_det.main import TextDetector
    from rapidocr.ch_ppocr_det.utils import DBPostProcess, TextDetOutput
    from rapidocr.ch_ppocr_rec.main import TextRecognizer
    from rapidocr.ch_ppocr_rec.typings import TextRecInput, TextRecOutput
    from rapidocr.ch_ppocr_rec.utils import CTCLabelDecode
    from rapidocr.main import DEFAULT_CFG_PATH, RapidOCR, root_dir
    from rapidocr.utils.load_image import LoadImage
    from rapidocr.utils.log import logger as rapid_logger
    from rapidocr.utils.parse_parameters import ParseParams
    from rapidocr.utils.typings import LangRec
    from rapidocr.utils.utils import reorder_bidi_for_display
    from rapidocr.utils.vis_res import VisRes

    cfg = ParseParams.load(DEFAULT_CFG_PATH)
    resolved_params = params() if callable(params) else params
    effective_params = dict(resolved_params or {})
    effective_params["Global.use_cls"] = False
    effective_params["Rec.rec_batch_num"] = 1
    cfg = ParseParams.update_batch(cfg, effective_params)
    if cfg.Global.model_root_dir is None:
        cfg.Global.model_root_dir = root_dir / "models"

    rapid_logger.setLevel(cfg.Global.log_level.upper())

    keys_path = Path(rec_keys_path) if rec_keys_path else default_rec_keys_path()
    if not keys_path.is_file():
        raise MsLiteOcrError(f"missing PP-OCR character dict: {keys_path}")

    det_post = DBPostProcess(
        thresh=cfg.Det.get("thresh", 0.3),
        box_thresh=cfg.Det.get("box_thresh", 0.5),
        max_candidates=cfg.Det.get("max_candidates", 1000),
        unclip_ratio=cfg.Det.get("unclip_ratio", 1.6),
        use_dilation=cfg.Det.get("use_dilation", True),
        score_mode=cfg.Det.get("score_mode", "fast"),
    )
    ctc_decode = CTCLabelDecode(character=None, character_path=keys_path)
    if len(ctc_decode.character) != REC_VOCAB_SIZE:
        raise MsLiteOcrError(
            f"dictionary size mismatch: got {len(ctc_decode.character)}, expected {REC_VOCAB_SIZE}"
        )

    use_det_u8 = client.has_det_u8
    use_rec_u8 = client.has_rec_u8
    use_rec_batch_u8 = client.has_rec_batch_u8

    class _MsLiteDetector:
        def __call__(self, img: np.ndarray) -> TextDetOutput:
            t0 = time.perf_counter()
            if img is None:
                raise ValueError("img is None")
            ori_h, ori_w = int(img.shape[0]), int(img.shape[1])
            slot, side = choose_det_bucket(ori_h, ori_w, client.ready_slots)
            if use_det_u8:
                resized, valid_h, valid_w = resize_det_u8(img, side)
                cropped_preds = client.run_det_u8(slot, resized)
            else:
                inp, valid_h, valid_w = letterbox_det_input(img, side)
                preds = client.run(slot, inp)
                cropped_preds = preds[:, :, :valid_h, :valid_w]
            boxes, scores = det_post(cropped_preds, (ori_h, ori_w))
            if len(boxes) < 1:
                return TextDetOutput()
            boxes = TextDetector.sorted_boxes(boxes)
            return TextDetOutput(img, boxes, scores, elapse=time.perf_counter() - t0)

    class _MsLiteRecognizer:
        def __call__(self, args: TextRecInput) -> TextRecOutput:
            t0 = time.perf_counter()
            img_list = [args.img] if isinstance(args.img, np.ndarray) else list(args.img)
            return_word_box = bool(args.return_word_box)
            n = len(img_list)
            txts: list[str] = [""] * n
            scores: list[float] = [0.0] * n
            word_results: list[Any] = [None] * n

            if use_rec_u8 and use_rec_batch_u8 and not return_word_box and n > 1:
                groups: dict[int, list[tuple[int, int, np.ndarray]]] = {}
                for idx, crop in enumerate(img_list):
                    ch, cw = int(crop.shape[0]), int(crop.shape[1])
                    b1_slot, bucket_w = choose_rec_bucket(ch, cw, client.ready_slots)
                    resized, _wh_ratio = resize_rec_u8(crop, bucket_w)
                    groups.setdefault(bucket_w, []).append((idx, b1_slot, resized))
                for bucket_w, items in groups.items():
                    pos = 0
                    for slot, take in plan_rec_batches(len(items), bucket_w, client.ready_slots):
                        chunk = items[pos : pos + take]
                        pos += take
                        if slot in REC_BATCH_META:
                            idx_mat, prob_mat = client.run_rec_batch_u8(slot, [it[2] for it in chunk])
                            for row_i, (orig_i, _b1, _img) in enumerate(chunk):
                                txt, sc = decode_ctc_indices(
                                    idx_mat[row_i], prob_mat[row_i], ctc_decode.character, remove_duplicate=True
                                )
                                txts[orig_i] = txt
                                scores[orig_i] = float(sc)
                        else:
                            for orig_i, _b1, resized in chunk:
                                idx_arr, prob_arr = client.run_rec_u8(slot, resized)
                                txt, sc = decode_ctc_indices(
                                    idx_arr, prob_arr, ctc_decode.character, remove_duplicate=True
                                )
                                txts[orig_i] = txt
                                scores[orig_i] = float(sc)
            else:
                for orig_i, crop in enumerate(img_list):
                    ch, cw = int(crop.shape[0]), int(crop.shape[1])
                    slot, bucket_w = choose_rec_bucket(ch, cw, client.ready_slots)
                    if use_rec_u8 and not return_word_box:
                        resized, _wh_ratio = resize_rec_u8(crop, bucket_w)
                        idx_arr, prob_arr = client.run_rec_u8(slot, resized)
                        txt, score = decode_ctc_indices(
                            idx_arr, prob_arr, ctc_decode.character, remove_duplicate=True
                        )
                        txts[orig_i] = txt
                        scores[orig_i] = float(score)
                        continue
                    inp, wh_ratio = prepare_rec_input(crop, bucket_w)
                    preds = client.run(slot, inp)
                    max_wh_ratio = float(bucket_w) / float(REC_HEIGHT)
                    line_res, word_res = ctc_decode(
                        preds,
                        return_word_box,
                        wh_ratio_list=[wh_ratio],
                        max_wh_ratio=max_wh_ratio,
                    )
                    txt, score = line_res[0] if line_res else ("", 0.0)
                    txts[orig_i] = txt
                    scores[orig_i] = float(score)
                    word_results[orig_i] = word_res[0] if (return_word_box and word_res) else None
            if cfg.Rec.lang_type == LangRec.ARABIC:
                txts = list(reorder_bidi_for_display(tuple(txts)))
            return TextRecOutput(
                img_list,
                tuple(txts),
                tuple(scores),
                tuple(word_results),
                time.perf_counter() - t0,
                viser=None,
            )

    class _MsLiteRapidOCR(RapidOCR):
        def __init__(self) -> None:
            self.text_score = cfg.Global.text_score
            self.min_height = cfg.Global.min_height
            self.width_height_ratio = cfg.Global.width_height_ratio
            self.use_det = cfg.Global.use_det
            self.text_det = _MsLiteDetector()
            self.use_cls = False
            self.text_cls = None
            self.use_rec = cfg.Global.use_rec
            cfg.Rec.font_path = cfg.Global.font_path
            cfg.Rec.model_root_dir = cfg.Global.model_root_dir
            self.text_rec = _MsLiteRecognizer()
            self.load_img = LoadImage()
            self.max_side_len = cfg.Global.max_side_len
            self.min_side_len = cfg.Global.min_side_len
            self.cal_rec_boxes = CalRecBoxes()
            self.return_word_box = cfg.Global.return_word_box
            self.return_single_char_box = cfg.Global.return_single_char_box
            self.cfg = cfg

    # Keep TextRecognizer imported check quiet; used only for typing symmetry.
    _ = TextRecognizer
    return _MsLiteRapidOCR()
