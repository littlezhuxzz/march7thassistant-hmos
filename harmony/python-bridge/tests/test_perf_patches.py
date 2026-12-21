"""Unit tests for runtime performance patches (image cache & pyramid match)."""
from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

import cv2
import numpy as np

from m7a_bridge.perf_patches import (
    configure_opencv_threads,
    install_fast_template_match,
    install_image_cache,
)


class _DummyImageUtils:
    read_calls = 0
    mask_calls = 0

    @staticmethod
    def read_image(image_path, flags=cv2.IMREAD_COLOR):
        _DummyImageUtils.read_calls += 1
        return cv2.imread(str(image_path), flags)

    @staticmethod
    def read_template_with_mask(target):
        _DummyImageUtils.mask_calls += 1
        img = cv2.imread(str(target), cv2.IMREAD_UNCHANGED)
        if img is not None and img.ndim == 3 and img.shape[2] == 4 and np.any(img[:, :, 3] < 255):
            return img[:, :, 3]
        return None

    @staticmethod
    def scale_and_match_template(screenshot, template, threshold=None, scale_range=None, mask=None):
        if mask is not None:
            res = cv2.matchTemplate(screenshot, template, cv2.TM_SQDIFF, mask=mask)
            mn, _, mn_loc, _ = cv2.minMaxLoc(res)
            return mn, mn_loc
        res = cv2.matchTemplate(screenshot, template, cv2.TM_CCOEFF_NORMED)
        _, mx, _, mx_loc = cv2.minMaxLoc(res)
        return mx, mx_loc


class PerfPatchesTests(unittest.TestCase):
    def test_configure_opencv_threads(self):
        threads = configure_opencv_threads(2)
        self.assertEqual(threads, 2)
        self.assertEqual(cv2.getNumThreads(), 2)

    def test_image_cache_hits_and_mutation_safety(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "tpl.png"
            arr = np.full((32, 48, 3), 120, dtype=np.uint8)
            cv2.imwrite(str(p), arr)

            _DummyImageUtils.read_calls = 0
            _DummyImageUtils.mask_calls = 0
            install_image_cache(_DummyImageUtils, max_items=8)

            a = _DummyImageUtils.read_image(p, cv2.IMREAD_COLOR)
            b = _DummyImageUtils.read_image(p, cv2.IMREAD_COLOR)
            self.assertEqual(_DummyImageUtils.read_calls, 1)
            a[:] = 0
            self.assertEqual(int(b[0, 0, 0]), 120)

            _DummyImageUtils.read_template_with_mask(p)
            _DummyImageUtils.read_template_with_mask(p)
            self.assertEqual(_DummyImageUtils.mask_calls, 1)

    def test_pyramid_match_finds_exact_location(self):
        rng = np.random.default_rng(7)
        scr = rng.integers(0, 255, size=(720, 1280, 3), dtype=np.uint8)
        tpl = scr[220:280, 540:680].copy()
        neg = rng.integers(0, 255, size=(60, 140, 3), dtype=np.uint8)

        install_fast_template_match(_DummyImageUtils)

        score, loc = _DummyImageUtils.scale_and_match_template(scr, tpl, threshold=0.9)
        self.assertGreater(score, 0.999)
        self.assertEqual(loc, (540, 220))

        neg_score, _ = _DummyImageUtils.scale_and_match_template(scr, neg, threshold=0.85)
        self.assertLess(neg_score, 0.5)


if __name__ == "__main__":
    unittest.main()
