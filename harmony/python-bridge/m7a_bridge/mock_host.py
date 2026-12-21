"""Mock ArkWeb host-lab server for offline tests and host-side development.

It implements the same loopback contract as harmony/HOST-PROTOCOL.md (the
draft from arkweb-host): token auth, /ping /status /probe /eval /capture
/navigate /reload /bridge /clipboard /exit /reset. Internally it simulates the
official cloud page state machine so the real shared controller can be driven
without any account, cloud-game time, or real host HAP:

    login -> (user logs in) -> lobby --clickEnter--> queue --> game_loading --> game_running
                                                  ^ leaveQueue / stopGame go back to lobby

``/_mock/*`` endpoints exist only in this mock for tests/development and are not
part of the real protocol.
"""
from __future__ import annotations

import argparse
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

from PIL import Image

DEFAULT_TOKEN = "m7a-hostlab-dev-token-20261220"
TOKEN_HEADER = "X-M7A-Token"
BRIDGE_VERSION = "2026.12.1"
OFFICIAL_PREFIX = "https://sr.mihoyo.com/"
OFFICIAL_URL = "https://sr.mihoyo.com/cloud/"
PHASES = ("login", "lobby", "queue", "game_loading", "game_running", "disconnected")


class MockHost:
    """State machine + request recorder; the HTTP handler delegates here."""

    def __init__(
        self,
        *,
        token: str = DEFAULT_TOKEN,
        phase: str = "login",
        fixture: str | None = None,
        auto_start: bool = True,
        queue_probes: int = 3,
        loading_probes: int = 2,
        bridge_ready: bool = True,
        workspace: Path | None = None,
    ) -> None:
        self.token = token
        self.lock = threading.RLock()
        self.phase = phase
        self.auto_start = bool(auto_start)
        self.queue_probes = max(1, int(queue_probes))
        self.loading_probes = max(1, int(loading_probes))
        self.bridge_ready = bool(bridge_ready)
        self.page_url = OFFICIAL_URL
        self.page_loads = 0
        self.logged_in = phase not in ("login",)
        self.requests: list[dict[str, Any]] = []
        self.evals: list[str] = []
        self.click_enter_calls = 0
        self.select_queue_calls = 0
        self.bridge_calls: list[dict[str, Any]] = []
        self.capture_calls = 0
        self.probe_calls = 0
        self.key_events: list[list[Any]] = []
        self.mouse_events: list[list[Any]] = []
        self.relative_events: list[list[Any]] = []
        self.stop_game_calls = 0
        self.leave_queue_calls = 0
        self._queue_seen = 0
        self._loading_seen = 0
        self._frame_seq = 0
        self._started_at = time.time()
        if fixture is None and workspace is not None:
            candidate = Path(workspace) / "poc" / "login-session" / "game-real-frame.jpg"
            fixture = str(candidate) if candidate.is_file() else None
        self.fixture = str(fixture) if fixture else None

    # --------------------------------------------------------------- helpers
    def set_phase(self, phase: str, *, logged_in: bool | None = None, bridge_ready: bool | None = None) -> None:
        with self.lock:
            self.phase = phase
            if logged_in is not None:
                self.logged_in = bool(logged_in)
            else:
                self.logged_in = phase != "login"
            if bridge_ready is not None:
                self.bridge_ready = bool(bridge_ready)
            if phase != "queue":
                self._queue_seen = 0
            if phase != "game_loading":
                self._loading_seen = 0

    def record(self, method: str, path: str, body: Any = None) -> None:
        with self.lock:
            self.requests.append({"method": method, "path": path, "body": body, "time": time.time()})

    def requests_since(self, start_index: int) -> list[dict[str, Any]]:
        with self.lock:
            return list(self.requests[start_index:])

    def bridge_methods(self) -> list[str]:
        with self.lock:
            return [str(item.get("method")) for item in self.bridge_calls]

    def _probe_payload(self) -> dict[str, Any]:
        base: dict[str, Any] = {
            "ok": True,
            "bridgeVersion": BRIDGE_VERSION,
            "loggedIn": bool(self.logged_in),
            "wallet": {"freeMin": 600, "paidMin": 0, "playCardActive": False, "source": "pinia"},
            "queue": {"queuing": False, "waitText": None},
            "dialogs": {
                "insufficientTime": False,
                "paidTimeConfirm": False,
                "compatibleModePrompt": False,
                "disconnected": None,
                "browserUnsupported": False,
                "hasGuideClose": False,
            },
            "player": {"connected": False, "frameReady": False},
            "passportRect": None,
            "viewport": {"width": 1419, "height": 859, "dpr": 2.2},
            "desktopUa": True,
            "relativeStats": {"dom": 0, "sdkFallback": 0},
            "frameSeq": self._frame_seq,
        }
        phase = self.phase
        if phase == "login":
            base.update({"entryState": "login", "loggedIn": False,
                         "wallet": {"freeMin": None, "paidMin": None, "playCardActive": False, "source": "none"}})
        elif phase == "lobby":
            # The official page shows the lobby after login; signed-in lobby has the start button.
            base.update({"entryState": "signed_in_lobby", "passportRect": {"x": 100, "y": 200, "width": 300, "height": 40}})
        elif phase == "queue":
            base.update({"entryState": "in_queue", "queue": {"queuing": True, "waitText": "预计等待时间: 1 分钟"}})
        elif phase == "game_loading":
            base.update({"entryState": "game_loading",
                         "player": {"connected": True, "frameReady": False, "sourceTag": "VIDEO",
                                    "width": 1920, "height": 1080, "readyState": 2}})
        elif phase == "game_running":
            base.update({"entryState": "game_running",
                         "player": {"sourceTag": "VIDEO", "width": 1920, "height": 1080, "readyState": 4,
                                    "frameReady": True, "pcEventLayer": True, "connected": True,
                                    "started": True, "ready": True, "gameMenu": False}})
        elif phase == "disconnected":
            base.update({"entryState": "lobby", "dialogs": {**base["dialogs"], "disconnected": "session_ended"}})
        else:
            base["entryState"] = None
        return base

    def probe(self) -> dict[str, Any]:
        with self.lock:
            self.probe_calls += 1
            if not self.bridge_ready:
                return {"ok": False, "code": "bridge_unavailable", "error": "bridge not injected",
                        "message": "bridge not injected"}
            if self.auto_start:
                if self.phase == "queue":
                    self._queue_seen += 1
                    if self._queue_seen >= self.queue_probes:
                        self.phase = "game_loading"
                        self._queue_seen = 0
                        self._loading_seen = 0
                if self.phase == "game_loading":
                    self._loading_seen += 1
                    if self._loading_seen >= self.loading_probes:
                        self.phase = "game_running"
                        self._loading_seen = 0
            payload = self._probe_payload()
            return {"ok": True, "probe": payload, "entryState": payload.get("entryState"),
                    "bridgeVersion": BRIDGE_VERSION}

    def _enter_queue(self) -> None:
        if self.phase == "login" or not self.logged_in:
            return
        if self.phase in ("lobby", "disconnected"):
            self.phase = "queue"
            self._queue_seen = 0
            self.click_enter_calls += 1

    def _stop_game(self) -> None:
        self.stop_game_calls += 1
        if self.phase in ("game_running", "game_loading", "queue"):
            self.phase = "lobby"
        self._queue_seen = 0
        self._loading_seen = 0

    def _leave_queue(self) -> None:
        self.leave_queue_calls += 1
        if self.phase in ("queue", "game_loading", "game_running"):
            self.phase = "lobby"
        self._queue_seen = 0

    def eval_script(self, script: str) -> dict[str, Any]:
        text = str(script)
        with self.lock:
            self.evals.append(text)
            if "clickEnter" in text:
                self._enter_queue()
                if self.phase == "queue":
                    return {"ok": True, "value": {"ok": True, "clicked": True, "entryState": "signed_in_lobby"}}
                return {"ok": True, "value": {"ok": False, "code": "webview_not_logged_in",
                                              "error": "Login iframe is visible"}}
            if "selectQueue" in text:
                self.select_queue_calls += 1
                return {"ok": True, "value": {"ok": True, "clicked": True}}
            if "dismissOverlays" in text:
                return {"ok": True, "value": {"ok": True, "dismissed": 0, "actions": []}}
            if "applyStreamSettings" in text:
                return {"ok": True, "value": {"ok": True, "storageChanged": False, "appliedViaStore": True,
                                              "compatibleMode": True, "gameLang": "zh-CN"}}
            if "localStorage" in text:
                return {"ok": True, "value": {"ok": True, "settingsChanged": False}}
            if "stopGame" in text:
                self._stop_game()
                return {"ok": True, "value": {"ok": True, "disconnected": True}}
            if "releaseAll" in text:
                return {"ok": True, "value": {"ok": True}}
            return {"ok": True, "value": None}

    def bridge(self, method: str, args: list[Any]) -> dict[str, Any]:
        with self.lock:
            self.bridge_calls.append({"method": method, "args": list(args), "time": time.time()})
            if method == "clickEnter":
                self._enter_queue()
                return {"ok": True, "value": {"ok": True, "clicked": True}}
            if method == "key":
                self.key_events.append(list(args))
                return {"ok": True, "value": {"ok": True, "dispatched": True, "source": "dom",
                                              "confirmation": "check_new_frame", "bridgeVersion": BRIDGE_VERSION}}
            if method == "mouse":
                self.mouse_events.append(list(args))
                action = str(args[0]) if args else ""
                if action not in ("click", "down", "up", "move", "drag", "wheel"):
                    return {"ok": True, "value": {"ok": False, "code": "invalid_argument",
                                                  "error": f"Unsupported mouse action: {action}"}}
                return {"ok": True, "value": {"ok": True, "dispatched": True, "action": action,
                                              "source": "dom", "bridgeVersion": BRIDGE_VERSION}}
            if method == "relative":
                self.relative_events.append(list(args))
                return {"ok": True, "value": {"ok": True, "path": "dom", "bridgeVersion": BRIDGE_VERSION}}
            if method == "releaseAll":
                return {"ok": True, "value": {"ok": True, "released": {"keys": 0, "mouse": True},
                                              "bridgeVersion": BRIDGE_VERSION}}
            if method == "stopGame":
                self._stop_game()
                return {"ok": True, "value": {"ok": True, "disconnected": True, "stopped": True}}
            if method == "leaveQueue":
                self._leave_queue()
                return {"ok": True, "value": {"ok": True, "action": "confirm_leave_queue"}}
            if method == "setClipboard":
                return {"ok": True, "value": {"ok": True, "copied": True}}
            if method == "selectQueue":
                self.select_queue_calls += 1
                return {"ok": True, "value": {"ok": True, "clicked": True}}
            if method == "dismissOverlays":
                return {"ok": True, "value": {"ok": True, "dismissed": 0, "actions": []}}
            return {"ok": False, "code": "invalid_argument", "error": f"unknown bridge method: {method}"}

    def capture(self, fmt: str, quality: float, crop: list[float]) -> tuple[int, dict[str, str], bytes]:
        with self.lock:
            self.capture_calls += 1
            if self.phase != "game_running" or not self.bridge_ready:
                body = json.dumps({"ok": False, "code": "webview_no_frame",
                                   "error": "Cloud-game video or canvas is not available"}).encode("utf-8")
                return 409, {"Content-Type": "application/json; charset=utf-8"}, body
            self._frame_seq += 1
            seq = self._frame_seq
        source = self._load_fixture()
        c0, c1, c2, c3 = [max(0.0, min(1.0, float(v))) for v in (list(crop) + [0, 0, 1, 1])[:4]]
        sw, sh = source.size
        left = min(sw - 1, max(0, int(sw * c0)))
        top = min(sh - 1, max(0, int(sh * c1)))
        width = min(sw - left, max(1, int(sw * c2)))
        height = min(sh - top, max(1, int(sh * c3)))
        image = source.crop((left, top, left + width, top + height))
        buffer = BytesIO()
        if fmt == "png":
            image.save(buffer, "PNG")
            content_type = "image/png"
            actual_format = "png"
        else:
            image.save(buffer, "JPEG", quality=max(1, min(100, int(round(quality * 100)))))
            content_type = "image/jpeg"
            actual_format = "jpeg"
        headers = {
            "Content-Type": content_type,
            "X-M7A-Capture-Ok": "1",
            "X-M7A-Format": actual_format,
            "X-M7A-Width": str(width),
            "X-M7A-Height": str(height),
            "X-M7A-Source-Width": str(sw),
            "X-M7A-Source-Height": str(sh),
            "X-M7A-Frame-Seq": str(seq),
            "X-M7A-Bridge-Version": BRIDGE_VERSION,
        }
        return 200, headers, buffer.getvalue()

    def _load_fixture(self) -> Image.Image:
        if self.fixture:
            try:
                with Image.open(self.fixture) as source:
                    return source.convert("RGB")
            except Exception:  # noqa: BLE001
                pass
        return Image.new("RGB", (1920, 1080), (36, 72, 108))

    def status(self) -> dict[str, Any]:
        with self.lock:
            return {
                "ok": True,
                "url": self.page_url,
                "title": "云·星穹铁道",
                "bridgeReady": self.bridge_ready,
                "bridgeVersion": BRIDGE_VERSION,
                "renderAlive": True,
                "attached": True,
                "visible": True,
                "networkType": "unknown",
                "viewportMode": "game_1080",
                "paused": False,
                "isLoading": False,
                "viewport": {"w": 1920, "h": 1080, "dpr": 1},
                "ua": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/144.0.0.0 Safari/537.36",
                "hostVersion": "mock-host-0.1",
                "port": getattr(self, "port", 0),
                "pageLoads": self.page_loads,
            }

    def navigate(self, url: str, *, reload_page: bool = False) -> dict[str, Any]:
        with self.lock:
            if not str(url).startswith(OFFICIAL_PREFIX):
                return {"ok": False, "code": "invalid_argument", "error": "URL is outside official allowlist"}
            self.page_url = str(url)
            self.page_loads += 1
            self.bridge_ready = True
            self.phase = "lobby" if self.logged_in else "login"
            self._queue_seen = 0
            self._loading_seen = 0
            return {"ok": True, "url": self.page_url, "reloaded": bool(reload_page)}

    def reset(self, *, reload_page: bool = False) -> dict[str, Any]:
        with self.lock:
            self.bridge_ready = False
            if reload_page:
                self.page_loads += 1
                self.page_url = OFFICIAL_URL
                self.bridge_ready = True
                self.phase = "lobby" if self.logged_in else "login"
                self._queue_seen = 0
                self._loading_seen = 0
            return {"ok": True, "reset": True, "reloaded": bool(reload_page)}


