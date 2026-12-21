"""Control HTTP server + login-gated task queue tests (stub runner, real service/core)."""
from __future__ import annotations

import json
import sys
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.control import ControlServer  # noqa: E402
from m7a_bridge.mock_host import DEFAULT_TOKEN, MockHostServer  # noqa: E402
from m7a_bridge.service import CloudService, ServiceOptions  # noqa: E402

FIXTURE = str(H.FIXTURE_TITLE)


def http_json(url, method="GET", payload=None, headers=None, timeout=15.0):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    if payload is not None:
        request.add_header("Content-Type", "application/json")
    for key, value in (headers or {}).items():
        request.add_header(key, value)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8")
        try:
            return exc.code, json.loads(body)
        except json.JSONDecodeError:
            return exc.code, {"raw": body}


def wait_until(predicate, timeout=8.0, interval=0.02, message="condition"):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        last = predicate()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"timed out waiting for {message}; last={last!r}")


class _FakeService:
    def __init__(self):
        self.started = None
        self.stopped = 0

    def status_payload(self):
        return {"ok": True, "state": "idle", "ready": True}

    def logs_payload(self, *, since=0, tail=200):
        return {"ok": True, "logs": [], "log_count": 0, "since": since, "tail": tail}

    def probe_payload(self):
        return {"ok": True, "host": {}, "login": {}}

    def start_task(self, task=None, settings=None, safe=None):
        self.started = (task, settings, safe)
        return 200, {"ok": True, "accepted": True, "task": task, "safe": safe}

    def stop_task(self):
        self.stopped += 1
        return 200, {"ok": True, "stopping": False}

    def pause_task(self, reason=None):
        self.paused_reason = reason
        return 200, {"ok": True, "pause_reason": reason}

    def resume_task(self):
        return 200, {"ok": True}

    def config_payload(self):
        return 200, {"ok": True, "settings": {}, "progress": {}}

    def update_config(self, settings=None):
        self.updated_settings = settings
        return 200, {"ok": True, "settings": settings or {}, "progress": {}}

    def catalog_payload(self):
        return 200, {"ok": True, "instances": {}, "characters": []}


class ControlServerUnitTests(unittest.TestCase):
    def test_token_and_routes(self):
        fake = _FakeService()
        server = ControlServer(fake, port=0, token="secret-token", quiet=True)
        server.start()
        self.addCleanup(server.stop)
        base = server.base_url
        status, body = http_json(base + "/status", headers={"X-M7A-Control-Token": "secret-token"})
        self.assertEqual(status, 200)
        self.assertTrue(body["ok"])
        status, body = http_json(base + "/status")
        self.assertEqual(status, 403)
        self.assertFalse(body["ok"])
        status, body = http_json(base + "/status", headers={"X-M7A-Control-Token": "wrong"})
        self.assertEqual(status, 403)
        status, body = http_json(base + "/start", "POST", {"task": "DAILY", "safe": True},
                                 headers={"X-M7A-Control-Token": "secret-token"})
        self.assertEqual(status, 200)
        self.assertEqual(fake.started, ("DAILY", None, True))
        status, body = http_json(base + "/stop", "POST", {}, headers={"X-M7A-Control-Token": "secret-token"})
        self.assertEqual(status, 200)
        self.assertEqual(fake.stopped, 1)
        status, body = http_json(base + "/logs?since=3&tail=9", headers={"X-M7A-Control-Token": "secret-token"})
        self.assertEqual(status, 200)
        self.assertEqual((body["since"], body["tail"]), (3, 9))
        status, _ = http_json(base + "/nope", headers={"X-M7A-Control-Token": "secret-token"})
        self.assertEqual(status, 404)

    def test_tokenless_by_default(self):
        fake = _FakeService()
        server = ControlServer(fake, port=0, quiet=True)
        server.start()
        self.addCleanup(server.stop)
        status, body = http_json(server.base_url + "/status")
        self.assertEqual(status, 200)
        self.assertFalse(server.token)


class ControlServiceLoginQueueTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.core = H.core()

    def setUp(self):
        self.mock_server = MockHostServer(phase="login", fixture=FIXTURE, auto_start=False)
        self.mock_server.start()
        self.addCleanup(self.mock_server.stop)
        self.mock = self.mock_server.mock
        self.hold = threading.Event()
        self.runner_calls = []
        self.service = None

        def runner(request):
            self.runner_calls.append(request)
            while self.hold.is_set():
                bridge = self.service.bridge
                if bridge is not None and bridge.isCancelled():
                    return "stopped"
                time.sleep(0.02)
            return "success"

        self.service = CloudService(
            ServiceOptions(
                host_url=self.mock_server.base_url,
                host_token=DEFAULT_TOKEN,
                data_dir=str(H.STATE_DIR),
                control_port=0,
                poll_interval=0.05,
                login_poll_interval=0.05,
                echo=False,
                preload_ocr=False,
            ),
            runner=runner,
        )
        self.assertTrue(self.service.startup())
        self.control = self.service.start_control_server(port=0)
        self.base = self.control.base_url
        self.worker = threading.Thread(target=self.service.serve_forever, args=(0.05,), daemon=True)
        self.worker.start()
        self.addCleanup(self._cleanup)
        wait_until(lambda: self.status()["state"] == "waiting_login", message="waiting_login")

    def _cleanup(self):
        self.hold.clear()
        try:
            self.service.shutdown_task()
        except Exception:
            pass
        self.control.stop()
        self.worker.join(timeout=3)

    def status(self):
        return http_json(self.base + "/status")[1]

    def test_start_waits_for_login_then_runs_and_stops(self):
        status = self.status()
        self.assertFalse(status["ready"])
        self.assertTrue(status["can_start"])
        self.assertFalse(status["logged_in"])
        self.assertEqual(status["login_state"], "logged_out")
        self.assertEqual(status["login"]["entry_state"], "login")
        self.assertEqual(status["host"]["login_state"], "logged_out")
        self.assertEqual(status["state"], "waiting_login")
        self.assertEqual(status["task"]["state"], "idle")
        self.assertIn("DAILY", status["supported_tasks"])
        self.assertIn("POWER", status["supported_tasks"])
        self.assertTrue(status["logs"], "recent logs should be exposed")

        # DAILY defaults to safe=true and must NOT start while logged out.
        code, body = http_json(self.base + "/start", "POST", {"task": "DAILY"})
        self.assertEqual(code, 200, body)
        self.assertTrue(body["accepted"])
        self.assertTrue(body["safe"])
        self.assertTrue(body["waiting_for_login"])
        self.assertTrue(body["queued"])
        wait_until(lambda: self.status()["task"]["state"] == "queued", message="task queued")
        time.sleep(0.35)
        status = self.status()
        self.assertEqual(self.runner_calls, [], "task must wait for login before starting")
        self.assertEqual(status["state"], "waiting_login")
        self.assertFalse(status["ready"])
        self.assertTrue(status["queued"])
        self.assertEqual(status["task"]["task"], "DAILY")
        self.assertTrue(status["task"]["safe"])
        self.assertEqual(self.mock.click_enter_calls, 0)
        self.assertEqual(self.mock.bridge_calls, [], "no bridge input while waiting for login")
        self.assertFalse(any(r["path"] == "/capture" for r in self.mock.requests))
        self.assertFalse(any(r["path"] == "/eval" for r in self.mock.requests))

        # Simulate the user finishing login manually.
        self.hold.set()
        self.mock.set_phase("lobby")
        wait_until(lambda: self.runner_calls and "DAILY" == self.runner_calls[0]["task"], message="runner called")
        wait_until(lambda: self.status()["task"]["state"] == "running", message="task running")
        request = self.runner_calls[0]
        self.assertTrue(request["safe"])
        self.assertEqual(request["task"], "DAILY")
        self.assertIn("daily_memory_one_enable", request["overrides"])
        self.assertFalse(request["overrides"]["daily_memory_one_enable"])
        self.assertFalse(request["overrides"]["power_enable"])
        self.assertEqual(request["settings"], {})
        status = self.status()
        self.assertEqual(status["state"], "running")
        self.assertFalse(status["ready"])
        self.assertTrue(status["logged_in"])
        self.assertEqual(status["login"]["entry_state"], "signed_in_lobby")
        self.assertTrue(status["task_running"])

        # Stop a running task.
        code, body = http_json(self.base + "/stop", "POST", {})
        self.assertEqual(code, 200, body)
        self.assertTrue(body["stopping"])
        wait_until(lambda: self.status()["task"]["state"] == "stopped", message="task stopped")
        wait_until(lambda: self.status()["state"] == "idle", message="idle after stop")
        status = self.status()
        self.assertTrue(status["ready"])
        self.assertEqual(status["task"]["result"], "stopped")

        # POWER (safe by default) with an explicit setting override.
        self.hold.clear()
        code, body = http_json(self.base + "/start", "POST", {
            "task": "POWER",
            "safe": True,
            "settings": {"use_fuel": True},
        })
        self.assertEqual(code, 200, body)
        wait_until(lambda: len(self.runner_calls) >= 2, message="power runner call")
        wait_until(lambda: self.status()["state"] == "idle", message="idle after power")
        status = self.status()
        request = self.runner_calls[1]
        self.assertEqual(request["task"], "POWER")
        self.assertTrue(request["safe"])
        self.assertTrue(request["overrides"]["use_fuel"], "explicit setting wins over safe preset")
        self.assertTrue(request["overrides"]["power_enable"])
        self.assertFalse(request["overrides"]["echo_of_war_enable"])
        self.assertEqual(status["task"]["state"], "succeeded")
        self.assertEqual(status["task"]["result"], "success")
        self.assertTrue(status["ready"])

        # ROUTINE is not safe by default.
        code, body = http_json(self.base + "/start", "POST", {"task": "ROUTINE"})
        self.assertEqual(code, 200, body)
        self.assertFalse(body["safe"])
        wait_until(lambda: len(self.runner_calls) >= 3, message="routine runner call")
        wait_until(lambda: self.status()["state"] == "idle", message="idle after routine")
        self.assertFalse(self.runner_calls[2]["safe"])

        # Validation errors.
        code, body = http_json(self.base + "/start", "POST", {"task": "DAILY", "settings": {"not_a_setting": 1}})
        self.assertEqual(code, 400)
        self.assertEqual(body["code"], "invalid_settings")
        code, body = http_json(self.base + "/start", "POST", {"task": "NOT_A_TASK"})
        self.assertEqual(code, 400)
        self.assertEqual(body["code"], "unsupported_task")
        code, body = http_json(self.base + "/start", "POST", {})
        self.assertEqual(code, 400)
        self.assertEqual(body["code"], "missing_task")

        # Logs and probe endpoints.
        code, logs = http_json(self.base + "/logs?since=0&tail=5")
        self.assertEqual(code, 200)
        self.assertTrue(logs["ok"])
        self.assertLessEqual(len(logs["logs"]), 5)
        self.assertGreaterEqual(logs["log_count"], 5)
        code, probe = http_json(self.base + "/probe")
        self.assertEqual(code, 200)
        self.assertTrue(probe["ok"])
        self.assertEqual(probe["login"]["entry_state"], "signed_in_lobby")

        # The service never sent game input in this test (runner is a stub).
        self.assertEqual(self.mock.bridge_calls, [])
        self.assertEqual(self.mock.click_enter_calls, 0)

    def test_busy_rejects_second_start(self):
        self.hold.set()
        self.mock.set_phase("lobby")
        code, body = http_json(self.base + "/start", "POST", {"task": "DAILY"})
        self.assertEqual(code, 200, body)
        wait_until(lambda: self.status()["task"]["state"] == "running", message="running")
        code, body = http_json(self.base + "/start", "POST", {"task": "POWER"})
        self.assertEqual(code, 409)
        self.assertEqual(body["code"], "busy")
        # stop clears the queued/running task; this runner only returns when cancelled
        code, body = http_json(self.base + "/stop", "POST", {})
        self.assertEqual(code, 200, body)
        wait_until(lambda: self.status()["task"]["state"] == "stopped", message="stopped")
        wait_until(lambda: self.status()["state"] == "idle", message="idle")

    def test_config_catalog_and_pause_reason(self):
        code, cfg_body = http_json(self.base + "/config")
        self.assertEqual(code, 200, cfg_body)
        self.assertTrue(cfg_body["ok"])
        self.assertIn("power_enable", cfg_body["settings"])
        self.assertIn("reward_message_enable", cfg_body["settings"])
        self.assertIn("progress", cfg_body)

        original_msg = bool(cfg_body["settings"]["reward_message_enable"])
        code, upd = http_json(self.base + "/config", "POST", {"settings": {"reward_message_enable": not original_msg}})
        self.assertEqual(code, 200, upd)
        self.assertEqual(upd["settings"]["reward_message_enable"], not original_msg)
        # Restore original value
        code, upd2 = http_json(self.base + "/config", "POST", {"settings": {"reward_message_enable": original_msg}})
        self.assertEqual(code, 200, upd2)
        self.assertEqual(upd2["settings"]["reward_message_enable"], original_msg)

        # Reject unknown key
        code, bad = http_json(self.base + "/config", "POST", {"settings": {"no_such_key": True}})
        self.assertEqual(code, 400)
        self.assertEqual(bad["code"], "invalid_settings")

        # Catalog returns instances (without "无") and characters
        code, cat = http_json(self.base + "/catalog")
        self.assertEqual(code, 200, cat)
        self.assertTrue(cat["ok"])
        self.assertIn("拟造花萼（金）", cat["instances"])
        self.assertFalse(any(item["id"] == "无" for item in cat["instances"]["拟造花萼（金）"]))
        self.assertGreater(len(cat["characters"]), 10)

        # Busy config update rejected with 409; pause captures reason
        self.hold.set()
        self.mock.set_phase("lobby")
        code, _ = http_json(self.base + "/start", "POST", {"task": "DAILY"})
        self.assertEqual(code, 200)
        wait_until(lambda: self.status()["task"]["state"] == "running", message="running for config/pause")
        code, busy = http_json(self.base + "/config", "POST", {"settings": {"reward_message_enable": original_msg}})
        self.assertEqual(code, 409)
        self.assertEqual(busy["code"], "busy")
        code, pause_body = http_json(self.base + "/pause", "POST", {"reason": "background"})
        self.assertIn(code, (200, 409))
        if code == 200:
            self.assertEqual(pause_body["pause_reason"], "background")
            self.assertEqual(self.status()["control"]["pause_reason"], "background")
            http_json(self.base + "/resume", "POST", {})
        http_json(self.base + "/stop", "POST", {})
        wait_until(lambda: self.status()["state"] == "idle", message="idle after config/pause")


