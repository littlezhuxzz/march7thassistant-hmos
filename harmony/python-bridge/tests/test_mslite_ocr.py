"""Unit tests for MindSpore Lite NPU OCR adapter and 3-way engine switching."""
from __future__ import annotations

import ctypes
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import numpy as np
from PIL import Image

from m7a_bridge.core_vision_ocr import (
    CORE_VISION_MODE,
    CoreVisionOcrClient,
    install_core_vision_ocr,
    normalize_ocr_engine_mode,
    parse_ocr_engine_mode,
    set_ocr_preferred_mode,
)
from m7a_bridge.mslite_ocr import (
    DET_SLOT_640,
    DET_SLOT_960,
    REC_SLOT_160,
    REC_SLOT_320,
    REC_SLOT_640,
    REC_SLOT_B4_160,
    REC_SLOT_B8_160,
    REC_SLOT_B4_320,
    REC_SLOT_B8_320,
    SLOT_SHAPES,
    MsLiteOcrClient,
    MsLiteOcrError,
    choose_det_bucket,
    choose_rec_bucket,
    decode_ctc_indices,
    letterbox_det_input,
    plan_rec_batches,
    prepare_rec_input,
    resize_det_u8,
    resize_rec_u8,
)


class _FakeNativeLib:
    def __init__(self, *, init_rc: int = 0, mode: str = "mslite_npu", nan_out: bool = False, run_rc: int = 0):
        self.init_rc = init_rc
        self.mode = mode
        self.nan_out = nan_out
        self.run_rc = run_rc
        self.init_calls = 0
        self.run_calls: list[int] = []
        self.release_calls = 0

    def _status_json(self, ready: bool) -> bytes:
        return json.dumps({
            "loaded": True,
            "initialized": ready,
            "ready": ready,
            "mode": self.mode if ready else "unavailable",
            "device": "NPU_KirinX90A_Test",
            "readyCount": 5 if ready else 0,
            "npuCount": 5 if ready and self.mode == "mslite_npu" else 0,
            "models": [
                {"slot": s, "key": f"s{s}", "ready": ready, "onNpu": self.mode == "mslite_npu", "backend": "nnrt:test"}
                for s in range(5)
            ],
        }).encode("utf-8")

    def m7a_mslite_init(self, models_dir: bytes, buf: ctypes.Array, cap: int) -> int:
        self.init_calls += 1
        data = self._status_json(self.init_rc == 0)
        buf.value = data[: cap - 1]
        return self.init_rc

    def m7a_mslite_status(self, buf: ctypes.Array, cap: int) -> int:
        buf.value = self._status_json(True)[: cap - 1]
        return 0

    def m7a_mslite_run(self, slot: int, in_ptr, in_elems: int, out_ptr, out_elems: int, err_buf, err_cap: int) -> int:
        self.run_calls.append(slot)
        if self.run_rc != 0:
            err_buf.value = b"predict boom"
            return self.run_rc
        out_arr = np.ctypeslib.as_array((ctypes.c_float * out_elems).from_address(out_ptr.value))
        out_arr.fill(float("nan") if self.nan_out else 0.25)
        return 0

    def m7a_mslite_run_det_u8(self, slot: int, bgr_ptr, vh: int, vw: int, out_ptr, out_elems: int, err_buf, err_cap: int) -> int:
        self.run_calls.append(slot)
        if self.run_rc != 0:
            err_buf.value = b"det boom"
            return self.run_rc
        out_arr = np.ctypeslib.as_array((ctypes.c_float * out_elems).from_address(out_ptr.value))
        out_arr.fill(float("nan") if self.nan_out else 0.5)
        return 0

    def m7a_mslite_run_rec_u8(self, slot: int, bgr_ptr, vh: int, vw: int, out_idx_ptr, out_prob_ptr, steps: int, err_buf, err_cap: int) -> int:
        self.run_calls.append(slot)
        if self.run_rc != 0:
            err_buf.value = b"rec boom"
            return self.run_rc
        idx_arr = np.ctypeslib.as_array((ctypes.c_int32 * steps).from_address(out_idx_ptr.value))
        prob_arr = np.ctypeslib.as_array((ctypes.c_float * steps).from_address(out_prob_ptr.value))
        idx_arr.fill(0)
        idx_arr[1] = 1
        idx_arr[2] = 1
        idx_arr[4] = 2
        prob_arr.fill(0.0)
        prob_arr[1] = 0.9
        prob_arr[2] = 0.8
        prob_arr[4] = 0.7
        if self.nan_out:
            prob_arr[0] = float("nan")
        return 0

    def m7a_mslite_run_rec_batch_u8(self, slot: int, bgr_ptr, valid_ws_ptr, count: int, out_idx_ptr, out_prob_ptr, steps: int, err_buf, err_cap: int) -> int:
        self.run_calls.append(slot)
        if self.run_rc != 0:
            err_buf.value = b"batch boom"
            return self.run_rc
        idx_arr = np.ctypeslib.as_array((ctypes.c_int32 * (count * steps)).from_address(out_idx_ptr.value)).reshape(count, steps)
        prob_arr = np.ctypeslib.as_array((ctypes.c_float * (count * steps)).from_address(out_prob_ptr.value)).reshape(count, steps)
        idx_arr.fill(0)
        prob_arr.fill(0.0)
        for i in range(count):
            idx_arr[i, 1] = 1
            idx_arr[i, 3] = 2
            prob_arr[i, 1] = 0.9
            prob_arr[i, 3] = 0.8
        return 0

    def m7a_mslite_release(self) -> None:
        self.release_calls += 1


