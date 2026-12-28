"""Command line interface for run_cloud.py (host-side dev and embedded HAP use)."""
from __future__ import annotations

import argparse
import json
import os
import signal
import sys
import threading
import traceback
from pathlib import Path
from typing import Any

from . import __version__
from .host_http import (
    DEFAULT_HOST_TOKEN,
    DEFAULT_HOST_TOKEN_HEADER,
    DEFAULT_HOST_URL,
)
from .service import (
    DEFAULT_CONTROL_PORT,
    SAFE_PRESETS,
    CloudService,
    LoginTimeout,
    NotLoggedIn,
    ServiceError,
    ServiceOptions,
)

SUPPORTED_TASKS = ("ROUTINE", "DAILY", "POWER", "REDEEM", "MAIN", "CURRENCY_WARS", "CURRENCY_WARS_LOOP",
                   "DIVERGENT", "DIVERGENT_LOOP", "FORGOTTEN_HALL", "PURE_FICTION", "APOCALYPTIC", "UNKNOWABLE")


def _env_bool(name: str, default: bool) -> bool:
    raw = os.environ.get(name)
    if raw is None or raw == "":
        return default
    return raw.strip().lower() in ("1", "true", "yes", "on")


def _env_int(name: str, default: int) -> int:
    raw = os.environ.get(name)
    try:
        return int(raw) if raw not in (None, "") else default
    except ValueError:
        return default


def _default_host_url() -> str:
    if os.environ.get("M7A_HOST_URL"):
        return os.environ["M7A_HOST_URL"]
    if os.environ.get("M7A_HOST_PORT"):
        return f"http://127.0.0.1:{os.environ['M7A_HOST_PORT']}"
    return DEFAULT_HOST_URL


def _make_echo(log_file: str | None):
    lock = threading.Lock()
    path = Path(log_file).expanduser() if log_file else None
    if path is not None:
        try:
            path.parent.mkdir(parents=True, exist_ok=True)
        except OSError:
            path = None

    def echo(line: str) -> None:
        with lock:
            try:
                sys.stderr.write(line + "\n")
                sys.stderr.flush()
            except Exception:  # noqa: BLE001
                pass
            if path is not None:
                try:
                    with path.open("a", encoding="utf-8") as handle:
                        handle.write(line + "\n")
                except OSError:
                    pass

    return echo


def _common_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--host-url", default=_default_host_url(),
                        help="ArkWeb host base URL (env M7A_HOST_URL, default %(default)s)")
    parser.add_argument("--host-token", default=os.environ.get("M7A_HOST_TOKEN", DEFAULT_HOST_TOKEN),
                        help="host token (env M7A_HOST_TOKEN)")
    parser.add_argument("--host-token-header", default=os.environ.get("M7A_HOST_TOKEN_HEADER", DEFAULT_HOST_TOKEN_HEADER))
    parser.add_argument("--data-dir", default=os.environ.get("M7A_DATA_DIR"),
                        help="sandbox data dir for config.yaml/logs/frames (env M7A_DATA_DIR)")
    parser.add_argument("--control-port", type=int, default=_env_int("M7A_CONTROL_PORT", DEFAULT_CONTROL_PORT),
                        help="control HTTP port for `serve` (env M7A_CONTROL_PORT, default %(default)s)")
    parser.add_argument("--control-token", default=os.environ.get("M7A_CONTROL_TOKEN") or None,
                        help="optional control token; tokenless on loopback when unset (env M7A_CONTROL_TOKEN)")
    parser.add_argument("--poll-interval", type=float, default=1.2, help="host/login poll interval in seconds")
    parser.add_argument("--login-poll-interval", type=float, default=1.0, help="login wait poll interval in seconds")
    parser.add_argument("--no-preload-ocr", action="store_true",
                        default=not _env_bool("M7A_PRELOAD_OCR", True),
                        help="do not warm up RapidOCR while waiting for login")
    parser.add_argument("--echo/--no-echo", dest="echo", action=argparse.BooleanOptionalAction,
                        default=_env_bool("M7A_ECHO_LOG", True))
    parser.add_argument("--log-file", default=os.environ.get("M7A_LOG_FILE") or None)
    parser.add_argument("--language", default=os.environ.get("M7A_LANGUAGE", "zh_CN"))
    parser.add_argument("--frames-dir", default=os.environ.get("M7A_FRAMES_DIR") or None)
    return parser


