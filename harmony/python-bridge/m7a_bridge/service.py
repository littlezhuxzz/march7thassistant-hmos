"""Cloud task service: login gate, task queue, settings presets and the shared entry call."""
from __future__ import annotations

import json
import threading
import time
import traceback
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

from . import bootstrap
from .bridge import TaskBridge
from .control import ControlServer
from .host_http import (
    DEFAULT_HOST_TOKEN,
    DEFAULT_HOST_TOKEN_HEADER,
    DEFAULT_HOST_URL,
    HttpWebHost,
    HostClient,
    summarize_host,
)
from .state import ControlState

GAME_URL = bootstrap.GAME_URL
DEFAULT_CONTROL_PORT = 17892
DEFAULT_SUPPORTED_TASKS = ("ROUTINE", "DAILY", "POWER", "REDEEM", "MAIN", "DREAMLAND")
STATUS_LOG_TAIL = 80

TASK_ALIASES = {
    "ROUTINE": "ROUTINE",
    "DAILY": "DAILY",
    "POWER": "POWER",
    "REDEEM": "REDEEM",
    "REDEMPTION": "REDEEM",
    "MAIN": "MAIN",
    "CURRENCY_WARS": "CURRENCY_WARS",
    "CURRENCY_WARS_LOOP": "CURRENCY_WARS_LOOP",
    "DIVERGENT": "DIVERGENT",
    "DIVERGENT_LOOP": "DIVERGENT_LOOP",
    "FORGOTTEN_HALL": "FORGOTTEN_HALL",
    "PURE_FICTION": "PURE_FICTION",
    "APOCALYPTIC": "APOCALYPTIC",
    "UNKNOWABLE": "UNKNOWABLE",
    "DREAMLAND": "DREAMLAND",
    "REDEMPTION_CODE": "REDEEM",
    "日常": "ROUTINE",
    "每日实训": "DAILY",
    "清体力": "POWER",
    "兑换码": "REDEEM",
    "完整运行": "MAIN",
    "二相乐园游梦记": "DREAMLAND",
    "游梦记": "DREAMLAND",
}
# Tasks where "safe" defaults to true: no fuel / reserved trailblaze power /
# echo of war / weekly extras, so the first end-to-end tests cannot spend paid
# resources beyond the task's own purpose.
SAFE_DEFAULT_TASKS = frozenset(("DAILY", "POWER"))

# "safe" presets overlayed on the sandbox config for one run only.
SAFE_PRESETS: dict[str, dict[str, Any]] = {
    "DAILY": {
        "daily_enable": True,
        "daily_memory_one_enable": False,
        "daily_material_enable": False,
        "power_enable": False,
        "power_plan": [],
        "power_plan_keep": False,
        "power_plan_continue": False,
        "use_fuel": False,
        "use_reserved_trailblaze_power": False,
        "prefer_fuel_tickets": False,
        "echo_of_war_enable": False,
        "build_target_enable": False,
        "break_down_level_four_relicset": False,
        "activity_enable": False,
        "currencywars_enable": False,
        "weekly_divergent_enable": False,
        "forgottenhall_enable": False,
        "purefiction_enable": False,
        "apocalyptic_enable": False,
        "asset_manager_enable": False,
    },
    "POWER": {
        "power_enable": True,
        "power_plan": [],
        "power_plan_keep": False,
        "power_plan_continue": False,
        "use_fuel": False,
        "use_reserved_trailblaze_power": False,
        "prefer_fuel_tickets": False,
        "echo_of_war_enable": False,
        "build_target_enable": False,
        "break_down_level_four_relicset": False,
        "asset_manager_enable": False,
    },
    "ROUTINE": {
        "power_enable": False,
        "power_plan": [],
        "use_fuel": False,
        "use_reserved_trailblaze_power": False,
        "prefer_fuel_tickets": False,
        "echo_of_war_enable": False,
        "build_target_enable": False,
        "break_down_level_four_relicset": False,
        "currencywars_enable": False,
        "weekly_divergent_enable": False,
        "forgottenhall_enable": False,
        "purefiction_enable": False,
        "apocalyptic_enable": False,
        "asset_manager_enable": False,
    },
    "REDEEM": {},
    # 专项任务：不消耗开拓力/燃料，也没有可覆盖的安全项。
    "DREAMLAND": {},
}

TASK_IDLE = "idle"


class ServiceError(RuntimeError):
    def __init__(self, code: str, message: str, status: int = 400) -> None:
        super().__init__(f"{code}: {message}")
        self.code = code
        self.message = message
        self.status = int(status)


class LoginTimeout(ServiceError):
    def __init__(self, summary: dict[str, Any]) -> None:
        super().__init__("login_timeout", "等待用户登录超时（Python 未点击「开始游戏」）", 408)
        self.summary = summary


class NotLoggedIn(ServiceError):
    def __init__(self, summary: dict[str, Any]) -> None:
        super().__init__("login_required", "尚未登录云游戏，请先在页面中登录", 409)
        self.summary = summary


