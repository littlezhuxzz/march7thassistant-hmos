"""End-to-end shared-entry tests: repo/Android/.../android_task.py driven over the mock host."""
from __future__ import annotations

import json
import sys
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.bridge import TaskBridge  # noqa: E402
from m7a_bridge.host_http import HostClient, HttpWebHost  # noqa: E402
from m7a_bridge.mock_host import DEFAULT_TOKEN, MockHostServer  # noqa: E402
from m7a_bridge.service import SAFE_PRESETS  # noqa: E402
from m7a_bridge.state import ControlState  # noqa: E402

FIXTURE = str(H.FIXTURE_TITLE)


class AndroidTaskEntryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.core = H.core()
        cls.entry = cls.core.entry
        H.ensure_ocr()

    def _run_entry(self, server, task, overrides=None, *, ready_stub=None, frames_dir=None):
        """Run the shared entry with a real controller+host; automation steps are stubbed by the caller."""
        entry = self.entry
        core = self.core
        controller = core.controller_cls(cfg=core.cfg, logger=core.log)
        for key, value in {
            "_poll_interval_s": 0.03,
            "_queue_poll_interval_s": 0.03,
            "_first_frame_timeout_s": 5.0,
            "_login_hydrate_wait_s": 0.1,
            "_entry_ready_timeout_s": 4.0,
            "_interruption_check_interval_s": 999.0,
            "_ensure_page_timeout_ms": 5000,
        }.items():
            setattr(controller, key, value)
        core.set_controller(controller)
        bridge = TaskBridge(ControlState())
        bridge.reset_for_run()
        host = HttpWebHost(HostClient(server.base_url, DEFAULT_TOKEN))
        payload = dict(core.current_payload())
        payload.update(SAFE_PRESETS.get(task, {}))
        payload.update(overrides or {})
        self.addCleanup(core.reset_controller)
        patches = []
        if ready_stub is not None:
            patches.append(mock.patch.object(entry, "_wait_for_webcloud_game_ready", ready_stub))
        try:
            for item in patches:
                item.start()
            result = entry.run(
                workdir=str(core.paths.repo),
                token="",
                sdk=0,
                version="",
                model="",
                is_emulator=False,
                task=task,
                settings=json.dumps(payload, ensure_ascii=False),
                panel_off=False,
                mute_game=False,
                language="zh_CN",
                bridge=bridge,
                frames_dir=str(frames_dir or (H.STATE_DIR / "frames")),
                run_mode=entry.RUN_MODE_WEBVIEW_CLOUD,
                web_host=host,
            )
        finally:
            for item in reversed(patches):
                item.stop()
            core.reset_controller()
        return result, bridge

    def test_logged_out_entry_returns_not_logged_in_without_any_click_or_input(self):
        entry = self.entry
        called = []

        def boom(*args, **kwargs):
            called.append(True)
            raise AssertionError("game-ready loop must not run when logged out")

        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=False) as server:
            result, bridge = self._run_entry(server, "ROUTINE", ready_stub=boom)
            mock_host = server.mock
            self.assertEqual(result, "webview_not_logged_in")
            self.assertEqual(called, [])
            self.assertEqual(mock_host.click_enter_calls, 0)
            self.assertEqual(mock_host.select_queue_calls, 0)
            self.assertEqual(mock_host.key_events, [])
            self.assertEqual(mock_host.mouse_events, [])
            self.assertEqual(mock_host.capture_calls, 0)
            self.assertEqual(mock_host.evals, [], "no clickEnter / start scripts at login")
            self.assertEqual(mock_host.stop_game_calls, 0)
            self.assertEqual(mock_host.bridge_methods(), ["releaseAll", "releaseAll"],
                             "finish_run only releases inputs; no stopGame without a stream")
            texts = [item["text"] for item in bridge.state.snapshot(log_tail=200)["logs"]]
            self.assertTrue(any("LOGGED_OUT" in text for text in texts), texts)
            self.assertFalse(any("游戏进入就绪" in text for text in texts))

    def test_routine_logged_in_runs_shared_entry_end_to_end_on_mock(self):
        entry = self.entry
        ready_calls = []

        def fake_ready(*args, **kwargs):
            ready_calls.append(True)
            return True

        def fake_routine(cfg, *, on_summary=None, on_step=None):
            if on_summary is not None:
                on_summary("模拟的日常汇总")
            if on_step is not None:
                on_step("清体力", "started")
                on_step("清体力", "succeeded", "模拟通过")
            return True

        with MockHostServer(phase="lobby", fixture=FIXTURE, auto_start=True, queue_probes=2, loading_probes=1) as server:
            with mock.patch.object(entry, "_run_webcloud_routine", fake_routine):
                result, bridge = self._run_entry(server, "ROUTINE", ready_stub=fake_ready)
            mock_host = server.mock
            self.assertEqual(result, "success")
            self.assertEqual(len(ready_calls), 1, "stub stands in for the title/start-game click loop")
            self.assertEqual(mock_host.click_enter_calls, 1)
            self.assertEqual(mock_host.select_queue_calls, 0)
            self.assertEqual(mock_host.key_events, [])
            self.assertEqual(mock_host.mouse_events, [])
            self.assertGreaterEqual(mock_host.capture_calls, 1)
            self.assertEqual(mock_host.stop_game_calls, 1)
            self.assertEqual(mock_host.phase, "lobby")
            self.assertIn("stopGame", mock_host.bridge_methods())
            self.assertEqual(bridge.summary, "模拟的日常汇总")
            self.assertEqual(bridge.steps, [
                {"name": "清体力", "state": "started", "detail": None, "time_ms": bridge.steps[0]["time_ms"]},
                {"name": "清体力", "state": "succeeded", "detail": "模拟通过", "time_ms": bridge.steps[1]["time_ms"]},
            ])
            logs = bridge.state.snapshot(log_tail=300)["logs"]
            texts = [item["text"] for item in logs]
            self.assertTrue(any("OCR 运行时就绪" in text for text in texts))
            self.assertTrue(any("任务收尾" in text for text in texts))
            self.assertTrue(any("已确认云游戏串流断开" in text for text in texts))

    def test_daily_safe_preset_runs_daily_step_without_power_spending(self):
        entry = self.entry
        from tasks.daily.daily import Daily

        seen = {}

        def fake_daily_run(*, full_run=False, on_summary=None, **kwargs):
            cfg = self.core.cfg
            seen.update({
                "full_run": full_run,
                "daily_enable": bool(cfg.daily_enable),
                "daily_memory_one_enable": bool(cfg.daily_memory_one_enable),
                "daily_material_enable": bool(cfg.daily_material_enable),
                "power_enable": bool(cfg.power_enable),
                "use_fuel": bool(cfg.use_fuel),
                "echo_of_war_enable": bool(cfg.echo_of_war_enable),
                "break_down_level_four_relicset": bool(cfg.break_down_level_four_relicset),
                "activity_enable": bool(cfg.activity_enable),
            })
            if on_summary is not None:
                on_summary("每日实训完成（模拟）")
            return True

        with MockHostServer(phase="lobby", fixture=FIXTURE, auto_start=True, queue_probes=2, loading_probes=1) as server:
            with mock.patch.object(Daily, "run", staticmethod(fake_daily_run)):
                result, bridge = self._run_entry(server, "DAILY", overrides={
                    "daily_memory_one_enable": True,  # explicit user override wins over the safe preset
                    "daily_material_enable": False,
                }, ready_stub=lambda *a, **k: True)
            mock_host = server.mock
            self.assertEqual(result, "success")
            self.assertEqual(seen["full_run"], False)
            self.assertTrue(seen["daily_enable"], "DAILY must keep 每日实训 enabled")
            self.assertTrue(seen["daily_memory_one_enable"], "request settings override the safe preset")
            self.assertFalse(seen["daily_material_enable"])
            self.assertFalse(seen["power_enable"], "safe DAILY must not enable power spending")
            self.assertFalse(seen["use_fuel"])
            self.assertFalse(seen["echo_of_war_enable"])
            self.assertFalse(seen["break_down_level_four_relicset"])
            self.assertFalse(seen["activity_enable"])
            step_states = [(step["name"], step["state"]) for step in bridge.steps]
            self.assertEqual(step_states, [("每日实训", "started"), ("每日实训", "succeeded")])
            self.assertEqual(bridge.steps[-1]["detail"], "每日实训完成（模拟）")
            self.assertEqual(bridge.summary, "每日实训完成（模拟）")
            self.assertEqual(mock_host.click_enter_calls, 1)
            self.assertEqual(mock_host.key_events, [])
            self.assertEqual(mock_host.mouse_events, [])
            self.assertEqual(mock_host.stop_game_calls, 1)

    def test_safe_presets_only_use_setting_keys(self):
        known = set(self.entry.SETTING_KEYS)
        tasks = set(self.entry.WEBCLOUD_TASKS)
        for task, preset in SAFE_PRESETS.items():
            self.assertIn(task, tasks)
            self.assertEqual(sorted(set(preset) - known), [], f"{task} safe preset has unknown keys")
        # The repo's own validator must accept every preset merged with the sandbox config.
        base = self.core.current_payload()
        for task in ("DAILY", "POWER", "ROUTINE", "REDEEM"):
            if task not in tasks:
                continue
            merged = {**base, **SAFE_PRESETS.get(task, {})}
            values = self.core.validate_payload(merged)
            self.assertEqual(values["control_backend"], "cloud")
            self.assertEqual(values["ui_profile"], "pc_1080")
            self.assertFalse(values["notification_enable"])
            self.assertEqual(values["cloud_game_login_timeout"], 10)


if __name__ == "__main__":
    unittest.main(verbosity=2)
