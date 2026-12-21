"""Tiny loopback HTTP control server so the ArkTS shell (or curl) can drive Python.

Endpoints (tokenless on loopback unless M7A_CONTROL_TOKEN is set):

* ``GET  /status``  opaque JSON: state, ready, host/login/entry, task, progress, recent logs
* ``GET  /logs?since=<seq>&tail=<n>``
* ``GET  /probe``   last host state + probe summary
* ``GET  /config``  current persisted 108-key settings + progress timestamps
* ``POST /config``  ``{"settings": {...}}`` validate & persist settings to config.yaml
* ``GET  /catalog`` instances + characters catalog from repo assets/config
* ``GET  /ocr``     active OCR engine status
* ``POST /ocr/engine`` ``{"engine": "mslite_npu"|"core_vision"|"onnx_cpu"}`` switch OCR engine
* ``POST /start``   ``{"task": "DAILY", "safe": true, "settings": {...}}``
* ``POST /stop``    cancel a queued or running task
* ``POST /pause``   ``{"reason": "background"|"locked"|"user"}``
* ``POST /resume``
"""
from __future__ import annotations

import hmac
import json
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any
from urllib.parse import parse_qs, urlsplit

MAX_BODY_BYTES = 1024 * 1024


class ControlServer:
    def __init__(
        self,
        service: Any,
        host: str = "127.0.0.1",
        port: int = 17892,
        token: str | None = None,
        token_header: str = "X-M7A-Control-Token",
        *,
        quiet: bool = True,
    ) -> None:
        self.service = service
        self.host = host
        self.port = int(port)
        self.token = str(token) if token else None
        self.token_header = token_header or "X-M7A-Control-Token"
        self._quiet = quiet
        self._server: ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None

    # ------------------------------------------------------------------ start
    def start(self) -> int:
        if self._server is not None:
            return self.actual_port
        server_ref = self

        class Handler(_ControlHandler):
            server_impl = server_ref

        self._server = ThreadingHTTPServer((self.host, self.port), Handler)
        self._server.daemon_threads = True
        self._thread = threading.Thread(target=self._server.serve_forever, name="M7AControlServer", daemon=True)
        self._thread.start()
        return self.actual_port

    @property
    def actual_port(self) -> int:
        return int(self._server.server_address[1]) if self._server is not None else self.port

    @property
    def base_url(self) -> str:
        return f"http://{self.host}:{self.actual_port}"

    def stop(self) -> None:
        server, self._server = self._server, None
        if server is not None:
            try:
                server.shutdown()
            except Exception:  # noqa: BLE001
                pass
            try:
                server.server_close()
            except Exception:  # noqa: BLE001
                pass


class _ControlHandler(BaseHTTPRequestHandler):
    server_impl: ControlServer
    protocol_version = "HTTP/1.1"

    # ---------------------------------------------------------------- logging
    def log_message(self, fmt: str, *args: Any) -> None:  # noqa: A003 - BaseHTTPRequestHandler API
        if not self.server_impl._quiet:
            super().log_message(fmt, *args)

    def log_error(self, fmt: str, *args: Any) -> None:
        if not self.server_impl._quiet:
            super().log_error(fmt, *args)

    # ---------------------------------------------------------------- helpers
    def _send_json(self, status: int, payload: dict[str, Any]) -> None:
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        try:
            self.send_response(int(status))
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass
        self.close_connection = True

    def _authorized(self) -> bool:
        token = self.server_impl.token
        if not token:
            return True
        supplied = self.headers.get(self.server_impl.token_header)
        if supplied and hmac.compare_digest(supplied, token):
            return True
        auth = self.headers.get("Authorization") or ""
        return hmac.compare_digest(auth, f"Bearer {token}")

    def _read_json(self) -> tuple[dict[str, Any] | None, str | None]:
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            return None, "invalid Content-Length"
        if length > MAX_BODY_BYTES:
            return None, "request body too large"
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8") or "{}")
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            return None, f"invalid JSON body: {exc}"
        if not isinstance(data, dict):
            return None, "JSON body must be an object"
        return data, None

    # ------------------------------------------------------------------- GET
    def do_GET(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler API
        if not self._authorized():
            self._send_json(403, {"ok": False, "code": "unauthorized", "message": "missing or wrong control token"})
            return
        parts = urlsplit(self.path)
        path = parts.path.rstrip("/") or "/"
        query = parse_qs(parts.query)
        service = self.server_impl.service
        try:
            if path in ("/", "/status", "/health"):
                self._send_json(200, service.status_payload())
            elif path == "/logs":
                since = _int_arg(query, "since", 0)
                tail = _int_arg(query, "tail", 200)
                self._send_json(200, service.logs_payload(since=since, tail=tail))
            elif path == "/probe":
                self._send_json(200, service.probe_payload())
            elif path == "/config":
                status, payload = service.config_payload()
                self._send_json(status, payload)
            elif path == "/catalog":
                status, payload = service.catalog_payload()
                self._send_json(status, payload)
            elif path == "/ocr":
                status, payload = service.ocr_status_payload()
                self._send_json(status, payload)
            else:
                self._send_json(404, {"ok": False, "code": "not_found", "message": f"unknown path: {path}"})
        except Exception as exc:  # noqa: BLE001 - never let a handler crash the server
            self._send_json(500, {"ok": False, "code": "internal_error", "message": str(exc)})

    # ------------------------------------------------------------------ POST
    def do_POST(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler API
        if not self._authorized():
            self._send_json(403, {"ok": False, "code": "unauthorized", "message": "missing or wrong control token"})
            return
        parts = urlsplit(self.path)
        path = parts.path.rstrip("/") or "/"
        service = self.server_impl.service
        body, error = self._read_json()
        if error is not None:
            self._send_json(400, {"ok": False, "code": "bad_request", "message": error})
            return
        try:
            if path == "/start":
                status, payload = service.start_task(
                    body.get("task"), body.get("settings"), body.get("safe")
                )
            elif path == "/stop":
                status, payload = service.stop_task()
            elif path == "/config":
                status, payload = service.update_config(body.get("settings"))
            elif path == "/ocr/engine":
                status, payload = service.set_ocr_engine(body.get("engine"))
            elif path == "/pause":
                status, payload = service.pause_task(body.get("reason"))
            elif path == "/resume":
                status, payload = service.resume_task()
            elif path == "/shutdown":
                status, payload = service.shutdown_task() if hasattr(service, "shutdown_task") else (
                    404, {"ok": False, "code": "not_found", "message": "shutdown not supported"})
            else:
                status, payload = 404, {"ok": False, "code": "not_found", "message": f"unknown path: {path}"}
            self._send_json(status, payload)
        except Exception as exc:  # noqa: BLE001
            self._send_json(500, {"ok": False, "code": "internal_error", "message": str(exc)})


def _int_arg(query: dict[str, list[str]], name: str, default: int) -> int:
    try:
        values = query.get(name)
        return int(values[0]) if values else default
    except (TypeError, ValueError, IndexError):
        return default
