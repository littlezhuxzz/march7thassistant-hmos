"""HTTP client for the ArkWeb host-lab protocol and the Kotlin-compatible host adapter.

The shared March7thAssistant cloud controller (``module/game/android_cloud.py``)
expects a Kotlin object with synchronous methods such as ``probePage()`` /
``captureFrame()`` / ``sendKey()``. :class:`HttpWebHost` implements exactly that
surface on top of arkweb-host's loopback HTTP API (see harmony/HOST-PROTOCOL.md
and the draft contract: port 17891, ``X-M7A-Token``, /status /probe /eval
/capture /bridge /exit /reset ...).

All methods return JSON text (or a :class:`FrameResult`) so the controller can be
reused unchanged. Transport problems are converted into host protocol errors
instead of raising, matching the "host returned an error object" behaviour the
controller already handles.
"""
from __future__ import annotations

import json
import time
from dataclasses import dataclass
from io import BytesIO
from typing import Any, Iterable
from urllib.parse import urlencode, urlsplit

import http.client

from PIL import Image

DEFAULT_HOST_URL = "http://127.0.0.1:17891"
DEFAULT_HOST_TOKEN = "m7a-hostlab-dev-token-20261220"
DEFAULT_HOST_TOKEN_HEADER = "X-M7A-Token"
OFFICIAL_PAGE_PREFIX = "https://sr.mihoyo.com/"
OFFICIAL_CLOUD_URL = "https://sr.mihoyo.com/cloud/"
VIEWPORT_GAME_1080 = "game_1080"

LOGIN_STATES = (
    "logged_in",
    "logged_out",
    "page_not_ready",
    "bridge_unavailable",
    "render_gone",
    "host_unreachable",
    "error",
)
QUEUE_STATES = frozenset(("in_queue", "select_queue"))
GAME_STATES = frozenset(("game_loading", "game_running"))
LOBBY_STATES = frozenset(("lobby", "signed_in_lobby"))


class HostTransportError(RuntimeError):
    """The loopback API could not be reached / answered with HTTP."""


@dataclass
class HostResponse:
    status: int
    headers: dict[str, str]
    body: bytes

    def json(self) -> Any:
        return json.loads(self.body.decode("utf-8"))

    @property
    def content_type(self) -> str:
        return self.headers.get("content-type", "")


@dataclass
class FrameResult:
    """Mirror of Kotlin ``WebFrameResult`` fields read by the controller."""

    ok: bool
    bytes: bytes | None
    format: str
    width: int
    height: int
    sourceWidth: int
    sourceHeight: int
    frameSeq: int
    elapsedMs: int
    errorCode: str | None
    errorMessage: str | None
    reqId: int = 0
    bridgeVersion: str | None = None

    @classmethod
    def error(cls, code: str, message: str | None = None, *, elapsed_ms: int = 0) -> "FrameResult":
        return cls(
            ok=False,
            bytes=None,
            format="",
            width=0,
            height=0,
            sourceWidth=0,
            sourceHeight=0,
            frameSeq=0,
            elapsedMs=elapsed_ms,
            errorCode=code,
            errorMessage=message,
        )


def _error_json(code: str, message: str | None = None, **extra: Any) -> dict[str, Any]:
    data: dict[str, Any] = {"ok": False, "code": str(code or "webview_page_not_ready")}
    if message:
        data["message"] = str(message)
        data["error"] = str(message)
    data.update(extra)
    return data


def _as_int(value: Any, default: int = 0) -> int:
    try:
        return int(float(value))
    except (TypeError, ValueError):
        return default


def _status_code_for_http(status: int) -> str:
    return {
        400: "invalid_argument",
        401: "host_unauthorized",
        403: "host_unauthorized",
        409: "webview_no_frame",
        410: "webview_render_gone",
        503: "webview_page_not_ready",
        504: "webview_timeout",
    }.get(int(status), "host_http_error")