def _options(args: argparse.Namespace) -> ServiceOptions:
    return ServiceOptions(
        host_url=args.host_url,
        host_token=args.host_token,
        host_token_header=args.host_token_header,
        data_dir=args.data_dir,
        control_port=int(args.control_port),
        control_token=args.control_token,
        poll_interval=float(args.poll_interval),
        login_poll_interval=float(args.login_poll_interval),
        echo=bool(args.echo),
        preload_ocr=not bool(args.no_preload_ocr),
        language=args.language,
        frames_dir=args.frames_dir,
    )


def _service(args: argparse.Namespace) -> CloudService:
    options = _options(args)
    echo = _make_echo(args.log_file) if options.echo else None
    return CloudService(options, echo=echo)


def _emit(line: str) -> None:
    """Write a handshake line to stdout; embedded interpreters may not have one."""
    try:
        print(line, flush=True)
    except Exception:  # noqa: BLE001 - no stdout in some embedding configurations
        pass


def _print_json(payload: Any) -> None:
    text = json.dumps(payload, ensure_ascii=False, indent=2) + "\n"
    try:
        sys.stdout.write(text)
        sys.stdout.flush()
    except Exception:  # noqa: BLE001
        pass


def _exit_code_for_task(task: dict[str, Any]) -> int:
    state = str(task.get("state") or "")
    result = str(task.get("result") or "")
    if state == "succeeded":
        return 0
    if state == "stopped":
        return 3
    if state == "login_required" or result in ("webview_not_logged_in", "manual_action_required"):
        return 4
    if state == "handoff":
        return 5
    return 2


def _install_signal_handlers(service: CloudService) -> None:
    def handler(signum, _frame):
        try:
            service._shutdown.set()
            service._wake.set()
            bridge = service.bridge
            if service._active and bridge is not None:
                bridge.cancel()
        except Exception:  # noqa: BLE001
            pass

    for sig in (signal.SIGINT, signal.SIGTERM):
        try:
            signal.signal(sig, handler)
        except (ValueError, OSError):
            pass


# ================================================================== commands
def cmd_serve(args: argparse.Namespace) -> int:
    service = _service(args)
    _install_signal_handlers(service)
    try:
        server = service.start_control_server()
    except OSError as exc:
        _print_json({"ok": False, "code": "control_port_unavailable", "message": str(exc)})
        return 1
    # stdout is reserved for machine-readable handshake lines; logs go to stderr.
    # The control port is also known from M7A_CONTROL_PORT if stdout is unavailable.
    _emit(f"control_url: {server.base_url}")
    _emit(f"control_token_required: {str(bool(server.token)).lower()}")
    _emit(f"host_url: {service.client.base_url}")
    service.serve_forever()
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    args.no_preload_ocr = True  # one-shot status should be fast; OCR warms up when the service runs
    service = _service(args)
    try:
        service.startup()
    except Exception as exc:  # noqa: BLE001
        _print_json({"ok": False, "code": "startup_failed", "message": str(exc), "traceback": traceback.format_exc()})
        return 1
    summary = service.refresh_host()
    service._maybe_recover_page(summary)
    service._update_idle_state(summary, None)
    _print_json(service.status_payload())
    return 0


def cmd_probe(args: argparse.Namespace) -> int:
    service = _service(args)
    payload = service.probe_payload()
    _print_json(payload)
    return 0 if payload.get("ok") else 1


def cmd_wait_login(args: argparse.Namespace) -> int:
    service = _service(args)
    try:
        service.startup()
    except Exception as exc:  # noqa: BLE001
        _print_json({"ok": False, "code": "startup_failed", "message": str(exc)})
        return 1
    timeout = args.timeout if args.timeout and args.timeout > 0 else None
    try:
        summary = service.wait_for_login(timeout=timeout, poll_interval=args.login_poll_interval)
    except LoginTimeout as exc:
        _print_json({"ok": False, "code": "login_timeout", "message": exc.message, "summary": exc.summary,
                     "status": service.status_payload()})
        return 4
    except ServiceError as exc:
        _print_json({"ok": False, "code": exc.code, "message": exc.message})
        return 1
    _print_json({"ok": True, "ready": True, "summary": summary, "status": service.status_payload()})
    return 0


