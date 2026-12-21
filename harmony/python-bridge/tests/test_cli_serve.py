"""Subprocess `serve` mode test: control server handshake + env config + login-gated queue."""
from __future__ import annotations

import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.mock_host import DEFAULT_TOKEN, MockHostServer  # noqa: E402

FIXTURE = str(H.FIXTURE_TITLE)


def http_json(url, method="GET", payload=None, timeout=10.0):
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    if payload is not None:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=timeout) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode("utf-8"))


def wait_until(predicate, timeout=15.0, interval=0.05, message="condition"):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        last = predicate()
        if last:
            return last
        time.sleep(interval)
    raise AssertionError(f"timed out waiting for {message}; last={last!r}")


class ServeModeTests(unittest.TestCase):
    def test_serve_starts_control_server_early_and_queues_until_login(self):
        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=False) as server:
            data_dir = tempfile.mkdtemp(prefix="m7a_cli_serve_")
            env = dict(os.environ)
            env.update({
                "M7A_DATA_DIR": data_dir,
                "M7A_HOST_URL": server.base_url,
                "M7A_HOST_TOKEN": DEFAULT_TOKEN,
                "M7A_CONTROL_PORT": "0",
                "M7A_ECHO_LOG": "0",
                "M7A_PRELOAD_OCR": "0",
            })
            for key in ("M7A_CONTROL_TOKEN", "M7A_SESSION_LAYOUT", "M7A_WORKSPACE", "M7A_REPO_DIR",
                        "M7A_PY_SITE", "M7A_FRAMES_DIR", "M7A_HOST_PORT"):
                env.pop(key, None)
            proc = subprocess.Popen(
                [sys.executable, str(H.RUN_CLOUD), "serve", "--control-port", "0"],
                cwd=str(H.WORKSPACE),
                env=env,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                line = proc.stdout.readline().strip()
                self.assertTrue(line.startswith("control_url: http://127.0.0.1:"),
                                f"expected control_url handshake, got {line!r}")
                base = line.split("control_url:", 1)[1].strip()
                # The control server must come up before the shared core finishes loading.
                code, status = http_json(base + "/status")
                self.assertEqual(code, 200)
                self.assertIn(status["state"], ("starting", "waiting_login"))
                self.assertFalse(status["ready"])
                wait_until(lambda: http_json(base + "/status")[1]["state"] == "waiting_login",
                           message="waiting_login")
                status = http_json(base + "/status")[1]
                self.assertFalse(status["ready"])
                self.assertTrue(status["can_start"])
                self.assertFalse(status["logged_in"])
                self.assertEqual(status["login"]["entry_state"], "login")
                self.assertEqual(status["login_state"], "logged_out")
                self.assertEqual(status["host"]["login_state"], "logged_out")
                self.assertIn("DAILY", status["supported_tasks"])
                self.assertEqual(status["control"]["url"], base)
                self.assertFalse(status["control"]["token_required"])

                code, body = http_json(base + "/start", "POST", {"task": "DAILY"})
                self.assertEqual(code, 200, body)
                self.assertTrue(body["accepted"])
                self.assertTrue(body["safe"])
                self.assertTrue(body["waiting_for_login"])
                time.sleep(0.6)
                status = http_json(base + "/status")[1]
                self.assertEqual(status["state"], "waiting_login")
                self.assertEqual(status["task"]["state"], "queued")
                self.assertEqual(status["task"]["task"], "DAILY")
                self.assertTrue(status["task"]["safe"])
                self.assertTrue(status["queued"])
                self.assertFalse(status["ready"])
                self.assertEqual(server.mock.click_enter_calls, 0)
                self.assertEqual(server.mock.bridge_calls, [])
                self.assertEqual(server.mock.evals, [])
                self.assertEqual(server.mock.capture_calls, 0)

                code, body = http_json(base + "/stop", "POST", {})
                self.assertEqual(code, 200, body)
                self.assertEqual(body["cancelled_pending"], "DAILY")
                wait_until(lambda: http_json(base + "/status")[1]["queued"] is False, message="queue cleared")
                status = http_json(base + "/status")[1]
                self.assertEqual(status["task"]["state"], "cancelled")
                self.assertEqual(status["state"], "waiting_login")
                self.assertEqual(server.mock.click_enter_calls, 0)

                code, body = http_json(base + "/start", "POST", {"task": "POWER", "safe": True,
                                                                 "settings": {"use_fuel": True}})
                self.assertEqual(code, 200, body)
                self.assertTrue(body["safe"])
                code, body = http_json(base + "/start", "POST", {"task": "DAILY"})
                self.assertEqual(code, 409)
                self.assertEqual(body["code"], "busy")
                code, body = http_json(base + "/stop", "POST", {})
                self.assertEqual(code, 200)
                self.assertEqual(body["cancelled_pending"], "POWER")
                self.assertEqual(server.mock.click_enter_calls, 0)
                self.assertEqual(server.mock.bridge_calls, [])
                self.assertEqual(server.mock.evals, [])
            finally:
                if proc.poll() is None:
                    proc.send_signal(signal.SIGTERM)
                    try:
                        proc.wait(timeout=8)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait(timeout=5)
                for stream in (proc.stdout, proc.stderr):
                    try:
                        stream.close()
                    except Exception:
                        pass


if __name__ == "__main__":
    unittest.main(verbosity=2)
