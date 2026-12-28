"""Task id aliases and result classification (including upstream hand-off results)."""
from __future__ import annotations

import unittest

from m7a_bridge.bridge import TaskBridge
from m7a_bridge.cli import _exit_code_for_task
from m7a_bridge.service import (
    DEFAULT_SUPPORTED_TASKS,
    SAFE_PRESETS,
    TASK_ALIASES,
    classify_result,
    normalize_task,
)
from m7a_bridge.state import ControlState

# Mirrors repo/Android/app/src/main/python/android_task.py :: WEBCLOUD_HANDOFFS.
HANDOFFS = {
    "dreamland_epilogue_walk": "10 关剧情已打完，还差尾声「回旋」：这段要自己跑图找艾莲，跑完再回来继续",
    "unknowable_tomb_locked": "「谁人的陵寝」还没解锁：前面的剧情关要自己打完，解锁后再回来开始",
    "unknowable_story_required": "遇到「混沌涟漪」剧情：这段要自己打完，再回来继续",
    "unknowable_timeout": "已到单局时限，先停在这里。对局还留着，再开始会接着打",
}


class TaskAliasTests(unittest.TestCase):
    def test_dreamland_aliases(self):
        self.assertEqual(normalize_task("DREAMLAND"), "DREAMLAND")
        self.assertEqual(normalize_task("dreamland"), "DREAMLAND")
        self.assertEqual(normalize_task("二相乐园游梦记"), "DREAMLAND")
        self.assertEqual(normalize_task("游梦记"), "DREAMLAND")

    def test_dreamland_is_listed(self):
        self.assertIn("DREAMLAND", DEFAULT_SUPPORTED_TASKS)
        self.assertIn("DREAMLAND", TASK_ALIASES.values())
        self.assertEqual(SAFE_PRESETS["DREAMLAND"], {})

    def test_unknown_task_still_normalizes(self):
        self.assertEqual(normalize_task("not-a-task"), "NOT_A_TASK")


class ClassifyResultTests(unittest.TestCase):
    def test_known_results(self):
        self.assertEqual(classify_result("success")["state"], "succeeded")
        self.assertEqual(classify_result("task_failed")["state"], "failed")
        self.assertEqual(classify_result("stopped")["state"], "stopped")
        self.assertEqual(classify_result("webview_not_logged_in")["state"], "login_required")

    def test_handoff_is_not_a_failure(self):
        for reason, guidance in HANDOFFS.items():
            outcome = classify_result(reason, HANDOFFS)
            self.assertEqual(outcome["state"], "handoff")
            self.assertEqual(outcome["result"], reason)
            self.assertEqual(outcome["message"], guidance)

    def test_unknown_result_without_handoffs_still_fails(self):
        self.assertEqual(classify_result("dreamland_epilogue_walk")["state"], "failed")
        self.assertEqual(classify_result(None)["state"], "failed")

    def test_exit_codes(self):
        self.assertEqual(_exit_code_for_task({"state": "succeeded"}), 0)
        self.assertEqual(_exit_code_for_task({"state": "handoff", "result": "dreamland_epilogue_walk"}), 5)
        self.assertEqual(_exit_code_for_task({"state": "failed", "result": "task_failed"}), 2)


class FinalizeStepsTests(unittest.TestCase):
    def _bridge_with_steps(self) -> TaskBridge:
        bridge = TaskBridge(ControlState())
        bridge.reportStep("领取奖励", "succeeded", "已领")
        bridge.reportStep("二相乐园游梦记", "started")
        return bridge

    def test_stopped_closes_started_step_and_is_idempotent(self):
        bridge = self._bridge_with_steps()
        steps = bridge.finalize_steps("stopped", detail="stopped")
        self.assertEqual(len(steps), 3)
        self.assertEqual(steps[-1]["name"], "二相乐园游梦记")
        self.assertEqual(steps[-1]["state"], "stopped")
        self.assertIsNone(steps[-1]["detail"])
        # Already succeeded step untouched; second call is a no-op
        self.assertEqual(steps[0]["state"], "succeeded")
        self.assertEqual(len(bridge.finalize_steps("stopped")), 3)

    def test_handoff_closes_started_step_with_guidance(self):
        bridge = self._bridge_with_steps()
        msg = HANDOFFS["dreamland_epilogue_walk"]
        steps = bridge.finalize_steps("handoff", detail=msg)
        self.assertEqual(steps[-1]["state"], "handoff")
        self.assertEqual(steps[-1]["detail"], msg)

    def test_failed_and_login_required_close_started_step(self):
        for terminal in ("failed", "login_required"):
            bridge = self._bridge_with_steps()
            steps = bridge.finalize_steps(terminal, detail="boom")
            self.assertEqual(steps[-1]["state"], "failed")
            self.assertEqual(steps[-1]["detail"], "boom")

    def test_succeeded_leaves_steps_unchanged(self):
        bridge = self._bridge_with_steps()
        steps = bridge.finalize_steps("succeeded", detail="ok")
        self.assertEqual(len(steps), 2)
        self.assertEqual(steps[-1]["state"], "started")


if __name__ == "__main__":
    unittest.main()