def _load_settings_argument(raw: str | None) -> dict[str, Any] | None:
    if not raw:
        return None
    if raw.lstrip().startswith("{"):
        text = raw
    elif raw.startswith("@"):
        text = Path(raw[1:]).read_text(encoding="utf-8")
    elif Path(raw).is_file():
        text = Path(raw).read_text(encoding="utf-8")
    else:
        raise ValueError("--settings 需要 JSON 对象、@文件 或 JSON 文件路径")
    data = json.loads(text)
    if not isinstance(data, dict):
        raise ValueError("--settings 必须是 JSON 对象")
    return data


def cmd_run(args: argparse.Namespace) -> int:
    service = _service(args)
    try:
        settings = _load_settings_argument(args.settings)
    except Exception as exc:  # noqa: BLE001
        _print_json({"ok": False, "code": "invalid_settings", "message": str(exc)})
        return 1
    try:
        task = service.run_once(
            args.task,
            settings=settings,
            safe=args.safe,
            wait_login=not args.no_wait_login,
            login_timeout=args.login_timeout if args.login_timeout and args.login_timeout > 0 else None,
            poll_interval=args.login_poll_interval,
        )
    except NotLoggedIn as exc:
        _print_json({"ok": False, "code": "login_required", "message": exc.message, "summary": exc.summary})
        return 4
    except LoginTimeout as exc:
        _print_json({"ok": False, "code": "login_timeout", "message": exc.message, "summary": exc.summary})
        return 4
    except ServiceError as exc:
        _print_json({"ok": False, "code": exc.code, "message": exc.message})
        return 1
    except Exception as exc:  # noqa: BLE001
        _print_json({"ok": False, "code": "runtime_error", "message": f"{type(exc).__name__}: {exc}",
                     "traceback": traceback.format_exc()})
        return 1
    _print_json({"ok": task.get("state") == "succeeded", "task": task, "status": service.status_payload()})
    return _exit_code_for_task(task)


def cmd_tasks(args: argparse.Namespace) -> int:
    _print_json({
        "ok": True,
        "tasks": list(SUPPORTED_TASKS),
        "safe_default_tasks": ["DAILY", "POWER"],
        "safe_presets": SAFE_PRESETS,
        "login_wait": "run 命令在 /probe 报告 loggedIn=true 之前不会启动任务，也不会点击「开始游戏」",
    })
    return 0


def build_parser() -> argparse.ArgumentParser:
    common = _common_parser()
    parser = argparse.ArgumentParser(
        prog="run_cloud.py",
        description="March7thAssistant cloud-game Python controller for the HarmonyOS ArkWeb host",
    )
    parser.add_argument("--version", action="version", version=f"%(prog)s {__version__}")
    sub = parser.add_subparsers(dest="command", metavar="COMMAND")

    serve = sub.add_parser("serve", parents=[common], help="run the control HTTP server and login/task worker (default)")
    serve.set_defaults(func=cmd_serve)

    status = sub.add_parser("status", parents=[common], help="one-shot host/login/task status JSON")
    status.set_defaults(func=cmd_status)

    probe = sub.add_parser("probe", parents=[common], help="probe the host once")
    probe.set_defaults(func=cmd_probe)

    wait_login = sub.add_parser("wait-login", parents=[common], help="wait until the user is logged in (never clicks)")
    wait_login.add_argument("--timeout", type=float, default=0.0, help="0 = wait forever")
    wait_login.set_defaults(func=cmd_wait_login)

    run = sub.add_parser("run", parents=[common], help="wait for login then run one task")
    run.add_argument("task", help="DAILY / POWER / ROUTINE / REDEEM / MAIN / ...")
    run.add_argument("--safe", dest="safe", action=argparse.BooleanOptionalAction, default=None,
                     help="apply the per-run safe preset (default: true for DAILY/POWER)")
    run.add_argument("--settings", default=None, help="JSON object / @file / path with SETTING_KEYS overrides")
    run.add_argument("--no-wait-login", action="store_true", help="fail instead of waiting when not logged in")
    run.add_argument("--login-timeout", type=float, default=0.0, help="seconds to wait for login (0 = forever)")
    run.set_defaults(func=cmd_run)

    tasks = sub.add_parser("tasks", parents=[common], help="list supported tasks and safe presets")
    tasks.set_defaults(func=cmd_tasks)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    if not getattr(args, "command", None):
        # Embedded integration starts run_cloud.py without arguments and lets
        # M7A_CONTROL_PORT / M7A_HOST_URL / M7A_HOST_TOKEN configure everything.
        args = parser.parse_args(["serve", *(argv if argv is not None else sys.argv[1:])])
    try:
        return int(args.func(args))
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    raise SystemExit(main())