class HostClient:
    """Thin JSON/binary client for the ArkWeb host HTTP protocol.

    One short-lived connection per request keeps the client thread-safe and
    avoids stale keep-alive sockets; loopback handshakes are negligible here.
    """

    def __init__(
        self,
        base_url: str = DEFAULT_HOST_URL,
        token: str | None = DEFAULT_HOST_TOKEN,
        token_header: str = DEFAULT_HOST_TOKEN_HEADER,
        default_timeout: float = 8.0,
    ) -> None:
        self.base_url = str(base_url or DEFAULT_HOST_URL).rstrip("/")
        self.token = token
        self.token_header = token_header or DEFAULT_HOST_TOKEN_HEADER
        self.default_timeout = float(default_timeout)
        parts = urlsplit(self.base_url)
        if parts.scheme not in ("http", "https") or not parts.hostname:
            raise ValueError(f"invalid host URL: {base_url!r}")
        self._scheme = parts.scheme
        self._host = parts.hostname
        self._port = parts.port or (443 if parts.scheme == "https" else 80)
        self._prefix = parts.path.rstrip("/")

    # ------------------------------------------------------------- transport
    def request(
        self,
        method: str,
        path: str,
        payload: Any = None,
        *,
        timeout: float | None = None,
        query: dict[str, Any] | None = None,
    ) -> HostResponse:
        full_path = self._prefix + path
        if query:
            full_path += "?" + urlencode({k: v for k, v in query.items() if v is not None})
        headers = {"Accept": "application/json, image/*, */*", "Connection": "close"}
        if self.token:
            headers[self.token_header] = self.token
        body: bytes | None = None
        if payload is not None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            headers["Content-Type"] = "application/json; charset=utf-8"
        effective_timeout = max(0.5, float(timeout if timeout is not None else self.default_timeout))
        cls = http.client.HTTPSConnection if self._scheme == "https" else http.client.HTTPConnection
        conn = cls(self._host, self._port, timeout=effective_timeout)
        try:
            conn.request(str(method).upper(), full_path, body=body, headers=headers)
            response = conn.getresponse()
            data = response.read()
            response_headers = {str(k).lower(): str(v) for k, v in response.getheaders()}
            return HostResponse(status=int(response.status), headers=response_headers, body=data)
        except (OSError, http.client.HTTPException, ValueError) as exc:
            raise HostTransportError(f"{method} {path}: {exc}") from exc
        finally:
            try:
                conn.close()
            except Exception:  # noqa: BLE001
                pass

    def request_json(
        self,
        method: str,
        path: str,
        payload: Any = None,
        *,
        timeout: float | None = None,
        query: dict[str, Any] | None = None,
        default_code: str = "host_unreachable",
    ) -> dict[str, Any]:
        """Return a dict; never raises for transport or non-JSON failures."""
        try:
            response = self.request(method, path, payload, timeout=timeout, query=query)
        except HostTransportError as exc:
            return _error_json("host_unreachable" if default_code == "host_unreachable" else default_code, str(exc))
        try:
            parsed = json.loads(response.body.decode("utf-8")) if response.body else None
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            return _error_json(
                _status_code_for_http(response.status),
                f"HTTP {response.status}: non-JSON response ({exc})",
                httpStatus=response.status,
            )
        if not isinstance(parsed, dict):
            return _error_json(
                _status_code_for_http(response.status),
                f"HTTP {response.status}: unexpected JSON payload",
                httpStatus=response.status,
            )
        data = dict(parsed)
        if response.status >= 400 or data.get("ok") is False:
            data.setdefault("ok", False)
            if not data.get("code") and not data.get("errorCode"):
                data["code"] = _status_code_for_http(response.status)
            data.setdefault("httpStatus", response.status)
        return data

    # ------------------------------------------------------- host operations
    def ping(self, timeout: float = 2.0) -> dict[str, Any]:
        return self.request_json("GET", "/ping", timeout=timeout)

    def status(self, timeout: float = 5.0) -> dict[str, Any]:
        # Host /status performs a live runJavaScript probe (2.5 s budget inside the host).
        return self.request_json("GET", "/status", timeout=timeout)

    def probe(self, timeout_ms: int = 4000, *, timeout: float | None = None) -> dict[str, Any]:
        # The host's probe runs its own 6 s runJavaScript call; the client must
        # outwait that or a slow page looks like an unreachable host.
        effective = timeout if timeout is not None else max(8.0, timeout_ms / 1000.0 + 2.0)
        return self.request_json("POST", "/probe", {"timeoutMs": int(timeout_ms)}, timeout=effective)

    def eval(self, script: str, timeout_ms: int = 5000, *, timeout: float | None = None) -> dict[str, Any]:
        effective = timeout if timeout is not None else max(2.0, timeout_ms / 1000.0 + 2.0)
        return self.request_json(
            "POST", "/eval", {"script": str(script), "timeoutMs": int(timeout_ms)}, timeout=effective
        )

    def navigate(self, url: str, *, timeout: float = 10.0) -> dict[str, Any]:
        return self.request_json("POST", "/navigate", {"url": str(url)}, timeout=timeout)

    def reload(self, *, timeout: float = 10.0) -> dict[str, Any]:
        return self.request_json("POST", "/reload", {}, timeout=timeout)

    def bridge(self, method: str, args: Iterable[Any] | None = None, *, timeout: float = 4.0) -> dict[str, Any]:
        return self.request_json(
            "POST", "/bridge", {"method": str(method), "args": list(args or [])}, timeout=timeout
        )

    def clipboard(self, text: str, *, timeout: float = 4.0) -> dict[str, Any]:
        return self.request_json("POST", "/clipboard", {"text": str(text)}, timeout=timeout)

    def exit(self, stop_game: bool = True, *, timeout: float = 4.0) -> dict[str, Any]:
        return self.request_json("POST", "/exit", {"stopGame": bool(stop_game)}, timeout=timeout)

    def reset(self, reload_page: bool = False, *, timeout: float = 8.0) -> dict[str, Any]:
        return self.request_json("POST", "/reset", {"reload": bool(reload_page)}, timeout=timeout)

    def logs(self, tail: int = 200, *, timeout: float = 3.0) -> str:
        try:
            response = self.request("GET", "/logs", timeout=timeout, query={"tail": int(tail)})
            return response.body.decode("utf-8", "replace")
        except HostTransportError as exc:
            return f"<host logs unavailable: {exc}>"

    def capture(
        self,
        fmt: str = "jpeg",
        quality: float = 0.92,
        crop: tuple[float, float, float, float] = (0.0, 0.0, 1.0, 1.0),
        prefer_source: bool = True,
        timeout_ms: int = 4000,
    ) -> HostResponse:
        # The host does base64 dataURL capture + decode; 4 s (the Kotlin budget)
        # is tight for a 1080p frame, so allow at least 6 s and wait a bit longer.
        host_timeout_ms = max(6000, int(timeout_ms))
        effective = max(8.0, host_timeout_ms / 1000.0 + 2.0)
        payload = {
            "format": fmt,
            "quality": quality,
            "crop": [float(crop[0]), float(crop[1]), float(crop[2]), float(crop[3])],
            "timeoutMs": host_timeout_ms,
        }
        return self.request("POST", "/capture", payload, timeout=effective)

    # ------------------------------------------------------- probe helpers
    def raw_probe(self, timeout_ms: int = 2500) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
        """Return ``(raw_probe, error_response)``; raw_probe excludes host envelope."""
        response = self.probe(timeout_ms=timeout_ms)
        if response.get("ok") is True:
            raw = response.get("probe")
            if not isinstance(raw, dict):
                raw = {k: v for k, v in response.items() if k not in ("ok", "probe")}
            if raw.get("ok") is False:
                # bridge.js runSafe() failures arrive as an HTTP-200 envelope with
                # probe.ok=false; surface them as a probe error, not a valid state.
                code = str(raw.get("code") or raw.get("errorCode") or "webview_bridge_mismatch")
                message = raw.get("error") or raw.get("message") or "bridge probe failed"
                return None, {"ok": False, "code": code, "message": message, "error": message,
                              "httpStatus": response.get("httpStatus", 200)}
            probe = dict(raw)
            probe["ok"] = True
            if not probe.get("entryState") and response.get("entryState"):
                probe["entryState"] = response.get("entryState")
            if not probe.get("bridgeVersion") and response.get("bridgeVersion"):
                probe["bridgeVersion"] = response.get("bridgeVersion")
            return probe, None
        return None, response


