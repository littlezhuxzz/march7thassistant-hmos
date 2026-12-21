"""Unit tests for CoreVisionOcrClient padding, box unmapping, and fallback."""
from __future__ import annotations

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
    prepare_image_for_core_vision,
    set_ocr_preferred_mode,
    unmap_box,
)


class _FakeHostClient:
    def __init__(self, init_resp=None, ocr_resp=None):
        self.init_resp = init_resp or {"ok": True, "supportedLanguages": ["zh-CN", "en"]}
        self.ocr_resp = ocr_resp or {"ok": True, "lines": [], "inferMs": 12, "decodeMs": 2, "elapsedMs": 14}
        self.calls: list[tuple[str, str, dict]] = []

    def request_json(self, method: str, path: str, payload=None, *, timeout=None, query=None, default_code="host_unreachable"):
        self.calls.append((method, path, dict(payload or {})))
        if path == "/ocr/init":
            return self.init_resp
        if path == "/ocr":
            return self.ocr_resp
        return {"ok": True}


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
        self.onnx_infer_calls = []

    def _load_thresholds(self):
        pass

    def instance_ocr(self, log_level="error", force_cpu=False, force_onnx=False, *, runtime_params=None, ncnn_config=None):
        self.onnx_init_calls += 1
        self.ocr = object()
        self._resolved_mode = "onnx_cpu"

    def _infer(self, img, recognition_only=False):
        self.onnx_infer_calls.append(bool(recognition_only))
        return [{"box": [[0, 0], [10, 0], [10, 10], [0, 10]], "txt": "onnx", "score": 0.99}]

    def exit_ocr(self):
        self.ocr = None