class MockHostServer:
    """Threaded HTTP server exposing :class:`MockHost`."""

    def __init__(self, host: MockHost | None = None, *, host_name: str = "127.0.0.1", port: int = 0,
                 token: str = DEFAULT_TOKEN, phase: str = "login", fixture: str | None = None,
                 auto_start: bool = True, queue_probes: int = 3, loading_probes: int = 2,
                 bridge_ready: bool = True, workspace: Path | None = None) -> None:
        self.host = host or MockHost(token=token, phase=phase, fixture=fixture, auto_start=auto_start,
                                     queue_probes=queue_probes, loading_probes=loading_probes,
                                     bridge_ready=bridge_ready, workspace=workspace)
        self.host_name = host_name
        self.requested_port = int(port)
        self._server: ThreadingHTTPServer | None = None
        self._thread: threading.Thread | None = None

    @property
    def mock(self) -> MockHost:
        return self.host

    @property
    def port(self) -> int:
        return int(self._server.server_address[1]) if self._server is not None else self.requested_port

    @property
    def base_url(self) -> str:
        return f"http://{self.host_name}:{self.port}"

    @property
    def token(self) -> str:
        return self.host.token

    def start(self) -> int:
        if self._server is not None:
            return self.port
        mock = self.host
        server_holder = self

        class Handler(_MockHandler):
            host_state = mock
            owner = server_holder

        self._server = ThreadingHTTPServer((self.host_name, self.requested_port), Handler)
        self._server.daemon_threads = True
        mock.port = self.port
        self._thread = threading.Thread(target=self._server.serve_forever, name="M7AMockHost", daemon=True)
        self._thread.start()
        return self.port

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

    def __enter__(self) -> "MockHostServer":
        self.start()
        return self

    def __exit__(self, *exc_info: Any) -> None:
        self.stop()