@dataclass
class ServiceOptions:
    host_url: str = DEFAULT_HOST_URL
    host_token: str | None = DEFAULT_HOST_TOKEN
    host_token_header: str = DEFAULT_HOST_TOKEN_HEADER
    data_dir: str | None = None
    control_port: int = DEFAULT_CONTROL_PORT
    control_token: str | None = None
    poll_interval: float = 1.2
    login_poll_interval: float = 1.0
    echo: bool = False
    preload_ocr: bool = True
    language: str = bootstrap.DEFAULT_LANGUAGE
    frames_dir: str | None = None
    host: str = "127.0.0.1"


def normalize_task(task: Any) -> str | None:
    if not isinstance(task, str):
        return None
    raw = task.strip()
    if not raw:
        return None
    if raw in TASK_ALIASES:
        return TASK_ALIASES[raw]
    upper = raw.upper().replace("-", "_").replace(" ", "_")
    if upper in TASK_ALIASES:
        return TASK_ALIASES[upper]
    # Unknown but non-empty: return the normalized id so the caller can report
    # "unsupported_task" with the list of supported ids (instead of "missing_task").
    return upper


def classify_result(result: Any, handoffs: dict[str, str] | None = None) -> dict[str, Any]:
    """Map android_task.run() string results to UI-facing task states.

    ``handoffs`` is upstream's ``WEBCLOUD_HANDOFFS`` (reason -> guidance text).
    Those results mean "stopped where only the user can continue", so they get
    their own state instead of being reported as a failure.
    """
    text = "" if result is None else str(result)
    mapping = {
        "success": ("succeeded", None),
        "task_failed": ("failed", "task_failed"),
        "stopped": ("stopped", "stopped"),
        "unsupported_task": ("failed", "unsupported_task"),
        "webview_not_logged_in": ("login_required", "webview_not_logged_in"),
        "manual_action_required": ("login_required", "manual_action_required"),
    }
    if text in mapping:
        state, message = mapping[text]
        return {"state": state, "message": message or text, "result": text}
    if handoffs and text in handoffs:
        return {"state": "handoff", "message": str(handoffs[text]), "result": text}
    return {"state": "failed", "message": text or "runtime_error", "result": text or "runtime_error"}


