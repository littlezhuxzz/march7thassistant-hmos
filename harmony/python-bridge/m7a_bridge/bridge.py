"""Python-side replacement for the Kotlin ``TaskRun`` bridge.

``repo/Android/app/src/main/python/android_task.py`` and the shared controller
call these callback names as if they were talking to Chaquopy/Kotlin. Here they
update :class:`m7a_bridge.state.ControlState` and the shared pause controller.
"""
from __future__ import annotations

import json
import threading
import time
from typing import Any

from .state import ControlState


class TaskBridge:
    """TaskRun-like bridge object passed to ``android_task.run(...)``."""

    def __init__(self, state: ControlState) -> None:
        self.state = state
        self._lock = threading.RLock()
        self._cancelled = False
        self._steps: list[dict[str, Any]] = []
        self._summary: str | None = None
        self._current_step: str | None = None
        self._pause = None
        self._verify = None

    # ----------------------------------------------------------- lifecycle
    def reset_for_run(self) -> None:
        with self._lock:
            self._cancelled = False
            self._steps = []
            self._summary = None
            self._current_step = None
            self._pause = None
            self._verify = None

    def cancel(self) -> None:
        with self._lock:
            if self._cancelled:
                return
            self._cancelled = True
        pause = self._pause_controller()
        if pause is not None:
            try:
                if pause.enabled:
                    pause.request_stop()
            except Exception as exc:  # noqa: BLE001
                self.state.add_log("WARNING", "BRIDGE", f"向暂停控制器发送停止指令失败：{exc}")

    @property
    def cancelled(self) -> bool:
        return self._cancelled

    def _pause_controller(self):
        if self._pause is not None:
            return self._pause
        try:
            from utils.pause import pause_ctl

            return pause_ctl
        except Exception:  # noqa: BLE001 - pause module only exists once the core is bootstrapped
            return None

    # ------------------------------------------------- Kotlin TaskRun methods
    def isCancelled(self) -> bool:
        if self._cancelled:
            return True
        pause = self._pause_controller()
        try:
            return bool(pause is not None and pause.stop_requested)
        except Exception:  # noqa: BLE001
            return False

    def isPaused(self) -> bool:
        pause = self._pause_controller()
        try:
            return bool(pause is not None and pause.is_paused())
        except Exception:  # noqa: BLE001
            return False

    def log(self, time_ms: int, level: str, category: str, message: Any, heading: bool = False) -> None:
        self.state.add_log(level, category, message, time_ms=time_ms, heading=heading)

    def reportStep(self, name: str, state_name: str, detail: Any = None) -> None:
        detail_text = None if detail is None else str(detail)
        with self._lock:
            if state_name == "started":
                self._current_step = str(name)
            self._steps.append({"name": str(name), "state": str(state_name), "detail": detail_text,
                                "time_ms": int(time.time() * 1000)})
            steps = list(self._steps)
            current = self._current_step
        self.state.patch("task", steps=steps, current_step=current)
        text = f"步骤「{name}」{state_name}"
        if detail_text:
            text += f"：{detail_text}"
        level = {"succeeded": "INFO", "started": "INFO"}.get(str(state_name), "WARNING")
        self.state.add_log(level, "STEP", text)

    def finalize_steps(self, final_state: str, detail: Any = None) -> list[dict[str, Any]]:
        """Close any steps left in ``started`` when a run exits without completing them.

        Upstream ``android_task.py`` returns directly on cancel, fatal errors, and
        ``WEBCLOUD_HANDOFFS`` without calling ``reportStep(...)``.
        """
        state_map = {
            "stopped": "stopped",
            "cancelled": "stopped",
            "handoff": "handoff",
            "failed": "failed",
            "login_required": "failed",
        }
        closing_state = state_map.get(str(final_state))
        with self._lock:
            if closing_state is not None:
                latest_by_name: dict[str, str] = {}
                order: list[str] = []
                for entry in self._steps:
                    name = str(entry.get("name") or "")
                    if not name:
                        continue
                    if name not in latest_by_name:
                        order.append(name)
                    latest_by_name[name] = str(entry.get("state") or "")
                now_ms = int(time.time() * 1000)
                closing_detail = None if closing_state == "stopped" else (None if detail is None else str(detail))
                for name in order:
                    if latest_by_name[name] == "started":
                        self._steps.append({
                            "name": name,
                            "state": closing_state,
                            "detail": closing_detail,
                            "time_ms": now_ms,
                        })
            return list(self._steps)

    def reportSummary(self, text: Any) -> None:
        summary = str(text or "")
        with self._lock:
            self._summary = summary
        self.state.patch("task", summary=summary)
        if summary:
            self.state.add_log("INFO", "RESULT", summary)

    def reportProgress(self, text: Any) -> None:
        try:
            parsed = json.loads(text) if isinstance(text, (str, bytes)) else text
        except Exception:  # noqa: BLE001
            parsed = {"raw": str(text)}
        if not isinstance(parsed, dict):
            parsed = {"value": parsed}
        self.state.set_progress(parsed)

    def ocrStarting(self) -> None:
        self.state.add_log("INFO", "OCR", "正在初始化 OCR 运行时")

    def ocrReady(self, elapsed_ms: Any = None) -> None:
        try:
            ms = int(elapsed_ms)
        except (TypeError, ValueError):
            ms = 0
        self.state.add_log("INFO", "OCR", f"OCR 运行时就绪（{ms} ms）")

    def webPageReady(self) -> None:
        self.state.add_log("INFO", "CLOUD", "官方云游戏页面已就绪")

    def gameReady(self, elapsed_ms: Any = None) -> None:
        try:
            ms = int(elapsed_ms)
        except (TypeError, ValueError):
            ms = 0
        self.state.patch("task", game_ready_ms=ms, cloud_stage="game")
        self.state.add_log("INFO", "CLOUD", f"云游戏进入游戏就绪（{ms} ms）")

    def cleaning(self) -> None:
        self.state.add_log("INFO", "CLOUD", "任务收尾：释放输入并退出云游戏串流")

    def webExitConfirmed(self) -> None:
        self.state.patch("task", exit_confirmed=True)
        self.state.add_log("INFO", "CLOUD", "已确认云游戏串流断开")

    def webLoginChanged(self, state_name: str) -> None:
        self.state.patch("login", bridge_state=str(state_name))
        self.state.add_log("INFO", "CLOUD", f"登录态变化：{state_name}")

    def cloudState(self, stage: str, progress: Any = None) -> None:
        self.state.patch("task", cloud_stage=str(stage), cloud_progress=progress)
        text = f"云游戏阶段：{stage}"
        if progress:
            text += f"（{progress}）"
        self.state.add_log("INFO", "CLOUD", text)

    def onPauseStateChanged(self, pause_state: Any) -> None:
        name = str(pause_state)
        self.state.patch("control", pause_state=name, paused=name in ("paused", "pausing"))
        self.state.add_log("INFO", "PAUSE", f"暂停状态：{name}")

    def registerPauseController(self, pause: Any, verify: Any = None) -> None:
        with self._lock:
            self._pause = pause
            self._verify = verify

    # -------------------------------------------------------- service helpers
    def request_pause(self) -> bool:
        pause = self._pause_controller()
        if pause is None or not pause.enabled:
            return False
        pause.request_pause()
        return True

    def request_resume(self) -> bool:
        pause = self._pause_controller()
        if pause is None or not pause.enabled:
            return False
        pause.request_resume()
        return True

    @property
    def steps(self) -> list[dict[str, Any]]:
        return list(self._steps)

    @property
    def summary(self) -> str | None:
        return self._summary
