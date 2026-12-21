"""Subprocess CLI tests against the mock host: wait-login, login gate, exit codes."""
from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.mock_host import DEFAULT_TOKEN, MockHostServer  # noqa: E402

FIXTURE = str(H.FIXTURE_TITLE)


def _env(server_url, data_dir):
    env = dict(os.environ)
    env.update({
        "M7A_DATA_DIR": str(data_dir),
        "M7A_HOST_URL": server_url,
        "M7A_HOST_TOKEN": DEFAULT_TOKEN,
        "M7A_ECHO_LOG": "0",
        "M7A_PRELOAD_OCR": "0",
    })
    for key in ("M7A_CONTROL_PORT", "M7A_CONTROL_TOKEN", "M7A_SESSION_LAYOUT", "M7A_WORKSPACE",
                "M7A_REPO_DIR", "M7A_PY_SITE", "M7A_FRAMES_DIR", "M7A_HOST_PORT"):
        env.pop(key, None)
    return env


def _command(*args):
    return [sys.executable, str(H.RUN_CLOUD), *args]


class CliLoginGateTests(unittest.TestCase):
    def test_wait_login_waits_for_user_and_never_clicks(self):
        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=False) as server:
            data_dir = tempfile.mkdtemp(prefix="m7a_cli_wait_")
            proc = subprocess.Popen(
                _command("wait-login", "--timeout", "60"),
                cwd=str(H.WORKSPACE),
                env=_env(server.base_url, data_dir),
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
            )
            try:
                time.sleep(3.5)
                alive = proc.poll() is None
                if not alive:
                    out, err = proc.communicate(timeout=5)
                    self.fail(f"wait-login exited before the user logged in: rc={proc.returncode}\nstdout={out}\nstderr={err}")
                self.assertTrue(alive)
                self.assertEqual(server.mock.click_enter_calls, 0)
                paths = [r["path"] for r in server.mock.requests]
                self.assertNotIn("/eval", paths)
                self.assertNotIn("/bridge", paths)
                self.assertNotIn("/capture", paths)
                # Simulate the user logging in on the device.
                server.mock.set_phase("lobby")
                out, err = proc.communicate(timeout=40)
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait(timeout=5)
            self.assertEqual(proc.returncode, 0, f"stderr={err[-3000:]}")
            data = json.loads(out)
            self.assertTrue(data["ok"])
            self.assertTrue(data["ready"])
            self.assertEqual(data["summary"]["login_state"], "logged_in")
            self.assertEqual(data["summary"]["entry_state"], "signed_in_lobby")
            self.assertEqual(data["status"]["login"]["logged_in"], True)
            # Python waited for the human login; it never clicked 点击进入/开始游戏 or sent input.
            self.assertEqual(server.mock.click_enter_calls, 0)
            self.assertEqual(server.mock.bridge_calls, [])
            self.assertEqual(server.mock.capture_calls, 0)
            paths = [r["path"] for r in server.mock.requests]
            self.assertNotIn("/eval", paths)
            self.assertNotIn("/bridge", paths)
            self.assertNotIn("/capture", paths)

    def test_run_without_login_fails_fast_and_never_clicks(self):
        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=False) as server:
            data_dir = tempfile.mkdtemp(prefix="m7a_cli_nologin_")
            result = subprocess.run(
                _command("run", "DAILY", "--no-wait-login", "--safe"),
                cwd=str(H.WORKSPACE),
                env=_env(server.base_url, data_dir),
                capture_output=True,
                text=True,
                timeout=90,
            )
            self.assertEqual(result.returncode, 4, f"stdout={result.stdout}\nstderr={result.stderr[-3000:]}")
            data = json.loads(result.stdout)
            self.assertFalse(data["ok"])
            self.assertEqual(data["code"], "login_required")
            self.assertEqual(server.mock.click_enter_calls, 0)
            self.assertEqual(server.mock.bridge_calls, [])
            self.assertEqual(server.mock.capture_calls, 0)
            self.assertEqual(server.mock.evals, [])
            paths = [r["path"] for r in server.mock.requests]
            self.assertNotIn("/eval", paths)
            self.assertNotIn("/bridge", paths)
            self.assertNotIn("/capture", paths)

    def test_run_login_timeout_returns_4_without_clicking(self):
        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=False) as server:
            data_dir = tempfile.mkdtemp(prefix="m7a_cli_timeout_")
            result = subprocess.run(
                _command("run", "DAILY", "--login-timeout", "1.5", "--safe"),
                cwd=str(H.WORKSPACE),
                env=_env(server.base_url, data_dir),
                capture_output=True,
                text=True,
                timeout=90,
            )
            self.assertEqual(result.returncode, 4, f"stdout={result.stdout}\nstderr={result.stderr[-3000:]}")
            data = json.loads(result.stdout)
            self.assertFalse(data["ok"])
            self.assertEqual(data["code"], "login_timeout")
            self.assertEqual(server.mock.click_enter_calls, 0)
            self.assertEqual(server.mock.bridge_calls, [])
            self.assertEqual(server.mock.capture_calls, 0)
            self.assertEqual(server.mock.evals, [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
