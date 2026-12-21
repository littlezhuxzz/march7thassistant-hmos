"""Real capture + RapidOCR/ONNX on a real 1920x1080 game frame (no account, no cloud time)."""
from __future__ import annotations

import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.mock_host import MockHostServer  # noqa: E402

FIXTURE = str(H.FIXTURE_INGAME)


class CaptureAndOcrTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.core = H.ensure_ocr()
        cls.addClassCleanup(cls.core.shutdown_ocr)

    def test_ocr_runtime_is_onnx_not_ncnn(self):
        ocr = self.core.ocr
        self.assertIsNotNone(getattr(ocr, "ocr", None), "RapidOCR runtime should be initialised")
        self.assertEqual(getattr(ocr, "_resolved_mode", None), "onnx_cpu")
        self.assertFalse(bool(getattr(ocr, "_using_ncnn", False)))

    def test_mock_capture_frame_then_ocr_recognizes_chinese_text(self):
        with MockHostServer(phase="game_running", fixture=FIXTURE, auto_start=False) as server:
            controller, bridge, host = H.make_controller(self.core, server)
            try:
                image, position, scale = controller.capture_frame()
            finally:
                try:
                    controller.finish_run()
                except Exception:
                    pass
            self.assertEqual(image.size, (1920, 1080))
            self.assertEqual(scale, 1.0)
            self.assertEqual(position, (0, 0, 1920, 1080))
            self.assertEqual(server.mock.capture_calls, 1)
            started = time.monotonic()
            lines = self.core.ocr.recognize_multi_lines(image) or []
            elapsed = time.monotonic() - started
            texts = [str(item[1][0]) for item in lines if item and len(item) > 1]
            joined = "".join(texts)
            print(f"\n[ocr] real 1920x1080 game frame: {len(lines)} lines in {elapsed:.2f}s; first: {texts[:6]}")
            self.assertGreaterEqual(len(lines), 1, "OCR should find at least one text line in the real game frame")
            chinese = sum(1 for ch in joined if "\u4e00" <= ch <= "\u9fff")
            self.assertGreater(chinese, 0, f"expected Chinese text in game frame OCR, got: {joined[:200]}")
            # Also prove the standalone small sample still works after the game frame.
            from PIL import Image

            sample = Image.open(H.OCR_SAMPLE).convert("RGB")
            sample_lines = self.core.ocr.recognize_multi_lines(sample) or []
            self.assertGreaterEqual(len(sample_lines), 1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