class CloudService:
    """Owns the shared core, the host adapter, the login gate and the task runner."""

    def __init__(self, options: ServiceOptions | None = None, *, state: ControlState | None = None,
                 client: HostClient | None = None, echo: Callable[[str], None] | None = None,
                 runner: Callable[[dict[str, Any]], Any] | None = None) -> None:
        self.options = options or ServiceOptions()
        self.state = state or ControlState(echo=echo)
        self.client = client or HostClient(
            self.options.host_url,
            self.options.host_token,
            self.options.host_token_header,
        )
        self.web_host = HttpWebHost(self.client)
        self.core: bootstrap.Core | None = None
        self.paths: bootstrap.RuntimePaths | None = None
        self.bridge: TaskBridge | None = None
        self.control_server: ControlServer | None = None
        self._runner = runner
        self._lock = threading.RLock()
        self._active = False
        self._pending: dict[str, Any] | None = None
        self._shutdown = threading.Event()
        self._wake = threading.Event()
        self._last_summary: dict[str, Any] | None = None
        self._not_ready_since: float | None = None
        self._last_page_attempt: float = 0.0
        self._run_seq = 0
        self._startup_error: str | None = None
        self._last_login_signature: tuple[Any, ...] | None = None
        self.state.update(
            host={"base_url": self.client.base_url, "reachable": False, "login_state": "host_unreachable"},
            supported_tasks=list(DEFAULT_SUPPORTED_TASKS),
            safe_presets={k: sorted(v) for k, v in SAFE_PRESETS.items()},
            control={"pause_state": "running", "paused": False, "pause_reason": None},
        )
        self.state.patch("task")

    # ============================================================ startup
    def startup(self, *, raise_on_error: bool = True) -> bool:
        if self.core is not None:
            return True
        self.state.update(state="starting", error=None)
        try:
            paths = bootstrap.prepare_runtime(self.options.data_dir)
            self.paths = paths
            core = bootstrap.load_core(paths)
            self.core = core
            effective = core.apply_cloud_defaults()
            self._sync_progress_from_cfg()
            self.state.update(
                sandbox=paths.as_dict(),
                supported_tasks=sorted(core.entry.WEBCLOUD_TASKS),
                safe_presets={k: sorted(v) for k, v in SAFE_PRESETS.items()},
                cloud_settings={k: effective.get(k) for k in sorted(core.entry.WEBCLOUD_FIXED_SETTINGS)},
            )
            self.state.add_log(
                "INFO",
                "SERVICE",
                f"共享核心已加载：repo={paths.repo}，沙箱数据目录={paths.state_dir}，宿主={self.client.base_url}",
            )
            self.state.add_log(
                "INFO", "SERVICE",
                "云游戏固定配置：" + ", ".join(f"{k}={v}" for k, v in sorted(core.entry.WEBCLOUD_FIXED_SETTINGS.items())),
            )
            if self.options.preload_ocr:
                try:
                    info = core.preload_ocr()
                    self.state.add_log(
                        "INFO", "SERVICE",
                        f"OCR 已预热（{info.get('mode')}，{info.get('elapsed_s')} 秒）；本次运行不使用 ncnn",
                    )
                except Exception as exc:  # noqa: BLE001 - OCR init failure is reported but service stays up
                    self.state.add_log("ERROR", "SERVICE", f"OCR 预热失败：{exc}")
            return True
        except Exception as exc:  # noqa: BLE001
            text = f"{type(exc).__name__}: {exc}"
            self._startup_error = text
            self.state.update(state="error", error=text)
            self.state.add_log("ERROR", "SERVICE", "共享核心启动失败：" + text)
            for line in traceback.format_exc().splitlines()[-8:]:
                self.state.add_log("DEBUG", "SERVICE", line)
            if raise_on_error:
                raise
            return False

    def start_control_server(self, *, port: int | None = None, host: str | None = None,
                             token: str | None = None) -> ControlServer:
        if self.control_server is not None:
            return self.control_server
        server = ControlServer(
            self,
            host=host or self.options.host,
            port=self.options.control_port if port is None else int(port),
            token=token if token is not None else self.options.control_token,
        )
        server.start()
        self.control_server = server
        self.state.update(control_url=server.base_url, control_port=server.actual_port)
        self.state.add_log("INFO", "SERVICE", f"控制服务已监听 {server.base_url}（token={bool(server.token)}）")
        return server

    # ============================================================ host/login
    def refresh_host(self) -> dict[str, Any]:
        status = self.client.status(timeout=5.0)
        raw_probe = None
        probe_error = None
        if not (status.get("ok") is not True and status.get("code") == "host_unreachable"):
            raw_probe, probe_error = self.client.raw_probe(2500)
        summary = summarize_host(status, probe_error, raw_probe)
        host = {
            "base_url": self.client.base_url,
            "reachable": bool(summary.get("reachable")),
            "status_ok": bool(summary.get("status_ok")),
            "probe_ok": bool(summary.get("probe_ok")),
            "login_state": summary.get("login_state"),
            "ready": bool(summary.get("ready")),
            "logged_in": summary.get("logged_in"),
            "entry_state": summary.get("entry_state"),
            "bridge_ready": summary.get("bridge_ready"),
            "bridge_version": summary.get("bridge_version"),
            "render_alive": summary.get("render_alive"),
            "page_url": summary.get("page_url"),
            "viewport_mode": summary.get("viewport_mode"),
            "network_type": summary.get("network_type"),
            "host_version": summary.get("host_version"),
            "paused": summary.get("host_paused"),
            "wallet": summary.get("wallet"),
            "player": summary.get("player"),
            "dialogs": summary.get("dialogs"),
            "queue": summary.get("queue"),
            "error": summary.get("error"),
            "error_code": summary.get("error_code"),
            "http_status": summary.get("http_status"),
            "updated_at": time.time(),
        }
        login = {
            "logged_in": summary.get("logged_in"),
            "entry_state": summary.get("entry_state"),
            "ready": bool(summary.get("ready")),
            "login_state": summary.get("login_state"),
            "bridge_ready": summary.get("bridge_ready"),
            "page_url": summary.get("page_url"),
            "host_reachable": bool(summary.get("reachable")),
            "host_ready": bool(summary.get("status_ok") and summary.get("bridge_ready") is not False),
        }
        self.state.update(host=host, login=login)
        self._last_summary = summary
        return summary

    def _maybe_recover_page(self, summary: dict[str, Any]) -> None:
        """Load the official page when the host has no usable bridge (never enters the game)."""
        if not summary.get("status_ok"):
            self._not_ready_since = None
            return
        url = str(summary.get("page_url") or "")
        page_ok = bool(url.startswith("https://sr.mihoyo.com/") and summary.get("bridge_ready") is True
                       and summary.get("probe_ok") is True)
        if page_ok:
            self._not_ready_since = None
            return
        if summary.get("render_alive") is False and summary.get("bridge_ready") is True:
            self.state.add_log("WARNING", "HOST", "宿主 WebView 渲染进程不可用（renderAlive=false）")
            return
        now = time.monotonic()
        if self._not_ready_since is None:
            self._not_ready_since = now
            return
        if now - self._not_ready_since < 2.5 or now - self._last_page_attempt < 10.0:
            return
        self._last_page_attempt = now
        if summary.get("render_alive") is False:
            result = self.client.reload(timeout=8.0)
        else:
            result = self.client.navigate(GAME_URL, timeout=8.0)
        if result.get("ok") is True:
            self.state.add_log("INFO", "HOST", "官方云游戏页面/bridge 未就绪，已请求宿主加载页面（不会点击「开始游戏」）")
        else:
            self.state.add_log(
                "WARNING", "HOST",
                "请求宿主加载官方页面失败：" + str(result.get("message") or result.get("error") or result.get("code")),
            )

    def _update_idle_state(self, summary: dict[str, Any], pending: dict[str, Any] | None) -> None:
        if self._active:
            return
        state_name = str(summary.get("login_state") or "")
        ready = bool(summary.get("ready"))
        if pending is not None:
            new_state = "waiting_host" if state_name == "host_unreachable" else "waiting_login"
        elif state_name == "host_unreachable":
            new_state = "waiting_host"
        elif ready:
            new_state = "idle"
        else:
            new_state = "waiting_login"
        self.state.update(state=new_state)
        signature = (
            summary.get("login_state"),
            summary.get("entry_state"),
            summary.get("logged_in"),
            summary.get("bridge_ready"),
            ready,
        )
        if signature != self._last_login_signature:
            self._last_login_signature = signature
            if ready:
                self.state.add_log(
                    "INFO", "LOGIN",
                    f"已登录（entryState={summary.get('entry_state')}，wallet={self._brief_wallet(summary)}）",
                )
            elif summary.get("login_state") == "host_unreachable":
                self.state.add_log("WARNING", "LOGIN", f"等待宿主服务 {self.client.base_url}（未连接，不会点击任何游戏按钮）")
            elif summary.get("login_state") in ("page_not_ready", "bridge_unavailable"):
                self.state.add_log(
                    "INFO", "LOGIN",
                    f"页面/bridge 尚未就绪（{summary.get('login_state')}），等待或加载官方页面",
                )
            else:
                self.state.add_log(
                    "INFO", "LOGIN",
                    f"等待用户登录（entryState={summary.get('entry_state')}，loggedIn={summary.get('logged_in')}）；"
                    "Python 不会输入账号或点击「开始游戏」",
                )

    @staticmethod
    def _brief_wallet(summary: dict[str, Any]) -> str:
        wallet = summary.get("wallet")
        if not isinstance(wallet, dict):
            return "unknown"
        return f"freeMin={wallet.get('freeMin')}, paidMin={wallet.get('paidMin')}, playCard={wallet.get('playCardActive')}"

    # ============================================================== wait/run
    def wait_for_login(self, *, timeout: float | None = None, poll_interval: float | None = None) -> dict[str, Any]:
        """Block until /probe reports a logged-in page; never sends input or clicks enter."""
        interval = self.options.login_poll_interval if poll_interval is None else float(poll_interval)
        deadline = (time.monotonic() + float(timeout)) if timeout is not None and timeout > 0 else None
        while True:
            summary = self.refresh_host()
            self._maybe_recover_page(summary)
            self._update_idle_state(summary, None)
            if summary.get("ready"):
                return summary
            if self._shutdown.is_set():
                raise ServiceError("shutdown", "服务正在关闭", 503)
            if deadline is not None and time.monotonic() >= deadline:
                raise LoginTimeout(summary)
            time.sleep(max(0.05, interval))

    def _prepare_request(self, task: Any, settings: Any, safe: Any) -> dict[str, Any]:
        if self.core is None:
            raise ServiceError("service_not_ready", "共享核心尚未加载完成", 503)
        task_id = normalize_task(task)
        if not task_id:
            raise ServiceError("missing_task", "start 需要 task，例如 DAILY / POWER / ROUTINE / REDEEM", 400)
        supported = set(self.core.entry.WEBCLOUD_TASKS)
        if task_id not in supported:
            raise ServiceError("unsupported_task", f"不支持的任务：{task!r}（支持：{', '.join(sorted(supported))}）", 400)
        if settings is not None and not isinstance(settings, dict):
            raise ServiceError("invalid_settings", "settings 必须是 JSON 对象", 400)
        overrides = dict(settings or {})
        known = set(self.core.entry.SETTING_KEYS)
        unknown = sorted(set(overrides) - known)
        if unknown:
            raise ServiceError("invalid_settings", f"未知设置项：{unknown}", 400)
        try:
            json.dumps(overrides, ensure_ascii=False)
        except (TypeError, ValueError) as exc:
            raise ServiceError("invalid_settings", f"settings 不能序列化为 JSON：{exc}", 400) from exc
        if safe is None:
            safe_flag = task_id in SAFE_DEFAULT_TASKS
        elif isinstance(safe, bool):
            safe_flag = safe
        else:
            raise ServiceError("invalid_settings", "safe 必须是布尔值", 400)
        preset = dict(SAFE_PRESETS.get(task_id, {})) if safe_flag else {}
        bad_preset = sorted(set(preset) - known)
        if bad_preset:  # programming error, surfaced clearly
            raise ServiceError("internal_error", f"safe 预设包含未知设置项：{bad_preset}", 500)
        merged = {**preset, **overrides}
        return {
            "task": task_id,
            "safe": safe_flag,
            "settings": overrides,
            "overrides": merged,
            "requested_at": time.time(),
        }

    def _next_run_seq(self) -> int:
        with self._lock:
            self._run_seq += 1
            return self._run_seq

    def _read_progress_from_cfg(self) -> dict[str, Any]:
        if self.core is None:
            return {}
        keys = getattr(self.core.entry, "WEBCLOUD_PROGRESS_KEYS", (
            "power_plan",
            "last_run_timestamp",
            "echo_of_war_timestamp",
            "already_used_codes",
        ))
        progress: dict[str, Any] = {}
        for key in keys:
            try:
                progress[key] = self.core.cfg.get_value(key)
            except Exception:  # noqa: BLE001
                continue
        return progress

    def _sync_progress_from_cfg(self) -> dict[str, Any]:
        progress = self._read_progress_from_cfg()
        if progress:
            self.state.set_progress(progress)
        return progress

    def _new_task_section(self, request: dict[str, Any], *, state_name: str = "queued") -> dict[str, Any]:
        return {
            "id": f"{request['task']}-{int(time.time())}-{self._next_run_seq()}",
            "task": request["task"],
            "state": state_name,
            "queued": state_name == "queued",
            "safe": bool(request.get("safe")),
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
            "game_ready_ms": None,
            "exit_confirmed": None,
            "run_seq": self._run_seq,
            "requested_at": request.get("requested_at"),
            "overridden_keys": sorted(request.get("overrides", {})),
            "settings_overrides": request.get("settings", {}),
        }

    # ------------------------------------------------------------- control API
    def status_payload(self) -> dict[str, Any]:
        snap = self.state.snapshot(log_tail=STATUS_LOG_TAIL)
        task = snap.get("task") or {}
        login = snap.get("login") or {}
        state_name = snap.get("state")
        task_state = task.get("state")
        busy = bool(self._active) or self._pending is not None or task_state in ("queued", "starting", "running", "stopping")
        host_ready = bool(login.get("ready"))
        snap["ready"] = bool(state_name == "idle" and host_ready and not busy)
        snap["can_start"] = bool(state_name in ("idle", "waiting_login", "waiting_host") and not busy)
        snap["logged_in"] = bool(login.get("logged_in"))
        snap["login_state"] = login.get("login_state")
        snap["host_ready"] = bool((snap.get("host") or {}).get("status_ok") and (snap.get("host") or {}).get("bridge_ready") is not False)
        snap["task_running"] = bool(task_state in ("starting", "running", "stopping"))
        snap["queued"] = self._pending is not None
        if self.core is not None and hasattr(self.core, "ocr_status"):
            snap["ocr"] = self.core.ocr_status()
        server = self.control_server
        if server is not None:
            ctrl = snap.get("control") or {}
            snap["control"] = {
                "url": server.base_url,
                "port": server.actual_port,
                "token_required": bool(server.token),
                "pause_state": ctrl.get("pause_state", "running"),
                "paused": ctrl.get("paused", False),
                "pause_reason": ctrl.get("pause_reason"),
            }
        return snap

    def config_payload(self) -> tuple[int, dict[str, Any]]:
        if self.core is None:
            return 503, {"ok": False, "code": "service_not_ready", "message": "共享核心尚未加载完成"}
        return 200, {
            "ok": True,
            "settings": self.core.current_payload(),
            "progress": self._read_progress_from_cfg(),
        }

    def update_config(self, settings: Any) -> tuple[int, dict[str, Any]]:
        if self.core is None:
            return 503, {"ok": False, "code": "service_not_ready", "message": "共享核心尚未加载完成"}
        if not isinstance(settings, dict):
            return 400, {"ok": False, "code": "invalid_settings", "message": "settings 必须是 JSON 对象"}
        known = set(self.core.entry.SETTING_KEYS)
        unknown = sorted(set(settings) - known)
        if unknown:
            return 400, {"ok": False, "code": "invalid_settings", "message": f"未知设置项：{unknown}"}
        with self._lock:
            if self._active:
                return 409, {"ok": False, "code": "busy", "message": "任务运行期间不能修改设置"}
            try:
                merged = dict(self.core.current_payload())
                merged.update(settings)
                effective = self.core.validate_payload(merged)
                self.core.cfg.set_values(effective)
                progress = self._sync_progress_from_cfg()
                current = self.core.current_payload()
            except Exception as exc:  # noqa: BLE001
                return 400, {"ok": False, "code": "invalid_settings", "message": f"保存设置失败：{exc}"}
        self.state.add_log("INFO", "CONFIG", f"已保存 {len(settings)} 项设置")
        return 200, {"ok": True, "settings": current, "progress": progress}

    def ocr_status_payload(self) -> tuple[int, dict[str, Any]]:
        if self.core is None:
            return 503, {"ok": False, "code": "service_not_ready", "message": "共享核心尚未加载完成"}
        return 200, {"ok": True, **self.core.ocr_status()}

    def set_ocr_engine(self, engine: Any) -> tuple[int, dict[str, Any]]:
        if self.core is None:
            return 503, {"ok": False, "code": "service_not_ready", "message": "共享核心尚未加载完成"}
        from .core_vision_ocr import parse_ocr_engine_mode

        target = parse_ocr_engine_mode(engine)
        if target is None:
            return 400, {
                "ok": False,
                "code": "invalid_ocr_engine",
                "message": f"不支持的 OCR 引擎：{engine!r}（可选 mslite_npu / core_vision / onnx_cpu）",
            }
        with self._lock:
            if self._active:
                return 409, {"ok": False, "code": "busy", "message": "任务运行期间不能切换 OCR 引擎"}
            try:
                info = self.core.switch_ocr_engine(target)
            except Exception as exc:  # noqa: BLE001
                return 500, {"ok": False, "code": "ocr_switch_failed", "message": f"切换 OCR 引擎失败：{exc}"}
        active_mode = info.get("active_mode")
        elapsed_s = info.get("elapsed_s")
        if target == "mslite_npu" and active_mode not in ("mslite_npu", "mslite_hybrid", "mslite_cpu"):
            self.state.add_log(
                "WARNING", "OCR",
                f"MindSpore Lite NPU OCR 不可用，已回退至 {active_mode}（耗时 {elapsed_s} 秒）",
            )
        elif target == "core_vision" and active_mode != "core_vision_kit":
            self.state.add_log(
                "WARNING", "OCR",
                f"Core Vision Kit 不可用，已回退至 {active_mode}（耗时 {elapsed_s} 秒）",
            )
        else:
            self.state.add_log("INFO", "OCR", f"已切换 OCR 引擎：{active_mode}（耗时 {elapsed_s} 秒）")
        return 200, {"ok": True, **info}

    def catalog_payload(self) -> tuple[int, dict[str, Any]]:
        if self.core is None or self.paths is None:
            return 503, {"ok": False, "code": "service_not_ready", "message": "共享核心尚未加载完成"}
        config_dir = self.paths.repo / "assets" / "config"
        instances: dict[str, list[dict[str, Any]]] = {}
        characters: list[dict[str, Any]] = []
        inst_path = config_dir / "instance_names.json"
        if inst_path.is_file():
            try:
                raw_inst = json.loads(inst_path.read_text(encoding="utf-8"))
                if isinstance(raw_inst, dict):
                    for type_name, mapping in raw_inst.items():
                        if not isinstance(mapping, dict):
                            continue
                        items: list[dict[str, Any]] = []
                        for inst_id, desc in mapping.items():
                            if not isinstance(inst_id, str) or inst_id == "无":
                                continue
                            items.append({
                                "id": inst_id,
                                "title": inst_id,
                                "detail": desc if isinstance(desc, str) else None,
                                "enabled": True,
                            })
                        instances[str(type_name)] = items
            except Exception as exc:  # noqa: BLE001
                self.state.add_log("WARNING", "SERVICE", f"读取 instance_names.json 失败：{exc}")
        char_path = config_dir / "character_names.json"
        if char_path.is_file():
            try:
                raw_chars = json.loads(char_path.read_text(encoding="utf-8"))
                if isinstance(raw_chars, dict):
                    for key, title in raw_chars.items():
                        if not isinstance(key, str) or not isinstance(title, str):
                            continue
                        characters.append({
                            "id": key,
                            "title": title,
                            "detail": None,
                            "enabled": True,
                        })
            except Exception as exc:  # noqa: BLE001
                self.state.add_log("WARNING", "SERVICE", f"读取 character_names.json 失败：{exc}")
        return 200, {"ok": True, "instances": instances, "characters": characters}

    def logs_payload(self, *, since: int = 0, tail: int = 200) -> dict[str, Any]:
        return self.state.logs(since=since, tail=tail)

    def probe_payload(self) -> dict[str, Any]:
        try:
            summary = self.refresh_host()
            return {"ok": True, "host": self.state.snapshot(log_tail=0).get("host"), "login": summary}
        except Exception as exc:  # noqa: BLE001
            return {"ok": False, "code": "probe_failed", "message": str(exc),
                    "host": self.state.snapshot(log_tail=0).get("host")}

    def start_task(self, task: Any = None, settings: Any = None, safe: Any = None) -> tuple[int, dict[str, Any]]:
        if self.core is None:
            return 503, {"ok": False, "code": "service_not_ready", "message": "共享核心尚未加载完成，请稍后重试"}
        try:
            request = self._prepare_request(task, settings, safe)
        except ServiceError as exc:
            return exc.status, {"ok": False, "code": exc.code, "message": exc.message}
        with self._lock:
            if self._active:
                return 409, {"ok": False, "code": "busy", "message": "已有任务在运行，请先 stop 或等待完成", "task": (self.state.snapshot(log_tail=0).get("task") or {}).get("task")}
            if self._pending is not None:
                return 409, {"ok": False, "code": "busy", "message": "已有任务在排队等待登录，请先 stop", "task": self._pending.get("task")}
            request["run_seq"] = self._next_run_seq()
            section = self._new_task_section(request)
            section["run_seq"] = request["run_seq"]
            self._pending = request
            self.state.replace_task(section)
        ready_now = bool(self._last_summary and self._last_summary.get("ready"))
        self.state.add_log(
            "INFO", "TASK",
            f"已接受任务 {request['task']}（safe={request['safe']}，覆盖设置 {sorted(request['settings'])}）"
            + ("，等待登录/页面就绪后开始" if not ready_now else "，即将开始"),
        )
        self._wake.set()
        return 200, {
            "ok": True,
            "accepted": True,
            "task": request["task"],
            "safe": request["safe"],
            "run_seq": request["run_seq"],
            "state": "queued",
            "queued": True,
            "waiting_for_login": not ready_now,
        }

    def stop_task(self) -> tuple[int, dict[str, Any]]:
        cancelled_pending = None
        with self._lock:
            pending, self._pending = self._pending, None
            active = self._active
            bridge = self.bridge
        if pending is not None:
            cancelled_pending = pending.get("task")
            self.state.add_log("INFO", "TASK", f"已取消排队中的任务 {cancelled_pending}")
            if not active:
                self.state.patch("task", state="cancelled", queued=False, message="cancelled", finished_at=time.time())
        if active and bridge is not None:
            self.state.update(state="stopping")
            self.state.patch("task", state="stopping", queued=False, message="stop_requested")
            self.state.add_log("INFO", "TASK", "收到停止请求，正在停止任务（不会立即中断网络请求，将在下一个卡点生效）")
            bridge.cancel()
        if not active and pending is None:
            return 200, {"ok": True, "stopping": False, "message": "当前没有运行中的任务"}
        self._wake.set()
        return 200, {
            "ok": True,
            "stopping": bool(active),
            "cancelled_pending": cancelled_pending,
            "message": "已请求停止" if active else "已取消排队任务",
        }

    def pause_task(self, reason: Any = None) -> tuple[int, dict[str, Any]]:
        bridge = self.bridge
        if not self._active or bridge is None:
            return 409, {"ok": False, "code": "not_running", "message": "当前没有运行中的任务"}
        ok = bridge.request_pause()
        if not ok:
            return 409, {"ok": False, "code": "pause_unavailable", "message": "任务尚未绑定控制器，稍后再试"}
        pause_reason = str(reason).strip() if isinstance(reason, str) and reason.strip() else "user"
        self.state.patch("control", pause_state="paused", paused=True, pause_reason=pause_reason)
        self.state.add_log("INFO", "TASK", f"收到暂停请求（reason={pause_reason}）")
        return 200, {"ok": True, "paused": True, "pause_reason": pause_reason}

    def resume_task(self) -> tuple[int, dict[str, Any]]:
        bridge = self.bridge
        if not self._active or bridge is None:
            return 409, {"ok": False, "code": "not_running", "message": "当前没有运行中的任务"}
        ok = bridge.request_resume()
        if not ok:
            return 409, {"ok": False, "code": "resume_unavailable", "message": "任务尚未绑定控制器，稍后再试"}
        self.state.patch("control", pause_state="running", paused=False, pause_reason=None)
        self.state.add_log("INFO", "TASK", "收到恢复请求")
        return 200, {"ok": True, "paused": False, "pause_reason": None}

    def shutdown_task(self) -> tuple[int, dict[str, Any]]:
        self._shutdown.set()
        self._wake.set()
        bridge = self.bridge
        if self._active and bridge is not None:
            bridge.cancel()
        with self._lock:
            self._pending = None
        self.state.add_log("INFO", "SERVICE", "收到关闭请求")
        return 200, {"ok": True, "shutdown": True}

    # ------------------------------------------------------------- task runner
    def _run_default(self, request: dict[str, Any], bridge: TaskBridge, payload: dict[str, Any]) -> str:
        if self.core is None or self.paths is None:
            raise ServiceError("service_not_ready", "共享核心尚未加载", 503)
        frames_dir = Path(self.options.frames_dir) if self.options.frames_dir else self.paths.state_dir / "frames"
        result = self.core.entry.run(
            workdir=str(self.paths.repo),
            token="",
            sdk=0,
            version="",
            model="",
            is_emulator=False,
            task=request["task"],
            settings=json.dumps(payload, ensure_ascii=False),
            panel_off=False,
            mute_game=False,
            language=self.options.language,
            bridge=bridge,
            frames_dir=str(frames_dir),
            run_mode=self.core.entry.RUN_MODE_WEBVIEW_CLOUD,
            web_host=self.web_host,
        )
        return "" if result is None else str(result)

    def _run_task(self, request: dict[str, Any]) -> dict[str, Any]:
        """Execute one accepted task synchronously in the worker thread."""
        bridge = TaskBridge(self.state)
        bridge.reset_for_run()
        self.bridge = bridge
        started = time.monotonic()
        with self._lock:
            self._active = True
        section = self._new_task_section(request, state_name="starting")
        section["started_at"] = started
        section["run_seq"] = request.get("run_seq")
        self.state.replace_task(section)
        self.state.update(state="running", error=None)
        self.state.patch("task", state="running")
        self.state.add_log(
            "INFO", "TASK",
            f"开始任务 {request['task']}（safe={request['safe']}，覆盖设置 {sorted(request.get('settings', {}))}）",
        )
        result: Any = "runtime_error"
        error_text: str | None = None
        restore: dict[str, Any] = {}
        try:
            if self.core is None:
                raise ServiceError("service_not_ready", "共享核心尚未加载", 503)
            payload = dict(self.core.current_payload())
            base = dict(payload)
            payload.update(request.get("overrides", {}))
            self.core.validate_payload(payload)  # repo-side key/shape validation (fixed values are merged later)
            # Overlays from the request/safe preset are for this run only when safe=True.
            progress_keys = set(getattr(self.core.entry, "WEBCLOUD_PROGRESS_KEYS", ()))
            if request.get("safe"):
                for key in request.get("overrides", {}):
                    if key in progress_keys:
                        continue
                    restore[key] = base.get(key)
            else:
                # Persist explicit user settings passed with safe=False.
                explicit = {k: v for k, v in request.get("settings", {}).items() if k not in progress_keys}
                if explicit:
                    self.core.cfg.set_values(explicit)
            if self._runner is not None:
                result = self._runner(request)
            else:
                # The shared core's "cloud" backend must resolve to the
                # AndroidWebCloudController bound to our HTTP host, never the
                # desktop Selenium controller. The factory creates one lazily.
                self.core.set_controller(None)
                # Pass only SETTING_KEYS: android_task.build_settings() rejects
                # the extra fixed keys it adds itself (e.g. cloud_game_login_timeout).
                result = self._run_default(request, bridge, payload)
        except ServiceError as exc:
            result = "runtime_error"
            error_text = f"{exc.code}: {exc.message}"
            self.state.add_log("ERROR", "TASK", "任务无法开始：" + error_text)
        except BaseException as exc:  # noqa: BLE001 - includes KeyboardInterrupt-like aborts
            result = "runtime_error"
            error_text = f"{type(exc).__name__}: {exc}"
            self.state.add_log("ERROR", "TASK", "任务异常结束：" + error_text)
            try:
                for line in traceback.format_exc().splitlines()[-10:]:
                    self.state.add_log("DEBUG", "TASK", line)
            except Exception:  # noqa: BLE001
                pass
        finally:
            if self.core is not None and restore:
                try:
                    for key, value in restore.items():
                        if self.core.cfg.get_value(key) != value:
                            self.core.cfg.set_value(key, value)
                except Exception as exc:  # noqa: BLE001
                    self.state.add_log("WARNING", "TASK", f"恢复本轮临时设置失败：{exc}")
            if self.core is not None:
                try:
                    self._sync_progress_from_cfg()
                except Exception:  # noqa: BLE001
                    pass
                try:
                    self.core.reset_controller()
                except Exception:  # noqa: BLE001
                    pass
            elapsed = time.monotonic() - started
            handoffs = getattr(self.core.entry, "WEBCLOUD_HANDOFFS", None) if self.core is not None else None
            outcome = classify_result(result, handoffs if isinstance(handoffs, dict) else None)
            error_code = None if outcome["state"] == "succeeded" else outcome["result"]
            final_steps = bridge.finalize_steps(outcome["state"], detail=error_text or outcome["message"])
            self.state.patch("control", pause_state="running", paused=False, pause_reason=None)
            self.state.replace_task({
                **section,
                "state": outcome["state"],
                "queued": False,
                "finished_at": time.time(),
                "elapsed_s": round(elapsed, 2),
                "result": outcome["result"],
                "error_code": error_code,
                "message": error_text or outcome["message"],
                "summary": bridge.summary,
                "steps": final_steps,
            })
            with self._lock:
                self._active = False
                self.bridge = None
            # Refresh before publishing the post-task state: the host's exit
            # flow resets its bridge/page, so the pre-task summary would briefly
            # report "idle" while the page is actually reloading.
            try:
                summary = self.refresh_host()
                self._maybe_recover_page(summary)
                self._update_idle_state(summary, None)
            except Exception:  # noqa: BLE001 - fall back to the last known host snapshot
                summary = self._last_summary or {}
                if summary.get("ready"):
                    self.state.update(state="idle")
                elif summary.get("login_state") == "host_unreachable":
                    self.state.update(state="waiting_host")
                else:
                    self.state.update(state="waiting_login")
            text = f"任务 {request['task']} 结束：{outcome['state']}（{outcome['result']}，耗时 {elapsed:.1f} 秒）"
            if outcome["state"] == "succeeded":
                self.state.add_log("INFO", "TASK", text)
            else:
                self.state.add_log("ERROR" if outcome["state"] == "failed" else "WARNING", "TASK", text)
            if outcome["state"] == "handoff":
                self.state.add_log("WARNING", "TASK", "需要你手动处理：" + outcome["message"])
        return self.state.snapshot(log_tail=0).get("task") or {}

    # -------------------------------------------------------------- worker loop
    def serve_forever(self, poll_interval: float | None = None) -> None:
        interval = float(self.options.poll_interval if poll_interval is None else poll_interval)
        while not self._shutdown.is_set():
            if self.core is None:
                try:
                    self.startup()
                except Exception:  # noqa: BLE001 - state already records the error; keep the control API alive
                    self._shutdown.wait(min(5.0, max(1.0, interval * 2)))
                    continue
            try:
                summary = self.refresh_host()
                self._maybe_recover_page(summary)
                with self._lock:
                    pending = self._pending
                if pending is not None and summary.get("ready"):
                    with self._lock:
                        if self._pending is pending:
                            self._pending = None
                    if not self._active:
                        self._run_task(pending)
                        continue
                self._update_idle_state(summary, pending)
            except Exception as exc:  # noqa: BLE001 - never kill the worker/control server
                self.state.add_log("ERROR", "SERVICE", f"服务循环异常：{type(exc).__name__}: {exc}")
            self._wake.wait(max(0.05, interval))
            self._wake.clear()

    # ------------------------------------------------------------- CLI helpers
    def run_once(self, task: Any, *, settings: Any = None, safe: Any = None, wait_login: bool = True,
                 login_timeout: float | None = None, poll_interval: float | None = None) -> dict[str, Any]:
        self.startup()
        if wait_login:
            self.wait_for_login(timeout=login_timeout, poll_interval=poll_interval)
        else:
            summary = self.refresh_host()
            self._maybe_recover_page(summary)
            if not summary.get("ready"):
                self._update_idle_state(summary, None)
                raise NotLoggedIn(summary)
            self._update_idle_state(summary, None)
        request = self._prepare_request(task, settings, safe)
        request["run_seq"] = self._next_run_seq()
        return self._run_task(request)