class _FakeHostClient:
    def request_json(self, method: str, path: str, payload=None, *, timeout=None, query=None, default_code="host_unreachable"):
        if path == "/ocr/init":
            return {"ok": True, "supportedLanguages": ["zh-CN", "en"]}
        if path == "/ocr":
            return {"ok": True, "lines": [{"txt": "系统OCR", "box": [[0, 0], [40, 0], [40, 20], [0, 20]]}]}
        return {"ok": True}


class _FakeMsLiteInstance:
    def __init__(self, client: MsLiteOcrClient):
        self.client = client
        self.calls = 0

    def __call__(self, img):
        self.calls += 1
        _ = img
        class _Res:
            def to_json(self):
                return [{"box": [[0, 0], [100, 0], [100, 30], [0, 30]], "txt": "每日实训", "score": 0.99}]
        return _Res()

    def load_img(self, img):
        return np.zeros((32, 100, 3), dtype=np.uint8)

    def recognize_txt(self, imgs):
        self.calls += 1
        class _Rec:
            txts = ("500/500",)
            scores = (0.98,)
        return _Rec()

    text_score = 0.5


class _FakeRepoOcr:
    def __init__(self):
        self.ocr = None
        self.logger = mock.MagicMock()
        self.ocr_time = 0.0
        self.ocr_count = 0
        self._resolved_mode = None
        self._use_dml = None
        self._using_openvino = False
        self._using_ncnn = False
        self.onnx_init_calls = 0
        self.onnx_infer_calls: list[bool] = []

    def _load_thresholds(self):
        pass

    def instance_ocr(self, log_level="error", force_cpu=False, force_onnx=False, *, runtime_params=None, ncnn_config=None):
        self.onnx_init_calls += 1
        self.ocr = object()
        self._resolved_mode = "onnx_cpu"

    def _infer(self, img, recognition_only=False):
        if isinstance(self.ocr, _FakeMsLiteInstance):
            if not recognition_only:
                return self.ocr(img).to_json()
            px = self.ocr.load_img(img)
            rec = self.ocr.recognize_txt([px])
            return [{"box": [[0, 0], [100, 0], [100, 32], [0, 32]], "txt": rec.txts[0], "score": rec.scores[0]}]
        self.onnx_infer_calls.append(bool(recognition_only))
        return [{"box": [[0, 0], [10, 0], [10, 10], [0, 10]], "txt": "onnx", "score": 0.99}]

    def exit_ocr(self):
        self.ocr = None