def summarize_host(status: dict[str, Any] | None, probe_response: dict[str, Any] | None,
                   raw_probe: dict[str, Any] | None = None) -> dict[str, Any]:
    """Build the login/entry summary exposed by the control API and CLI."""
    summary: dict[str, Any] = {
        "reachable": False,
        "status_ok": False,
        "probe_ok": False,
        "bridge_ready": None,
        "render_alive": None,
        "page_url": None,
        "host_version": None,
        "viewport_mode": None,
        "network_type": None,
        "host_paused": None,
        "entry_state": None,
        "logged_in": None,
        "ready": False,
        "login_state": "host_unreachable",
        "bridge_version": None,
        "wallet": None,
        "player": None,
        "dialogs": None,
        "queue": None,
        "error": None,
        "error_code": None,
        "http_status": None,
    }
    if status:
        code = status.get("code")
        if status.get("ok") is True:
            summary["reachable"] = True
            summary["status_ok"] = True
            summary["bridge_ready"] = status.get("bridgeReady")
            summary["render_alive"] = status.get("renderAlive")
            summary["page_url"] = status.get("url")
            summary["host_version"] = status.get("hostVersion") or status.get("bridgeVersion")
            summary["viewport_mode"] = status.get("viewportMode")
            summary["network_type"] = status.get("networkType")
            summary["host_paused"] = status.get("paused")
        else:
            summary["error_code"] = code or "host_unreachable"
            summary["error"] = status.get("message") or status.get("error")
            if code != "host_unreachable":
                summary["reachable"] = True
    elif probe_response:
        summary["reachable"] = True

    probe = raw_probe
    if probe is None and probe_response:
        if probe_response.get("ok") is True:
            candidate = probe_response.get("probe")
            if isinstance(candidate, dict):
                probe = dict(candidate)
                if not probe.get("entryState") and probe_response.get("entryState"):
                    probe["entryState"] = probe_response.get("entryState")
        else:
            summary["probe_ok"] = False
            summary["error"] = probe_response.get("message") or probe_response.get("error") or summary["error"]
            summary["error_code"] = probe_response.get("code") or probe_response.get("errorCode") or "unknown"
            summary["http_status"] = probe_response.get("httpStatus")
            if summary["reachable"] or summary["error_code"] != "host_unreachable":
                summary["reachable"] = True
            code = str(summary["error_code"])
            if code == "host_unreachable":
                summary["login_state"] = "host_unreachable"
                summary["reachable"] = False
            elif code == "webview_render_gone":
                summary["login_state"] = "render_gone"
            elif code in ("bridge_unavailable", "webview_bridge_mismatch", "webview_page_not_ready"):
                summary["login_state"] = "page_not_ready"
            elif code == "host_unauthorized":
                summary["login_state"] = "error"
            else:
                summary["login_state"] = "error"
    if probe is not None:
        summary["probe_ok"] = True
        entry_state = probe.get("entryState")
        logged_in = probe.get("loggedIn")
        summary["entry_state"] = entry_state
        summary["logged_in"] = logged_in if isinstance(logged_in, bool) else None
        summary["bridge_version"] = probe.get("bridgeVersion")
        summary["wallet"] = probe.get("wallet")
        summary["player"] = probe.get("player")
        summary["dialogs"] = probe.get("dialogs")
        summary["queue"] = probe.get("queue")
        if summary["logged_in"] is True and entry_state is not None:
            summary["login_state"] = "logged_in"
            summary["ready"] = True
        elif summary["logged_in"] is True:
            summary["login_state"] = "page_not_ready"
        else:
            summary["login_state"] = "logged_out"
        summary["error"] = None
        summary["error_code"] = None
        summary["http_status"] = None
    elif summary["status_ok"] and summary["bridge_ready"] is False:
        summary["login_state"] = "bridge_unavailable"
    return summary


