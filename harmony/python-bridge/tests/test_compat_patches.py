"""Unit tests for HarmonyOS compatibility patches (non-android sys.platform)."""
from __future__ import annotations

import builtins
from pathlib import Path
import sys
import types
import unittest
from unittest import mock

import numpy as np
from PIL import Image

from m7a_bridge.compat_patches import (
    install_all_compat_patches,
    install_dreamland_compat,
    install_dreamland_entry_compat,
    install_screenshot_util_compat,
    install_task_steps_compat,
    install_unknowable_compat,
)

_REPO_ROOT = str(Path(__file__).resolve().parents[3] / "repo")


class _DummyPauseCtl:
    def check_stop(self) -> None:
        return None

    def is_paused(self) -> bool:
        return False

    def checkpoint(self) -> None:
        return None


class CompatPatchesTests(unittest.TestCase):
    def _make_fake_dreamland_io(self, platform_name: str = "linux"):
        io_mod = types.ModuleType("tools.dreamland.io")
        io_mod.sys = types.SimpleNamespace(platform=platform_name)
        io_mod.ANDROID_OCR_BUDGET = 0.6
        io_mod._paused = 0.0
        io_mod._credited = []
        io_mod.GameUnavailable = type("GameUnavailable", (RuntimeError,), {})
        io_mod.Frame = lambda image, bgr, region, scale: types.SimpleNamespace(
            image=image, bgr=bgr, region=region, scale=scale
        )
        io_mod.control_backend = lambda: "cloud"
        io_mod.wait_out_pause = lambda: False
        io_mod.paused_seconds = lambda: io_mod._paused
        io_mod._credit_passive_wait = lambda elapsed: io_mod._credited.append(elapsed) if elapsed > 0 else None
        io_mod.to_canonical_bgr = lambda image: np.zeros((1080, 1920, 3), dtype=np.uint8)

        def orig_capture():
            raise AssertionError("desktop selenium capture_frame branch should not run")

        def orig_ocr(frame, *, min_score=0.65):
            # Simulate a 1.0s OCR call with 0.25s pause inside it (not possible here,
            # so test explicitly checks paused delta subtraction).
            io_mod._paused += 0.25
            return ["line"]

        io_mod.capture_frame = orig_capture
        io_mod.ocr_frame = orig_ocr
        return io_mod

    def test_dreamland_capture_frame_skips_selenium_on_linux(self):
        io_mod = self._make_fake_dreamland_io("linux")
        orig_capture = io_mod.capture_frame
        entry_stub = types.ModuleType("tools.dreamland.entry")
        entry_stub.capture_frame = orig_capture

        auto_mod = types.ModuleType("module.automation")
        auto_mod.auto = types.SimpleNamespace()
        shot_mod = types.ModuleType("module.automation.screenshot")
        img = Image.new("RGB", (1920, 1080))
        shot_mod.Screenshot = types.SimpleNamespace(take_screenshot=lambda title: (img, (0, 0, 1920, 1080), 1.0))
        cfg_mod = types.ModuleType("module.config")
        cfg_mod.cfg = types.SimpleNamespace(game_title_name="崩坏：星穹铁道")
        pause_mod = types.ModuleType("utils.pause")
        pause_mod.pause_ctl = _DummyPauseCtl()

        real_import = builtins.__import__

        def block_selenium(name, *args, **kwargs):
            if name == "selenium" or name.startswith("selenium."):
                raise ModuleNotFoundError("No module named 'selenium'")
            return real_import(name, *args, **kwargs)

        with mock.patch.dict(sys.modules, {
            "tools.dreamland.entry": entry_stub,
            "module.automation": auto_mod,
            "module.automation.screenshot": shot_mod,
            "module.config": cfg_mod,
            "utils.pause": pause_mod,
        }), mock.patch("builtins.__import__", side_effect=block_selenium):
            self.assertTrue(install_dreamland_compat(io_mod))
            # Idempotent second call
            self.assertTrue(install_dreamland_compat(io_mod))
            # Bound reference in already-imported submodule is updated too
            self.assertIs(entry_stub.capture_frame, io_mod.capture_frame)

            frame = io_mod.capture_frame()
            self.assertIs(frame.image, img)
            self.assertEqual(frame.region, (0, 0, 1920, 1080))
            self.assertEqual(frame.scale, 1.0)
            self.assertIs(auto_mod.auto.screenshot, img)

            # Empty screenshot raises GameUnavailable identically to upstream
            shot_mod.Screenshot.take_screenshot = lambda title: None
            with self.assertRaises(io_mod.GameUnavailable):
                io_mod.capture_frame()

    def test_dreamland_ocr_frame_credits_passive_wait_without_pause_double_count(self):
        io_mod = self._make_fake_dreamland_io("linux")
        install_dreamland_compat(io_mod)
        install_dreamland_compat(io_mod)  # must not double-wrap

        clock = iter([10.0, 11.25])  # 1.25s wall, 0.25s paused => 1.0s pure, budget 0.6s => credit 0.4s
        with mock.patch("m7a_bridge.compat_patches.time.monotonic", side_effect=lambda: next(clock)):
            lines = io_mod.ocr_frame(object(), min_score=0.7)
        self.assertEqual(lines, ["line"])
        self.assertEqual(len(io_mod._credited), 1)
        self.assertAlmostEqual(io_mod._credited[0], 0.4, places=3)

        # On real android, wrapper must not double-credit
        io_mod_android = self._make_fake_dreamland_io("android")
        install_dreamland_compat(io_mod_android)
        io_mod_android.ocr_frame(object())
        self.assertEqual(io_mod_android._credited, [])

    def test_dreamland_real_repo_capture_frame_succeeds_without_selenium(self):
        added = _REPO_ROOT not in sys.path
        if added:
            sys.path.insert(0, _REPO_ROOT)
        try:
            import tools.dreamland.io as real_io
        finally:
            if added and _REPO_ROOT in sys.path:
                sys.path.remove(_REPO_ROOT)

        install_dreamland_compat(real_io)
        img = Image.new("RGB", (1920, 1080))
        auto_mod = types.ModuleType("module.automation")
        auto_mod.auto = types.SimpleNamespace()
        shot_mod = types.ModuleType("module.automation.screenshot")
        shot_mod.Screenshot = types.SimpleNamespace(take_screenshot=lambda title: (img, (0, 0, 1920, 1080), 1.0))
        cfg_mod = types.ModuleType("module.config")
        cfg_mod.cfg = types.SimpleNamespace(game_title_name="崩坏：星穹铁道")
        pause_mod = types.ModuleType("utils.pause")
        pause_mod.pause_ctl = _DummyPauseCtl()

        real_import = builtins.__import__

        def block_selenium(name, *args, **kwargs):
            if name == "selenium" or name.startswith("selenium."):
                raise ModuleNotFoundError("No module named 'selenium'")
            return real_import(name, *args, **kwargs)

        with mock.patch.object(real_io, "control_backend", return_value="cloud"), mock.patch.dict(sys.modules, {
            "module.automation": auto_mod,
            "module.automation.screenshot": shot_mod,
            "module.config": cfg_mod,
            "utils.pause": pause_mod,
        }), mock.patch("builtins.__import__", side_effect=block_selenium):
            frame = real_io.capture_frame()
            self.assertIs(frame.image, img)
            self.assertEqual(frame.bgr.shape, (1080, 1920, 3))

    def test_unknowable_and_error_screenshot_compat(self):
        unk_mod = types.SimpleNamespace(_is_android=lambda: False)
        self.assertTrue(install_unknowable_compat(unk_mod))
        self.assertTrue(unk_mod._is_android())
        self.assertTrue(install_unknowable_compat(unk_mod))

        called = []

        def desktop_save(logger, **kwargs):
            called.append(True)
            return "/tmp/x.png"

        steps_mod = types.SimpleNamespace(save_error_screenshot=desktop_save)
        util_mod = types.SimpleNamespace(save_error_screenshot=desktop_save)
        self.assertTrue(install_task_steps_compat(steps_mod))
        self.assertTrue(install_screenshot_util_compat(util_mod))
        self.assertIsNone(steps_mod.save_error_screenshot(None, error="boom"))
        self.assertIsNone(util_mod.save_error_screenshot(None, error="boom"))
        self.assertEqual(called, [])

    def test_dreamland_reply_ellen_sms_exits_quest_and_journal_overlays(self):
        pressed: list[str] = []
        screens = iter([
            "全部任务 | 查看艾莲的短信 | 开始追踪",
            "活动札记 | 二相乐园游梦记",
            "12ms",
            "新消息通知 | 艾莲",
        ])
        orig_calls: list[dict] = []

        def fake_orig(*, max_seconds=35.0, echo=None, skip=None):
            orig_calls.append({"max_seconds": max_seconds, "skip": skip})
            return True

        entry_mod = types.ModuleType("tools.dreamland.entry")
        entry_mod.should_skip_story = lambda: True
        entry_mod.work_clock = lambda: 0.0
        entry_mod.wait_for_frame = lambda timeout: object()
        entry_mod.ocr_frame = lambda frame: [next(screens)]
        entry_mod.joined_text = lambda lines: lines[0]
        entry_mod.find_line = lambda lines, *kw, **kwargs: None
        entry_mod.press_key = lambda key, hold=0.2: pressed.append(key)
        entry_mod.click_xy = lambda frame, x, y: None
        entry_mod.sleep_work = lambda s: None
        entry_mod.message_hotkey = lambda: "p"
        entry_mod.reply_ellen_sms = fake_orig

        flow_stub = types.ModuleType("tools.dreamland.flow")
        flow_stub.reply_ellen_sms = fake_orig

        with mock.patch.dict(sys.modules, {"tools.dreamland.flow": flow_stub}):
            self.assertTrue(install_dreamland_entry_compat(entry_mod))
            self.assertTrue(install_dreamland_entry_compat(entry_mod))
            self.assertIs(flow_stub.reply_ellen_sms, entry_mod.reply_ellen_sms)
            self.assertTrue(entry_mod.reply_ellen_sms(max_seconds=30.0, skip=True))

        self.assertEqual(pressed, ["esc", "esc", "p"])
        self.assertEqual(len(orig_calls), 1)

    def test_dreamland_reply_ellen_sms_handles_fullscreen_contact_list_and_reply(self):
        clicked: list[tuple[float, float]] = []
        bright_frame = types.SimpleNamespace(bgr=np.full((1080, 1920, 3), 235, dtype=np.uint8))
        reply_ln = types.SimpleNamespace(text="马上就到", cx=1200.0, cy=820.0)
        ellen_ln = types.SimpleNamespace(text="艾莲", cx=200.0, cy=155.0)
        screens = iter([
            [types.SimpleNamespace(text="请选择联系人", cx=1200.0, cy=500.0), ellen_ln],
            [types.SimpleNamespace(text="更换对话框", cx=1700.0, cy=50.0), reply_ln],
            [types.SimpleNamespace(text="更换对话框", cx=1700.0, cy=50.0)],
            [types.SimpleNamespace(text="更换对话框", cx=1700.0, cy=50.0)],
            [types.SimpleNamespace(text="更换对话框", cx=1700.0, cy=50.0)],
        ])

        entry_mod = types.ModuleType("tools.dreamland.entry")
        entry_mod.should_skip_story = lambda: True
        entry_mod.work_clock = lambda: 0.0
        entry_mod.wait_for_frame = lambda timeout: bright_frame
        entry_mod.ocr_frame = lambda frame: next(screens)
        entry_mod.joined_text = lambda lines: " | ".join(ln.text for ln in lines)
        entry_mod.find_line = lambda lines, kw, **kwargs: next((ln for ln in lines if kw in ln.text), None)
        entry_mod.press_key = lambda key, hold=0.2: None
        entry_mod.click_xy = lambda frame, x, y: clicked.append((x, y))
        entry_mod.sleep_work = lambda s: None
        entry_mod.message_hotkey = lambda: "p"
        entry_mod.reply_ellen_sms = lambda **kwargs: (_ for _ in ()).throw(AssertionError("should close directly"))

        self.assertTrue(install_dreamland_entry_compat(entry_mod))
        self.assertTrue(entry_mod.reply_ellen_sms(max_seconds=30.0, skip=True))
        self.assertEqual(clicked, [(200.0, 155.0), (1200.0, 820.0), (1862, 48)])

    def test_dreamland_reply_ellen_sms_raises_epilogue_on_reprise_quest_page(self):
        epilogue_cls = type("EpilogueWalkRequired", (RuntimeError,), {"reason": "dreamland_epilogue_walk"})
        entry_mod = types.ModuleType("tools.dreamland.entry")
        entry_mod.EpilogueWalkRequired = epilogue_cls
        entry_mod.should_skip_story = lambda: True
        entry_mod.work_clock = lambda: 0.0
        entry_mod.wait_for_frame = lambda timeout: object()
        entry_mod.ocr_frame = lambda frame: ["全部任务 | 「嗯呢」乐园交响·回旋 | 查看艾莲的短信"]
        entry_mod.joined_text = lambda lines: lines[0]
        entry_mod.find_line = lambda lines, *kw, **kwargs: None
        entry_mod.reply_ellen_sms = lambda **kwargs: False

        self.assertTrue(install_dreamland_entry_compat(entry_mod))
        with self.assertRaises(epilogue_cls):
            entry_mod.reply_ellen_sms(max_seconds=30.0, skip=True)

    def test_dreamland_has_overworld_hud_handles_parlor_car_without_ping(self):
        io_mod = self._make_fake_dreamland_io("linux")
        orig_hud = lambda lines: False
        io_mod.has_overworld_hud = orig_hud
        entry_stub = types.ModuleType("tools.dreamland.entry")
        entry_stub.has_overworld_hud = orig_hud

        with mock.patch.dict(sys.modules, {"tools.dreamland.entry": entry_stub}):
            self.assertTrue(install_dreamland_compat(io_mod))
            self.assertIs(entry_stub.has_overworld_hud, io_mod.has_overworld_hud)
            self.assertTrue(io_mod.has_overworld_hud([types.SimpleNamespace(text="观景车厢", cx=120.0, cy=36.0)]))
            self.assertTrue(io_mod.has_overworld_hud([types.SimpleNamespace(text="Enter", cx=115.0, cy=995.0)]))
            self.assertTrue(io_mod.has_overworld_hud([types.SimpleNamespace(text="前往拓境探游「笑声汇聚的幕后」", cx=260.0, cy=320.0)]))
            self.assertFalse(io_mod.has_overworld_hud([types.SimpleNamespace(text="开始战斗", cx=1600.0, cy=960.0)]))

    def test_host_http_ensure_page_ready_waits_for_reload_completion(self):
        import json
        from m7a_bridge.host_http import HttpWebHost, OFFICIAL_CLOUD_URL, VIEWPORT_GAME_1080

        statuses = iter([
            {"ok": True, "url": OFFICIAL_CLOUD_URL, "pageLoads": 3, "isLoading": False, "bridgeReady": True, "renderAlive": True},
            {"ok": True, "url": OFFICIAL_CLOUD_URL, "pageLoads": 3, "isLoading": True, "bridgeReady": True, "renderAlive": True},
            {"ok": True, "url": OFFICIAL_CLOUD_URL, "pageLoads": 4, "isLoading": True, "bridgeReady": False, "renderAlive": True},
            {"ok": True, "url": OFFICIAL_CLOUD_URL, "pageLoads": 4, "isLoading": True, "bridgeReady": False, "renderAlive": True},
            {"ok": True, "url": OFFICIAL_CLOUD_URL, "pageLoads": 4, "isLoading": False, "bridgeReady": True, "renderAlive": True},
        ])
        probe_calls = []

        class _FakeClient:
            def status(self, timeout=5.0):
                return next(statuses)

            def reload(self, timeout=8.0):
                return {"ok": True}

            def raw_probe(self, timeout_ms=3000):
                probe_calls.append(timeout_ms)
                return {"ok": True, "bridgeVersion": "2026.12.1"}, None

        host = HttpWebHost(_FakeClient())
        with mock.patch("m7a_bridge.host_http.time.sleep", return_value=None):
            res_mode = json.loads(host.setViewportMode(VIEWPORT_GAME_1080))
            self.assertTrue(res_mode["ok"])
            res_ready = json.loads(host.ensurePageReady(OFFICIAL_CLOUD_URL, VIEWPORT_GAME_1080, 10_000))
            self.assertTrue(res_ready["ok"])
            # Probe should run only after reload finishes (pageLoads=4, isLoading=False).
            self.assertEqual(len(probe_calls), 1)


if __name__ == "__main__":
    unittest.main()