class MsLiteOcrTests(unittest.TestCase):
    def test_parse_and_normalize_three_modes(self):
        self.assertEqual(parse_ocr_engine_mode("mslite_npu"), "mslite_npu")
        self.assertEqual(parse_ocr_engine_mode("PPOCR_NPU"), "mslite_npu")
        self.assertEqual(parse_ocr_engine_mode("core_vision"), "core_vision")
        self.assertEqual(parse_ocr_engine_mode("cvk"), "core_vision")
        self.assertEqual(parse_ocr_engine_mode("onnx_cpu"), "onnx_cpu")
        self.assertIsNone(parse_ocr_engine_mode("unknown"))
        self.assertEqual(normalize_ocr_engine_mode("mslite"), "mslite_npu")

    def test_bucket_selection(self):
        det_ready = {DET_SLOT_640, DET_SLOT_960}
        self.assertEqual(choose_det_bucket(300, 600, det_ready), (DET_SLOT_640, 640))
        self.assertEqual(choose_det_bucket(746, 546, det_ready), (DET_SLOT_640, 640))
        self.assertEqual(choose_det_bucket(720, 1280, det_ready), (DET_SLOT_960, 960))
        self.assertEqual(choose_det_bucket(300, 600, {DET_SLOT_960}), (DET_SLOT_960, 960))

        rec_ready = {REC_SLOT_160, REC_SLOT_320, REC_SLOT_640}
        self.assertEqual(choose_rec_bucket(48, 120, rec_ready), (REC_SLOT_160, 160))
        self.assertEqual(choose_rec_bucket(48, 280, rec_ready), (REC_SLOT_320, 320))
        self.assertEqual(choose_rec_bucket(48, 900, rec_ready), (REC_SLOT_640, 640))

    def test_preprocess_shapes_and_ranges(self):
        img = np.full((1080, 1920, 3), 255, dtype=np.uint8)
        det_x, nh, nw = letterbox_det_input(img, 960)
        self.assertEqual(det_x.shape, (1, 3, 960, 960))
        self.assertEqual((nw, nh), (960, 540))
        self.assertAlmostEqual(float(det_x[0, 0, 0, 0]), 1.0, places=5)
        self.assertAlmostEqual(float(det_x[0, 0, 959, 959]), -1.0, places=5)

        crop = np.full((48, 100, 3), 127, dtype=np.uint8)
        rec_x, ratio = prepare_rec_input(crop, 160)
        self.assertEqual(rec_x.shape, (1, 3, 48, 160))
        self.assertAlmostEqual(ratio, 100.0 / 48.0, places=4)
        self.assertEqual(float(rec_x[0, 0, 0, 159]), 0.0)

    def test_client_lifecycle_and_nonfinite_guard(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_lib = _FakeNativeLib()
            cli = MsLiteOcrClient(models_dir=tmp, native_lib=fake_lib)
            st = cli.init_service()
            self.assertTrue(cli.ready)
            self.assertEqual(st["mode"], "mslite_npu")
            self.assertEqual(cli.ready_slots, {0, 1, 2, 3, 4})

            inp = np.zeros(SLOT_SHAPES[REC_SLOT_160][0], dtype=np.float32)
            out = cli.run(REC_SLOT_160, inp)
            self.assertEqual(out.shape, SLOT_SHAPES[REC_SLOT_160][1])
            self.assertAlmostEqual(float(out[0, 0, 0]), 0.25)

            cli.release()
            self.assertFalse(cli.ready)
            self.assertEqual(cli.last_status.get("readyCount"), 0)
            self.assertEqual(cli.last_status.get("npuCount"), 0)
            self.assertEqual(fake_lib.release_calls, 1)

            bad_lib = _FakeNativeLib(nan_out=True)
            cli2 = MsLiteOcrClient(models_dir=tmp, native_lib=bad_lib)
            cli2.init_service()
            with self.assertRaises(MsLiteOcrError):
                cli2.run(REC_SLOT_160, inp)

    def test_fused_u8_paths_and_ctc_decode(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_lib = _FakeNativeLib()
            cli = MsLiteOcrClient(models_dir=tmp, native_lib=fake_lib)
            cli.init_service()
            self.assertTrue(cli.has_det_u8)
            self.assertTrue(cli.has_rec_u8)

            det_u8, vh, vw = resize_det_u8(np.full((1080, 1920, 3), 200, dtype=np.uint8), 960)
            self.assertEqual((vh, vw), (540, 960))
            det_out = cli.run_det_u8(DET_SLOT_960, det_u8)
            self.assertEqual(det_out.shape, (1, 1, 540, 960))
            self.assertAlmostEqual(float(det_out[0, 0, 0, 0]), 0.5)

            rec_u8, ratio = resize_rec_u8(np.full((48, 100, 3), 120, dtype=np.uint8), 160)
            self.assertEqual(rec_u8.shape, (48, 100, 3))
            self.assertAlmostEqual(ratio, 100.0 / 48.0, places=4)
            idx_arr, prob_arr = cli.run_rec_u8(REC_SLOT_160, rec_u8)
            self.assertEqual(idx_arr.shape, (20,))
            self.assertEqual(prob_arr.shape, (20,))
            txt, score = decode_ctc_indices(idx_arr, prob_arr, ["blank", "星", "穹"])
            self.assertEqual(txt, "星穹")
            self.assertAlmostEqual(score, 0.8, places=5)

            empty_txt, empty_score = decode_ctc_indices([0, 0, 0], [0.9, 0.8, 0.7], ["blank", "星"])
            self.assertEqual((empty_txt, empty_score), ("", 0.0))

            bad_cli = MsLiteOcrClient(models_dir=tmp, native_lib=_FakeNativeLib(nan_out=True))
            bad_cli.init_service()
            with self.assertRaises(MsLiteOcrError):
                bad_cli.run_rec_u8(REC_SLOT_160, rec_u8)

    def test_plan_and_run_rec_batch(self):
        ready = {DET_SLOT_640, REC_SLOT_160, REC_SLOT_320, REC_SLOT_B8_160, REC_SLOT_B4_320}
        self.assertEqual(plan_rec_batches(22, 160, ready), [(REC_SLOT_B8_160, 8), (REC_SLOT_B8_160, 8), (REC_SLOT_B8_160, 6)])
        self.assertEqual(plan_rec_batches(10, 160, ready), [(REC_SLOT_B8_160, 8), (REC_SLOT_160, 1), (REC_SLOT_160, 1)])
        self.assertEqual(plan_rec_batches(9, 160, ready), [(REC_SLOT_B8_160, 8), (REC_SLOT_160, 1)])
        self.assertEqual(plan_rec_batches(7, 320, ready), [(REC_SLOT_B4_320, 4), (REC_SLOT_320, 1), (REC_SLOT_320, 1), (REC_SLOT_320, 1)])
        self.assertEqual(plan_rec_batches(1, 320, ready), [(REC_SLOT_320, 1)])

        with tempfile.TemporaryDirectory() as tmp:
            fake_lib = _FakeNativeLib()
            cli = MsLiteOcrClient(models_dir=tmp, native_lib=fake_lib)
            cli.init_service()
            crops = [np.full((48, 80, 3), 100, dtype=np.uint8), np.full((48, 120, 3), 150, dtype=np.uint8), np.full((48, 60, 3), 90, dtype=np.uint8)]
            idx_mat, prob_mat = cli.run_rec_batch_u8(REC_SLOT_B4_160, crops)
            self.assertEqual(idx_mat.shape, (3, 20))
            self.assertEqual(prob_mat.shape, (3, 20))
            for i in range(3):
                self.assertEqual(decode_ctc_indices(idx_mat[i], prob_mat[i], ["blank", "星", "穹"])[0], "星穹")

    def test_build_mslite_rapidocr_accepts_callable_params(self):
        from m7a_bridge.mslite_ocr import build_mslite_rapidocr

        with tempfile.TemporaryDirectory() as tmp:
            cli = MsLiteOcrClient(models_dir=tmp, native_lib=_FakeNativeLib())
            inst = build_mslite_rapidocr(lambda: {"Global.text_score": 0.6, "Global.use_cls": True}, cli)
            self.assertFalse(inst.use_cls)
            self.assertAlmostEqual(inst.text_score, 0.6)

    def test_three_way_switching_and_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_lib = _FakeNativeLib()
            ms_cli = MsLiteOcrClient(models_dir=tmp, native_lib=fake_lib)
            cv_cli = CoreVisionOcrClient(files_dir=tmp, client=_FakeHostClient())
            repo_ocr = _FakeRepoOcr()
            install_core_vision_ocr(
                repo_ocr,
                cv_cli,
                mslite_client=ms_cli,
                mslite_builder=lambda _p, c: _FakeMsLiteInstance(c),
                preferred_mode="mslite_npu",
            )

            repo_ocr.instance_ocr(force_onnx=True)
            self.assertEqual(repo_ocr._resolved_mode, "mslite_npu")
            self.assertEqual(repo_ocr.onnx_init_calls, 0)
            res = repo_ocr._infer(Image.new("RGB", (200, 100), (0, 0, 0)), False)
            self.assertEqual(res[0]["txt"], "每日实训")
            rec = repo_ocr._infer(Image.new("RGB", (100, 32), (0, 0, 0)), True)
            self.assertEqual(rec[0]["txt"], "500/500")

            # exit_ocr keeps resident NPU models loaded across tasks.
            repo_ocr.exit_ocr()
            self.assertTrue(ms_cli.ready)
            self.assertEqual(fake_lib.release_calls, 0)

            # Switch to core_vision -> releases mslite and activates CVK.
            set_ocr_preferred_mode(repo_ocr, "core_vision")
            self.assertFalse(ms_cli.ready)
            self.assertEqual(fake_lib.release_calls, 1)
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, CORE_VISION_MODE)
            res_cv = repo_ocr._infer(Image.new("RGB", (200, 200), (0, 0, 0)), False)
            self.assertEqual(res_cv[0]["txt"], "系统OCR")

            # Switch to onnx_cpu.
            set_ocr_preferred_mode(repo_ocr, "onnx_cpu")
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, "onnx_cpu")
            res_onnx = repo_ocr._infer(Image.new("RGB", (200, 200), (0, 0, 0)), False)
            self.assertEqual(res_onnx[0]["txt"], "onnx")

            # Switch back to mslite_npu -> rebuilds and releases onnx.
            set_ocr_preferred_mode(repo_ocr, "mslite_npu")
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, "mslite_npu")
            self.assertEqual(fake_lib.init_calls, 2)

            # Failure during init falls back gracefully to ONNX CPU.
            bad_ms_cli = MsLiteOcrClient(models_dir=tmp, native_lib=_FakeNativeLib(init_rc=-4))
            repo_ocr2 = _FakeRepoOcr()
            install_core_vision_ocr(
                repo_ocr2,
                cv_cli,
                mslite_client=bad_ms_cli,
                mslite_builder=lambda _p, c: _FakeMsLiteInstance(c),
                preferred_mode="mslite_npu",
            )
            repo_ocr2.instance_ocr()
            self.assertEqual(repo_ocr2._resolved_mode, "onnx_cpu")
            self.assertEqual(repo_ocr2.onnx_init_calls, 1)


if __name__ == "__main__":
    unittest.main()