class HttpWebHost:
    """Kotlin ``WebCloudHost`` surface implemented over the loopback HTTP API."""

    GAME_URL = OFFICIAL_CLOUD_URL

    def __init__(self, client: HostClient) -> None:
        self.client = client
        self._held_modifiers: set[str] = set()
        self._closing = False
        self._reload_prev_page_loads: int | None = None
        self._reload_pending_until: float = 0.0

    # -------------------------------------------------------------- helpers
    @staticmethod
    def _json(data: dict[str, Any]) -> str:
        return json.dumps(data, ensure_ascii=False)

    def _error(self, code: str, message: str | None = None, **extra: Any) -> dict[str, Any]:
        return _error_json(code, message, **extra)

    @staticmethod
    def _normalize_bridge_result(response: dict[str, Any], *, fallback_code: str = "webview_input_unresponsive") -> dict[str, Any]:
        """Flatten ``/bridge``'s envelope into the controller's response shape."""
        if response.get("ok") is not True:
            code = str(response.get("code") or response.get("errorCode") or fallback_code)
            message = response.get("message") or response.get("error")
            if code == "webview_eval_error":
                code = fallback_code
            return _error_json(code, message, detail=response.get("detail"))
        value = response.get("value")
        if isinstance(value, dict):
            if value.get("ok") is False:
                code = str(value.get("code") or value.get("errorCode") or fallback_code)
                message = value.get("error") or value.get("message") or value.get("detail")
                return _error_json(code, message, detail=value.get("detail"))
            result = dict(value)
            result["ok"] = True
            return result
        return {"ok": True, "value": value}

    def _bridge(self, method: str, args: list[Any] | None = None, *, timeout: float = 4.0) -> dict[str, Any]:
        return self._normalize_bridge_result(self.client.bridge(method, args, timeout=timeout))

    def _status(self) -> dict[str, Any]:
        return self.client.status(timeout=5.0)

    def _probe(self, timeout_ms: int = 3000) -> tuple[dict[str, Any] | None, dict[str, Any] | None]:
        return self.client.raw_probe(timeout_ms=timeout_ms)

    # ------------------------------------------------------------ Kotlin API
    def getHostState(self) -> str:
        status = self._status()
        if status.get("ok") is not True:
            return self._json(self._error("webview_page_not_ready", status.get("message") or status.get("error") or "host unreachable"))
        state = {k: v for k, v in status.items() if k not in ("ok", "httpStatus")}
        state.setdefault("attached", True)
        state.setdefault("visible", True)
        state.setdefault("renderAlive", True)
        state.setdefault("networkType", "unknown")
        state.setdefault("paused", False)
        state["ok"] = True
        return self._json(state)

    def ensurePageReady(self, url: str = OFFICIAL_CLOUD_URL, viewportMode: str = VIEWPORT_GAME_1080,
                        timeoutMs: int = 30_000) -> str:
        """Idempotent page/bridge readiness: navigate only when the page/bridge is unusable."""
        target_url = str(url or self.GAME_URL)
        deadline = time.monotonic() + max(1.0, float(timeoutMs) / 1000.0)
        if not target_url.startswith(OFFICIAL_PAGE_PREFIX):
            return self._json(self._error("invalid_argument", f"URL outside official allowlist: {target_url}"))

        # After POST /reload, ArkWeb returns 200 before onPageBegin fires, so
        # avoid reusing the dying page's cached bridge/probe response.
        if self._reload_prev_page_loads is not None:
            prev_loads = self._reload_prev_page_loads
            while time.monotonic() < min(deadline, self._reload_pending_until):
                st = self._status()
                cur_loads = int(st.get("pageLoads") or 0) if st.get("ok") is True else prev_loads
                if cur_loads > prev_loads or st.get("bridgeReady") is False:
                    break
                time.sleep(0.15)
            self._reload_prev_page_loads = None
            self._reload_pending_until = 0.0

        status = self._status()
        if status.get("ok") is True and status.get("isLoading") is not True:
            raw, probe_error = self._probe(2000)
            if raw is not None:
                return self._json({"ok": True, "reused": True, "url": status.get("url") or target_url,
                                   "bridgeReady": True, "bridgeVersion": raw.get("bridgeVersion")})
        else:
            raw, probe_error = None, None

        navigated = False
        if status.get("renderAlive") is False:
            if status.get("attached") is False:
                # WebView not attached yet (host still starting): retryable.
                return self._json(self._error("webview_page_not_ready", "WebView is not attached yet"))
            return self._json(self._error("webview_render_gone", "WebView render process is gone"))

        def _navigate() -> dict[str, Any] | None:
            nonlocal navigated
            result = self.client.navigate(target_url, timeout=max(3.0, min(10.0, deadline - time.monotonic())))
            if result.get("ok") is True:
                navigated = True
                return None
            return self._error(str(result.get("code") or "webview_page_not_ready"),
                               result.get("message") or result.get("error"))

        page_ok = bool(status.get("ok") is True and str(status.get("url") or "").startswith(OFFICIAL_PAGE_PREFIX))
        if not page_ok and status.get("ok") is True:
            error = _navigate()
            if error:
                return self._json(error)

        # Give an in-flight load a short chance before forcing a navigation.
        poll_interval = 0.3
        reload_after = time.monotonic() + 2.0
        while time.monotonic() < deadline:
            time.sleep(poll_interval)
            status = self._status()
            if status.get("ok") is True and status.get("renderAlive") is False:
                if status.get("attached") is False:
                    return self._json(self._error("webview_page_not_ready", "WebView is not attached yet"))
                return self._json(self._error("webview_render_gone", "WebView render process is gone"))
            if status.get("ok") is True and status.get("isLoading") is True:
                continue
            raw, probe_error = self._probe(2000)
            if raw is not None:
                return self._json({"ok": True, "reused": navigated is False, "navigated": navigated,
                                   "url": target_url, "bridgeReady": True,
                                   "bridgeVersion": raw.get("bridgeVersion")})
            if not navigated and time.monotonic() >= reload_after:
                error = _navigate()
                if error:
                    return self._json(error)
                reload_after = time.monotonic() + 1e9
            if probe_error and probe_error.get("code") == "host_unreachable":
                return self._json(self._error("webview_page_not_ready",
                                              probe_error.get("message") or "host unreachable"))
        message = (probe_error or {}).get("message") or (probe_error or {}).get("error") or "official page/bridge not ready in time"
        return self._json(self._error("webview_timeout", message))

    def setViewportMode(self, mode: str) -> str:
        target = str(mode or "").strip()
        if target != VIEWPORT_GAME_1080:
            return self._json(self._error("invalid_argument", f"unsupported viewportMode: {target!r}"))
        # The ArkWeb host only serves the 1080p PC game view; reloading the
        # official page mirrors Kotlin's setViewportMode(loadOfficial=true).
        prev_status = self._status()
        prev_loads = int(prev_status.get("pageLoads") or 0) if prev_status.get("ok") is True else 0
        result = self.client.reload(timeout=8.0)
        if result.get("ok") is True:
            self._reload_prev_page_loads = prev_loads
            self._reload_pending_until = time.monotonic() + 5.0
            return self._json({"ok": True})
        return self._json(self._error(str(result.get("code") or "webview_page_not_ready"),
                                      result.get("message") or result.get("error")))

    def probePage(self, timeoutMs: int = 4000) -> str:
        raw, error = self._probe(timeoutMs)
        if raw is not None:
            return self._json(raw)
        code = str((error or {}).get("code") or (error or {}).get("errorCode") or "webview_page_not_ready")
        message = (error or {}).get("message") or (error or {}).get("error") or "probe failed"
        if code == "bridge_unavailable":
            # Not a bridge mismatch: the page may still be loading. The
            # controller retries webview_page_not_ready in ensurePageReady.
            code = "webview_page_not_ready"
        if code in ("webview_eval_error", "host_unreachable"):
            code = "webview_page_not_ready"
        return self._json(self._error(code, message, detail=(error or {}).get("code")))

    def evalScript(self, expression: str, timeoutMs: int = 5000):
        result = self.client.eval(str(expression), int(timeoutMs))
        if result.get("ok") is True:
            return self._json({"ok": True, "value": result.get("value")})
        code = str(result.get("code") or result.get("errorCode") or "webview_eval_error")
        message = result.get("message") or result.get("error") or "evalScript failed"
        if code == "host_unreachable":
            code = "webview_page_not_ready"
        return self._json(self._error(code, message, detail=result.get("detail")))

    def captureFrame(self, format: str = "auto", quality: int = 92, cropLeft: float = 0.0, cropTop: float = 0.0,
                     cropWidth: float = 1.0, cropHeight: float = 1.0, preferSource: bool = True,
                     timeoutMs: int = 4000) -> FrameResult:
        started = time.monotonic()
        requested = str(format or "auto").strip().lower()
        if requested in ("auto", "jpg", "jpeg"):
            target = "jpeg"
        elif requested == "png":
            target = "png"
        else:
            target = "jpeg"
        q = float(quality)
        if q > 1.0:
            q = q / 100.0
        q = min(1.0, max(0.05, q))
        try:
            response = self.client.capture(
                fmt=target,
                quality=q,
                crop=(float(cropLeft), float(cropTop), float(cropWidth), float(cropHeight)),
                prefer_source=bool(preferSource),
                timeout_ms=int(timeoutMs),
            )
        except HostTransportError as exc:
            return FrameResult.error("webview_frame_failed", f"host unreachable: {exc}",
                                     elapsed_ms=int((time.monotonic() - started) * 1000))
        elapsed_ms = int((time.monotonic() - started) * 1000)
        headers = response.headers
        if response.status == 200 and headers.get("x-m7a-capture-ok") == "1" and response.body:
            body = response.body
            fmt = str(headers.get("x-m7a-format") or "").strip().lower()
            if not fmt:
                ctype = response.content_type.split(";")[0].strip().lower()
                fmt = {"image/jpeg": "jpeg", "image/jpg": "jpeg", "image/png": "png", "image/webp": "webp"}.get(ctype, "jpeg")
            if fmt == "jpg":
                fmt = "jpeg"
            width = _as_int(headers.get("x-m7a-width"))
            height = _as_int(headers.get("x-m7a-height"))
            source_width = _as_int(headers.get("x-m7a-source-width"))
            source_height = _as_int(headers.get("x-m7a-source-height"))
            if width <= 0 or height <= 0 or source_width <= 0 or source_height <= 0:
                try:
                    with Image.open(BytesIO(body)) as probe_image:
                        width = width or probe_image.width
                        height = height or probe_image.height
                        if source_width <= 0:
                            source_width = int(round(width / cropWidth)) if cropWidth > 0 else width
                        if source_height <= 0:
                            source_height = int(round(height / cropHeight)) if cropHeight > 0 else height
                except Exception:  # noqa: BLE001 - headers are authoritative; fall back to what we know
                    width = width or 1920
                    height = height or 1080
                    source_width = source_width or 1920
                    source_height = source_height or 1080
            return FrameResult(
                ok=True,
                bytes=body,
                format=fmt,
                width=width,
                height=height,
                sourceWidth=source_width,
                sourceHeight=source_height,
                frameSeq=_as_int(headers.get("x-m7a-frame-seq")),
                elapsedMs=_as_int(headers.get("x-m7a-elapsed-ms"), elapsed_ms),
                errorCode=None,
                errorMessage=None,
                reqId=_as_int(headers.get("x-m7a-req-id")),
                bridgeVersion=headers.get("x-m7a-bridge-version"),
            )
        # Host reported an error as JSON (409 no_frame, 503 page not ready, 504 timeout, ...).
        code = "webview_frame_failed"
        message = f"capture failed with HTTP {response.status}"
        try:
            data = json.loads(response.body.decode("utf-8"))
            if isinstance(data, dict):
                code = str(data.get("code") or data.get("errorCode") or _status_code_for_http(response.status))
                message = data.get("message") or data.get("error") or message
        except Exception:  # noqa: BLE001
            code = _status_code_for_http(response.status)
        # Map host-lab capture codes onto the Android controller's vocabulary:
        # timeouts count toward the controller's consecutive-timeout budget, and
        # transient handler/busy/missing-bridge failures are retryable frame errors.
        if code in ("capture_timeout",):
            code = "webview_timeout"
        elif code in ("capture_busy", "handler_unavailable", "bridge_unavailable",
                      "webview_eval_error", "host_unreachable"):
            code = "webview_frame_failed"
        return FrameResult.error(code, str(message), elapsed_ms=elapsed_ms)

    # --------------------------------------------------------------- input
    def _modifier_extra(self) -> dict[str, bool]:
        held = self._held_modifiers
        return {
            "altKey": bool(held & {"altleft", "altright"}),
            "shiftKey": bool(held & {"shiftleft", "shiftright"}),
            "ctrlKey": bool(held & {"controlleft", "controlright"}),
        }

    def _track_key(self, name: str, down: bool) -> None:
        if name in {"altleft", "altright", "shiftleft", "shiftright", "controlleft", "controlright"}:
            if down:
                self._held_modifiers.add(name)
            else:
                self._held_modifiers.discard(name)

    def sendKey(self, name: str, mode: str = "tap", holdMs: int = 0, target: str = "native",
                timeoutMs: int = 3000) -> str:
        key = str(name or "").strip().lower()
        action = str(mode or "tap").strip().lower()
        if not key:
            return self._json(self._error("invalid_argument", "empty key name"))
        if action not in ("tap", "down", "up"):
            return self._json(self._error("invalid_argument", f"unsupported key mode: {action}"))
        timeout = max(2.0, timeoutMs / 1000.0 + 2.0)
        if action == "down":
            result = self._bridge("key", [key, True], timeout=timeout)
            if result.get("ok") is True:
                self._track_key(key, True)
            return self._json(result)
        if action == "up":
            result = self._bridge("key", [key, False], timeout=timeout)
            if result.get("ok") is True:
                self._track_key(key, False)
            return self._json(result)
        # tap: keydown -> hold -> keyup, mirroring Kotlin's tap handling.
        hold_s = min(2.0, max(0.03, float(holdMs or 0) / 1000.0))
        down = self._bridge("key", [key, True], timeout=timeout)
        if down.get("ok") is not True:
            return self._json(down)
        self._track_key(key, True)
        try:
            time.sleep(hold_s)
        finally:
            up = self._bridge("key", [key, False], timeout=timeout)
            if up.get("ok") is True:
                self._track_key(key, False)
        if up.get("ok") is not True:
            return self._json(up)
        return self._json({"ok": True, "path": "dom", "action": "tap", "key": key, "holdMs": int(round(hold_s * 1000))})

    def sendMouse(self, action: str, x: float, y: float, endX: float | None = None, endY: float | None = None,
                  durationMs: int = 0, wheelDeltaY: float = 0.0, mode: str = "dom",
                  timeoutMs: int = 3000) -> str:
        act = str(action or "").strip().lower()
        if act not in ("click", "down", "up", "move", "drag", "wheel"):
            return self._json(self._error("invalid_argument", f"unsupported mouse action: {act}"))
        try:
            fx, fy = float(x), float(y)
            ex, ey = (float(endX) if endX is not None else fx), (float(endY) if endY is not None else fy)
        except (TypeError, ValueError):
            return self._json(self._error("invalid_argument", "invalid mouse coordinates"))
        timeout = max(2.0, timeoutMs / 1000.0 + 2.0)
        extra = self._modifier_extra()
        if act == "wheel":
            extra.update({"x": fx, "y": fy, "deltaY": float(wheelDeltaY)})
            result = self._bridge("mouse", ["wheel", fx, fy, extra], timeout=timeout)
            return self._json(result)
        if act == "drag":
            duration = max(100, min(2000, int(durationMs or 0)))
            extra.update({"endX": ex, "endY": ey, "durationMs": duration})
            result = self._bridge("mouse", ["drag", fx, fy, extra], timeout=timeout + duration / 1000.0)
            if result.get("ok") is True:
                # bridge.js performs the drag with timers and returns immediately;
                # wait so the caller's "drag finished" contract matches Kotlin.
                time.sleep(duration / 1000.0 + 0.05)
            return self._json(result)
        result = self._bridge("mouse", [act, fx, fy, extra], timeout=timeout)
        return self._json(result)

    def sendRelativeMove(self, dx: float, dy: float = 0.0, timeoutMs: int = 3000) -> str:
        try:
            fdx, fdy = float(dx), float(dy)
        except (TypeError, ValueError):
            return self._json(self._error("invalid_argument", "invalid relative movement"))
        if abs(fdx) > 2000.0 or abs(fdy) > 2000.0:
            return self._json(self._error("invalid_argument", "relative movement exceeds 2000 px per axis"))
        timeout = max(2.0, timeoutMs / 1000.0 + 2.0)
        result = self._bridge("relative", [fdx, fdy], timeout=timeout)
        return self._json(result)

    def releaseAllInputs(self) -> str:
        self._held_modifiers.clear()
        result = self._bridge("releaseAll", [], timeout=4.0)
        if result.get("ok") is not True:
            # Never leave keys/mouse held: best-effort direct bridge eval fallback.
            fallback = self.client.eval(
                "(()=>{try{if(window.m7cloud&&typeof window.m7cloud.releaseAll==='function'){return window.m7cloud.releaseAll();}return {ok:true,skipped:true};}catch(e){return {ok:false,code:'webview_input_unresponsive',error:String(e&&e.message?e.message:e)};}})()",
                2000,
            )
            if fallback.get("ok") is True:
                return self._json({"ok": True, "path": "dom-fallback"})
            return self._json(result)
        return self._json({"ok": True, "path": "dom"})

    # --------------------------------------------------------- clipboard/exit
    def setClipboard(self, text: str) -> str:
        result = self.client.clipboard(str(text), timeout=4.0)
        normalized = self._normalize_bridge_result(result, fallback_code="webview_input_unresponsive")
        return self._json(normalized)

    def clearLoginData(self, timeoutMs: int = 5000) -> str:
        return self._json(self._error("unsupported", "clearLoginData is not exposed by the ArkWeb host API"))

    def resetSessionState(self) -> str:
        result = self.client.reset(reload_page=False, timeout=8.0)
        if result.get("ok") is True:
            return self._json({"ok": True})
        return self._json(self._error(str(result.get("code") or "cleanup_pending"),
                                      result.get("message") or result.get("error")))

    @staticmethod
    def _is_queuing(probe: dict[str, Any]) -> bool:
        entry = probe.get("entryState")
        queue = probe.get("queue") if isinstance(probe.get("queue"), dict) else {}
        return entry in QUEUE_STATES or bool(queue.get("queuing"))

    @staticmethod
    def _is_in_game(probe: dict[str, Any]) -> bool:
        entry = probe.get("entryState")
        player = probe.get("player") if isinstance(probe.get("player"), dict) else {}
        return entry in GAME_STATES or player.get("connected") is True

    def _poll_until(self, predicate, deadline: float, *, timeout_ms: int = 1500) -> tuple[dict[str, Any] | None, bool]:
        while time.monotonic() < deadline:
            probe, _ = self._probe(min(timeout_ms, max(600, int((deadline - time.monotonic()) * 1000))))
            if probe is not None and predicate(probe):
                return probe, True
            time.sleep(0.25)
        return None, False

    def exitCloudGame(self, timeoutMs: int = 8000) -> str:
        """Stop a running stream / leave the queue, confirm via probe, then reset.

        arkweb-host's /exit only calls stopGame; polling and reset live here (the
        Kotlin host does the same orchestration natively).
        """
        deadline = time.monotonic() + max(1.0, float(timeoutMs) / 1000.0)
        try:
            self.releaseAllInputs()
        except Exception:  # noqa: BLE001 - release is best effort during teardown
            pass
        probe, _ = self._probe(1500)
        if probe is not None and self._is_queuing(probe):
            leave = self._bridge("leaveQueue", [], timeout=3.0)
            left_by_action = leave.get("ok") is True
            probe, cleared = self._poll_until(lambda p: not self._is_queuing(p), deadline)
            if not cleared:
                self.client.reset(reload_page=True, timeout=8.0)
                return self._json(self._error("cleanup_pending", "Timed out leaving the cloud game queue; reloaded the page"))
            if not self._is_in_game(probe):
                self.client.reset(reload_page=False, timeout=8.0)
                return self._json({"ok": True, "disconnected": True, "leftQueue": True, "leftByAction": left_by_action})
            # queue ended and the stream started: fall through to stopGame
        if probe is None:
            self.client.exit(stop_game=True, timeout=max(2.0, min(4.0, deadline - time.monotonic())))
            self.client.reset(reload_page=True, timeout=8.0)
            return self._json({"ok": True, "disconnected": True, "forcedReload": True})
        if self._is_in_game(probe):
            self.client.exit(stop_game=True, timeout=max(2.0, min(4.0, deadline - time.monotonic())))
            _, stopped = self._poll_until(lambda p: not self._is_in_game(p), deadline)
            if stopped:
                self.client.reset(reload_page=False, timeout=8.0)
                return self._json({"ok": True, "disconnected": True})
            self.client.reset(reload_page=True, timeout=8.0)
            return self._json(self._error("cleanup_pending", "Timed out confirming cloud game disconnect; reloaded the page"))
        # Not in game and not queued (login/lobby/unknown): nothing is consuming time.
        self.client.reset(reload_page=False, timeout=8.0)
        return self._json({"ok": True, "disconnected": True})