class _MockHandler(BaseHTTPRequestHandler):
    host_state: MockHost
    owner: MockHostServer
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt: str, *args: Any) -> None:  # noqa: A003
        return

    # ------------------------------------------------------------- utilities
    def _send(self, status: int, body: bytes, headers: dict[str, str] | None = None) -> None:
        try:
            self.send_response(int(status))
            for key, value in (headers or {}).items():
                self.send_header(key, value)
            if headers is None or not any(k.lower() == "content-type" for k in headers):
                self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Connection", "close")
            self.end_headers()
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass
        self.close_connection = True

    def _send_json(self, status: int, payload: dict[str, Any]) -> None:
        self._send(status, json.dumps(payload, ensure_ascii=False).encode("utf-8"))

    def _json_body(self) -> dict[str, Any]:
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8") or "{}")
        except Exception:  # noqa: BLE001
            return {}
        return data if isinstance(data, dict) else {}

    def _authorized(self, path: str) -> bool:
        if path.startswith("/_mock/"):
            return True  # mock-only admin endpoints (not part of the real host protocol)
        supplied = self.headers.get(TOKEN_HEADER)
        return bool(self.host_state.token) and supplied == self.host_state.token

    # ------------------------------------------------------------------- GET
    def do_GET(self) -> None:  # noqa: N802
        path = urlsplit(self.path).path.rstrip("/") or "/"
        self.host_state.record("GET", path, None)
        if not self._authorized(path):
            self._send_json(403, {"ok": False, "error": "unauthorized"})
            return
        if path == "/ping":
            self._send_json(200, {"ok": True, "pong": True, "ts": int(time.time() * 1000),
                                  "uptimeMs": int((time.time() - self.host_state._started_at) * 1000),
                                  "port": self.owner.port, "hostVersion": "mock-host-0.1"})
        elif path == "/status":
            status = self.host_state.status()
            status["port"] = self.owner.port
            self._send_json(200, status)
        elif path == "/logs":
            body = b"mock host log: no logs\n"
            self._send(200, body, {"Content-Type": "text/plain; charset=utf-8"})
        elif path == "/_mock/requests":
            with self.host_state.lock:
                payload = {"ok": True, "requests": list(self.host_state.requests)}
            self._send_json(200, payload)
        else:
            self._send_json(404, {"ok": False, "code": "not_found", "error": f"unknown path {path}"})

    # ------------------------------------------------------------------ POST
    def do_POST(self) -> None:  # noqa: N802
        path = urlsplit(self.path).path.rstrip("/") or "/"
        body = self._json_body()
        self.host_state.record("POST", path, body if path != "/eval" else {"script": body.get("script")})
        if not self._authorized(path):
            self._send_json(403, {"ok": False, "error": "unauthorized"})
            return
        mock = self.host_state
        if path == "/probe":
            self._send_json(200, mock.probe())
        elif path == "/eval":
            self._send_json(200, mock.eval_script(str(body.get("script") or "")))
        elif path == "/navigate":
            result = mock.navigate(str(body.get("url") or ""), reload_page=False)
            self._send_json(200 if result.get("ok") else 400, result)
        elif path == "/reload":
            result = mock.navigate(mock.page_url, reload_page=True)
            self._send_json(200 if result.get("ok") else 400, result)
        elif path == "/capture":
            fmt = str(body.get("format") or "jpeg").lower()
            if fmt == "jpg":
                fmt = "jpeg"
            if fmt not in ("jpeg", "png"):
                self._send_json(400, {"ok": False, "code": "invalid_argument", "error": "format must be jpeg or png"})
                return
            try:
                quality = float(body.get("quality", 0.92))
            except (TypeError, ValueError):
                quality = 0.92
            crop = body.get("crop") or [0, 0, 1, 1]
            if not isinstance(crop, (list, tuple)) or len(crop) != 4:
                self._send_json(400, {"ok": False, "code": "invalid_argument", "error": "crop must be [x,y,w,h]"})
                return
            status, headers, payload = mock.capture(fmt, quality, list(crop))
            if status == 200:
                self._send(status, payload, headers)
            else:
                self._send(status, payload, headers)
        elif path == "/bridge":
            method = str(body.get("method") or "")
            args = body.get("args")
            if not isinstance(args, list):
                args = []
            self._send_json(200, mock.bridge(method, args))
        elif path == "/clipboard":
            self._send_json(200, {"ok": True, "value": mock.bridge("setClipboard", [str(body.get("text") or "")])["value"]})
        elif path == "/exit":
            stop_game = bool(body.get("stopGame", False))
            value = None
            if stop_game:
                value = mock.bridge("stopGame", []).get("value")
            self._send_json(200, {"ok": True, "stopGame": value})
        elif path == "/reset":
            self._send_json(200, mock.reset(reload_page=bool(body.get("reload", False))))
        elif path == "/_mock/scenario":
            phase = body.get("phase")
            if phase not in PHASES:
                self._send_json(400, {"ok": False, "error": f"phase must be one of {PHASES}"})
                return
            mock.set_phase(phase, logged_in=body.get("logged_in"), bridge_ready=body.get("bridge_ready"))
            if "auto_start" in body:
                mock.auto_start = bool(body["auto_start"])
            self._send_json(200, {"ok": True, "phase": mock.phase, "loggedIn": mock.logged_in,
                                  "clickEnterCalls": mock.click_enter_calls})
        elif path == "/_mock/reset_stats":
            with mock.lock:
                mock.requests.clear()
                mock.evals.clear()
                mock.bridge_calls.clear()
                mock.key_events.clear()
                mock.mouse_events.clear()
                mock.relative_events.clear()
                mock.click_enter_calls = 0
                mock.select_queue_calls = 0
                mock.capture_calls = 0
                mock.probe_calls = 0
                mock.stop_game_calls = 0
                mock.leave_queue_calls = 0
            self._send_json(200, {"ok": True})
        else:
            self._send_json(404, {"ok": False, "code": "not_found", "error": f"unknown path {path}"})


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Mock ArkWeb host-lab HTTP server")
    parser.add_argument("--port", type=int, default=17891)
    parser.add_argument("--token", default=DEFAULT_TOKEN)
    parser.add_argument("--phase", choices=PHASES, default="login")
    parser.add_argument("--fixture", default=None)
    parser.add_argument("--no-auto-start", action="store_true")
    parser.add_argument("--workspace", default=None)
    args = parser.parse_args(argv)
    fixture = args.fixture
    if fixture is None and args.workspace:
        candidate = Path(args.workspace) / "poc" / "login-session" / "game-real-frame.jpg"
        if candidate.is_file():
            fixture = str(candidate)
    server = MockHostServer(host_name="127.0.0.1", port=args.port, token=args.token, phase=args.phase,
                            fixture=fixture, auto_start=not args.no_auto_start)
    server.start()
    print(f"mock host listening on {server.base_url} (token header {TOKEN_HEADER}; phase={server.mock.phase})", flush=True)
    print("POST /_mock/scenario {\"phase\":\"lobby\"} simulates the user finishing login; use /_mock/requests to inspect.", flush=True)
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        pass
    finally:
        server.stop()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
