"""Thread-safe service state shared by the CLI, the control HTTP server and the task bridge."""
from __future__ import annotations

import copy
import os
import threading
import time
from collections import deque
from typing import Any, Callable

from . import __version__


class ControlState:
    """Everything ``GET /status`` exposes, plus a ring buffer of recent logs."""

    def __init__(self, *, max_logs: int = 1200, echo: Callable[[str], None] | None = None) -> None:
        self._lock = threading.RLock()
        self._logs: deque[dict[str, Any]] = deque(maxlen=max(50, int(max_logs)))
        self._seq = 0
        self._echo = echo
        now = time.time()
        self._data: dict[str, Any] = {
            "ok": True,
            "service": "m7a-python-bridge",
            "version": __version__,
            "pid": os.getpid(),
            "state": "starting",
            "started_at": now,
            "updated_at": now,
            "host": {"base_url": None, "reachable": False, "login_state": "host_unreachable"},
            "login": {"logged_in": None, "entry_state": None, "ready": False, "login_state": "host_unreachable"},
            "task": self._idle_task(),
            "progress": {},
            "control": {"pause_state": "running", "paused": False, "pause_reason": None},
            "supported_tasks": [],
            "safe_presets": {},
            "sandbox": {},
            "error": None,
        }

    @staticmethod
    def _idle_task() -> dict[str, Any]:
        return {
            "id": None,
            "task": None,
            "state": "idle",
            "queued": False,
            "safe": None,
            "started_at": None,
            "finished_at": None,
            "elapsed_s": None,
            "result": None,
            "steps": [],
            "current_step": None,
            "summary": None,
            "cloud_stage": None,
            "cloud_progress": None,
            "message": None,
            "error_code": None,
            "run_seq": 0,
        }

    # ------------------------------------------------------------- mutations
    def update(self, **fields: Any) -> None:
        with self._lock:
            self._data.update(fields)
            self._data["updated_at"] = time.time()

    def patch(self, section: str, **fields: Any) -> None:
        with self._lock:
            current = self._data.get(section)
            if not isinstance(current, dict):
                current = {}
                self._data[section] = current
            current.update(fields)
            self._data["updated_at"] = time.time()

    def replace_task(self, task: dict[str, Any]) -> None:
        with self._lock:
            self._data["task"] = task
            self._data["updated_at"] = time.time()

    def clear_task(self) -> None:
        with self._lock:
            self._data["task"] = self._idle_task()
            self._data["progress"] = {}
            self._data["updated_at"] = time.time()

    def set_progress(self, progress: dict[str, Any]) -> None:
        with self._lock:
            self._data["progress"] = progress
            self._data["updated_at"] = time.time()

    # ------------------------------------------------------------------ logs
    def add_log(self, level: str, category: str, text: Any, *, time_ms: int | None = None,
                heading: bool = False) -> dict[str, Any]:
        now_ms = int(time_ms) if isinstance(time_ms, (int, float)) and time_ms > 0 else int(time.time() * 1000)
        message = str(text)
        if len(message) > 8000:
            message = message[:8000] + "…"
        with self._lock:
            self._seq += 1
            entry = {
                "seq": self._seq,
                "time_ms": now_ms,
                "level": str(level or "INFO").upper(),
                "category": str(category or "BRIDGE"),
                "text": message,
                "heading": bool(heading),
            }
            self._logs.append(entry)
            log_count = self._seq
        if self._echo is not None:
            try:
                stamp = time.strftime("%H:%M:%S", time.localtime(now_ms / 1000.0))
                self._echo(f"[{stamp}] [{entry['level']}] [{entry['category']}] {message}")
            except Exception:  # noqa: BLE001 - logging must never break a task
                pass
        return {"entry": entry, "log_count": log_count}

    def logs(self, *, since: int = 0, tail: int | None = None) -> dict[str, Any]:
        with self._lock:
            items = list(self._logs)
            total = self._seq
        if since and since > 0:
            items = [item for item in items if item["seq"] > int(since)]
        if tail is not None and tail >= 0:
            items = items[-int(tail):] if tail else []
        return {"ok": True, "logs": items, "log_count": total, "returned": len(items)}

    # -------------------------------------------------------------- snapshot
    def snapshot(self, *, log_tail: int = 80) -> dict[str, Any]:
        with self._lock:
            data = copy.deepcopy(self._data)
            logs = list(self._logs)[-max(0, int(log_tail)):]
            data["logs"] = logs
            data["log_count"] = self._seq
        data["ok"] = True
        return data