if __name__ == "__main__":
    unittest.main(verbosity=2)


class ServiceRealEntryTests(unittest.TestCase):
    """The production path: control /start -> login gate -> android_task.run -> real shared controller."""

    @classmethod
    def setUpClass(cls):
        cls.core = H.core()
        cls.entry = cls.core.entry

    def test_start_after_login_runs_real_shared_entry_over_mock_host(self):
        routine_seen = []

        def fake_routine(cfg, *, on_summary=None, on_step=None):
            routine_seen.append(True)
            if on_summary is not None:
                on_summary("shared entry routine summary")
            return True

        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=True, queue_probes=1, loading_probes=1) as server, \
                mock.patch.object(self.entry, "_wait_for_webcloud_game_ready", lambda *a, **k: True), \
                mock.patch.object(self.entry, "_run_webcloud_routine", fake_routine):
            service = CloudService(
                ServiceOptions(
                    host_url=server.base_url,
                    host_token=DEFAULT_TOKEN,
                    data_dir=str(H.STATE_DIR),
                    control_port=0,
                    poll_interval=0.05,
                    login_poll_interval=0.05,
                    echo=False,
                    preload_ocr=False,
                )
            )
            self.assertTrue(service.startup())
            control = service.start_control_server(port=0)
            worker = threading.Thread(target=service.serve_forever, args=(0.05,), daemon=True)
            worker.start()
            try:
                wait_until(lambda: http_json(control.base_url + "/status")[1]["state"] == "waiting_login",
                           message="service waiting_login")
                code, body = http_json(control.base_url + "/start", "POST", {"task": "ROUTINE", "safe": True})
                self.assertEqual(code, 200, body)
                time.sleep(0.3)
                self.assertEqual(server.mock.click_enter_calls, 0, "queued task must not touch the page before login")
                self.assertFalse(any(r["path"] in ("/eval", "/bridge") for r in server.mock.requests))

                server.mock.set_phase("lobby")
                wait_until(lambda: routine_seen, timeout=25.0, message="real entry run")
                wait_until(lambda: http_json(control.base_url + "/status")[1]["task"]["state"] == "succeeded",
                           timeout=25.0, message="succeeded")
                wait_until(lambda: http_json(control.base_url + "/status")[1]["state"] == "idle",
                           timeout=10.0, message="idle after task")
                status = http_json(control.base_url + "/status")[1]
                self.assertTrue(status["ready"])
                self.assertTrue(status["logged_in"])
                self.assertEqual(status["task"]["summary"], "shared entry routine summary")
                self.assertEqual(status["task"]["result"], "success")
                self.assertEqual(server.mock.click_enter_calls, 1, "clickEnter happens only after login")
                self.assertGreaterEqual(server.mock.capture_calls, 1)
                self.assertEqual(server.mock.key_events, [])
                self.assertEqual(server.mock.mouse_events, [])
                self.assertEqual(server.mock.stop_game_calls, 1)
                self.assertEqual(server.mock.phase, "lobby")
                self.assertIn("stopGame", server.mock.bridge_methods())
                logs = [item["text"] for item in status["logs"]]
                self.assertTrue(any("OCR 运行时就绪" in text for text in logs), logs[-20:])
                # No desktop controller / Selenium was used: the "cloud" backend resolved to our controller.
                self.assertIsNone(self.core.controller())
            finally:
                service.shutdown_task()
                control.stop()
                worker.join(timeout=5)


if __name__ == "__main__":
    unittest.main(verbosity=2)