class CoreVisionOcrTests(unittest.TestCase):
    def test_normalize_mode(self):
        self.assertEqual(normalize_ocr_engine_mode("core_vision"), "core_vision")
        self.assertEqual(normalize_ocr_engine_mode("Core_Vision_Kit"), "core_vision")
        self.assertEqual(normalize_ocr_engine_mode("hybrid"), "core_vision")
        self.assertEqual(normalize_ocr_engine_mode(""), "onnx_cpu")
        self.assertEqual(normalize_ocr_engine_mode("onnx_cpu"), "onnx_cpu")

    def test_prepare_small_crop_and_unmap(self):
        rgba = np.zeros((40, 80, 4), dtype=np.uint8)
        prepared, scale, pad_l, pad_t, orig_w, orig_h = prepare_image_for_core_vision(rgba)
        self.assertEqual((orig_w, orig_h), (80, 40))
        self.assertEqual(scale, 2.0)  # upscaled from 80x40 -> 160x80
        self.assertGreaterEqual(prepared.shape[1], 128)
        self.assertGreaterEqual(prepared.shape[0], 128)
        # Box covering the scaled image inside padding maps back to full orig image
        mapped = unmap_box(
            [
                [pad_l, pad_t],
                [pad_l + 160, pad_t],
                [pad_l + 160, pad_t + 80],
                [pad_l, pad_t + 80],
            ],
            scale,
            pad_l,
            pad_t,
            orig_w,
            orig_h,
        )
        self.assertEqual(mapped, [[0.0, 0.0], [80.0, 0.0], [80.0, 40.0], [0.0, 40.0]])

    def test_prepare_extreme_aspect_ratio(self):
        rgba = np.zeros((30, 1200, 4), dtype=np.uint8)
        prepared, scale, _pl, _pt, orig_w, orig_h = prepare_image_for_core_vision(rgba)
        self.assertEqual((orig_w, orig_h), (1200, 30))
        h, w, _ = prepared.shape
        self.assertGreater(w, 100)
        self.assertGreater(h, 100)
        self.assertLessEqual(max(w / h, h / w), 9.01)
        self.assertGreaterEqual(scale, 1.0)

    def test_primary_core_vision_and_recognition_only_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_host = _FakeHostClient(
                ocr_resp={
                    "ok": True,
                    "lines": [{"txt": "领取奖励", "box": [[10, 20], [110, 20], [110, 50], [10, 50]]}],
                    "inferMs": 28,
                    "decodeMs": 3,
                    "elapsedMs": 31,
                }
            )
            cv_client = CoreVisionOcrClient(files_dir=tmp, client=fake_host)
            repo_ocr = _FakeRepoOcr()
            install_core_vision_ocr(repo_ocr, cv_client)

            # android_task.py passes force_onnx=True when ncnn is absent; Core Vision stays primary.
            repo_ocr.instance_ocr(force_onnx=True)
            self.assertEqual(repo_ocr._resolved_mode, CORE_VISION_MODE)
            self.assertEqual(repo_ocr.onnx_init_calls, 0)

            img = Image.new("RGB", (300, 200), (10, 20, 30))
            res = repo_ocr._infer(img, False)
            self.assertEqual(len(res), 1)
            self.assertEqual(res[0]["txt"], "领取奖励")
            self.assertEqual(res[0]["score"], 1.0)
            self.assertEqual(repo_ocr.onnx_init_calls, 0)
            self.assertEqual(Path(fake_host.calls[-1][2]["path"]).name, "m7a_ocr_input.rgba")

            # recognition_only=True routes to RapidOCR fallback lazily.
            rec = repo_ocr._infer(img, True)
            self.assertEqual(rec[0]["txt"], "onnx")
            self.assertEqual(repo_ocr.onnx_init_calls, 1)
            self.assertEqual(repo_ocr.onnx_infer_calls, [True])

            repo_ocr.exit_ocr()
            self.assertIsNone(repo_ocr.ocr)

    def test_error_falls_back_to_onnx(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_host = _FakeHostClient(ocr_resp={"ok": False, "code": "ocr_failed", "error": "boom"})
            cv_client = CoreVisionOcrClient(files_dir=tmp, client=fake_host)
            repo_ocr = _FakeRepoOcr()
            install_core_vision_ocr(repo_ocr, cv_client)
            repo_ocr.instance_ocr()
            res = repo_ocr._infer(Image.new("RGB", (200, 200), (0, 0, 0)), False)
            self.assertEqual(res[0]["txt"], "onnx")
            self.assertEqual(repo_ocr.onnx_init_calls, 1)

    def test_init_failure_falls_back_to_onnx(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_host = _FakeHostClient(init_resp={"ok": False, "code": "ocr_init_failed", "error": "unavailable"})
            cv_client = CoreVisionOcrClient(files_dir=tmp, client=fake_host)
            repo_ocr = _FakeRepoOcr()
            install_core_vision_ocr(repo_ocr, cv_client)
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, "onnx_cpu")
            self.assertEqual(repo_ocr.onnx_init_calls, 1)

    def test_runtime_toggle_between_core_vision_and_onnx(self):
        with tempfile.TemporaryDirectory() as tmp:
            fake_host = _FakeHostClient(
                ocr_resp={"ok": True, "lines": [{"txt": "进入游戏", "box": [[0, 0], [40, 0], [40, 20], [0, 20]]}]}
            )
            cv_client = CoreVisionOcrClient(files_dir=tmp, client=fake_host)
            repo_ocr = _FakeRepoOcr()
            install_core_vision_ocr(repo_ocr, cv_client, prefer_core_vision=False)

            # Starts in ONNX CPU without touching Core Vision Kit HTTP endpoint.
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, "onnx_cpu")
            self.assertEqual(len(fake_host.calls), 0)
            self.assertEqual(repo_ocr.onnx_init_calls, 1)

            # Toggle ON -> releases ONNX instance and activates Core Vision Kit.
            set_ocr_preferred_mode(repo_ocr, "core_vision")
            self.assertIsNone(repo_ocr.ocr)
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, CORE_VISION_MODE)
            res = repo_ocr._infer(Image.new("RGB", (200, 200), (0, 0, 0)), False)
            self.assertEqual(res[0]["txt"], "进入游戏")

            # Toggle OFF -> switches back to ONNX CPU directly.
            set_ocr_preferred_mode(repo_ocr, "onnx_cpu")
            repo_ocr.instance_ocr()
            self.assertEqual(repo_ocr._resolved_mode, "onnx_cpu")
            self.assertEqual(repo_ocr.onnx_init_calls, 2)
            res2 = repo_ocr._infer(Image.new("RGB", (200, 200), (0, 0, 0)), False)
            self.assertEqual(res2[0]["txt"], "onnx")

    def test_parse_ocr_engine_mode_strict(self):
        self.assertEqual(parse_ocr_engine_mode("core_vision"), "core_vision")
        self.assertEqual(parse_ocr_engine_mode("onnx_cpu"), "onnx_cpu")
        self.assertIsNone(parse_ocr_engine_mode("bogus"))
        self.assertIsNone(parse_ocr_engine_mode(123))

    def test_control_server_ocr_routes(self):
        import urllib.error
        import urllib.request
        import json
        from m7a_bridge.control import ControlServer

        class _FakeService:
            def __init__(self):
                self.mode = "core_vision"

            def ocr_status_payload(self):
                return 200, {"ok": True, "requested_mode": self.mode, "active_mode": "core_vision_kit" if self.mode == "core_vision" else "onnx_cpu"}

            def set_ocr_engine(self, engine):
                parsed = parse_ocr_engine_mode(engine)
                if parsed is None:
                    return 400, {"ok": False, "code": "invalid_ocr_engine", "message": "bad"}
                self.mode = parsed
                return 200, {"ok": True, "requested_mode": parsed, "active_mode": "core_vision_kit" if parsed == "core_vision" else "onnx_cpu"}

        srv = ControlServer(_FakeService(), host="127.0.0.1", port=0)
        port = srv.start()
        try:
            with urllib.request.urlopen(f"http://127.0.0.1:{port}/ocr", timeout=3) as r:
                self.assertEqual(json.loads(r.read())["active_mode"], "core_vision_kit")
            req = urllib.request.Request(
                f"http://127.0.0.1:{port}/ocr/engine",
                data=json.dumps({"engine": "onnx_cpu"}).encode(),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=3) as r:
                self.assertEqual(json.loads(r.read())["active_mode"], "onnx_cpu")
            bad = urllib.request.Request(
                f"http://127.0.0.1:{port}/ocr/engine",
                data=json.dumps({"engine": "nope"}).encode(),
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with self.assertRaises(urllib.error.HTTPError) as ctx:
                urllib.request.urlopen(bad, timeout=3)
            self.assertEqual(ctx.exception.code, 400)
        finally:
            srv.stop()


if __name__ == "__main__":
    unittest.main()
