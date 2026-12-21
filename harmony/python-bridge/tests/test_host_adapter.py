"""Host HTTP adapter tests against the in-process mock ArkWeb host."""
from __future__ import annotations

import json
import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.host_http import HostClient, HttpWebHost, summarize_host  # noqa: E402
from m7a_bridge.mock_host import DEFAULT_TOKEN, MockHostServer  # noqa: E402

FIXTURE = str(H.FIXTURE_TITLE)


class HostAdapterTests(unittest.TestCase):
    phase = "login"

    def setUp(self):
        self.server = MockHostServer(phase=self.phase, fixture=FIXTURE, auto_start=False)
        self.server.start()
        self.addCleanup(self.server.stop)
        self.mock = self.server.mock
        self.client = HostClient(self.server.base_url, DEFAULT_TOKEN)
        self.host = HttpWebHost(self.client)

    def test_auth_required_on_every_endpoint(self):
        bad = HostClient(self.server.base_url, "not-the-token")
        status = bad.status()
        self.assertFalse(status["ok"])
        self.assertEqual(status["code"], "host_unauthorized")
        probe = bad.probe()
        self.assertFalse(probe["ok"])
        self.assertEqual(probe["code"], "host_unauthorized")
        self.assertTrue(self.client.status()["ok"])

    def test_probe_envelope_unwrap_and_login_summary(self):
        probe = self.client.probe()
        self.assertTrue(probe["ok"])
        self.assertIn("probe", probe)  # host envelope nests the raw bridge probe
        raw = self.host.probePage(2000)
        parsed = json.loads(raw)
        self.assertTrue(parsed["ok"])
        self.assertEqual(parsed["entryState"], "login")
        self.assertFalse(parsed["loggedIn"])
        self.assertNotIn("probe", parsed)  # unwrapped for the shared controller

        summary = summarize_host(self.client.status(), None, parsed)
        self.assertEqual(summary["login_state"], "logged_out")
        self.assertFalse(summary["ready"])
        self.assertTrue(summary["status_ok"])
        self.assertTrue(summary["probe_ok"])

        self.mock.set_phase("lobby")
        raw, err = self.client.raw_probe(2000)
        self.assertIsNone(err)
        summary = summarize_host(self.client.status(), None, raw)
        self.assertEqual(summary["login_state"], "logged_in")
        self.assertTrue(summary["ready"])
        self.assertEqual(summary["entry_state"], "signed_in_lobby")
        self.assertEqual(summary["wallet"]["freeMin"], 600)

    def test_host_state_fields(self):
        state = json.loads(self.host.getHostState())
        self.assertTrue(state["ok"])
        self.assertTrue(state["renderAlive"])
        self.assertTrue(state["bridgeReady"])
        self.assertEqual(state["networkType"], "unknown")
        self.assertEqual(state["viewportMode"], "game_1080")

    def test_ensure_page_ready_reuses_or_navigates(self):
        before = len(self.mock.requests)
        result = json.loads(self.host.ensurePageReady("https://sr.mihoyo.com/cloud/", "game_1080", 5000))
        self.assertTrue(result["ok"])
        self.assertTrue(result["reused"])
        new_requests = self.mock.requests[before:]
        self.assertFalse(any(r["path"] == "/navigate" for r in new_requests))

        # Simulate the host having lost its bridge (e.g. after /reset reload:false).
        self.client.reset(reload_page=False)
        self.assertFalse(self.client.probe()["ok"])
        result = json.loads(self.host.ensurePageReady("https://sr.mihoyo.com/cloud/", "game_1080", 8000))
        self.assertTrue(result["ok"], result)
        self.assertTrue(result.get("navigated"))
        self.assertEqual(self.mock.page_loads, 1)
        self.assertTrue(self.client.probe()["ok"])

    def test_ensure_page_ready_rejects_foreign_url(self):
        result = json.loads(self.host.ensurePageReady("https://example.com/", "game_1080", 2000))
        self.assertFalse(result["ok"])
        self.assertEqual(result["code"], "invalid_argument")

    def test_capture_errors_and_full_crop_frames(self):
        # No game video on the login/lobby page -> 409 webview_no_frame, no bytes.
        error_frame = self.host.captureFrame("auto", 92, 0, 0, 1, 1, True, 4000)
        self.assertFalse(error_frame.ok)
        self.assertEqual(error_frame.errorCode, "webview_no_frame")
        self.assertIsNone(error_frame.bytes)

        self.mock.set_phase("game_running")
        frame = self.host.captureFrame("auto", 92, 0, 0, 1, 1, True, 4000)
        self.assertTrue(frame.ok)
        self.assertEqual(frame.format, "jpeg")
        self.assertEqual((frame.width, frame.height), (1920, 1080))
        self.assertEqual((frame.sourceWidth, frame.sourceHeight), (1920, 1080))
        self.assertEqual(frame.frameSeq, 1)
        self.assertTrue(frame.bytes.startswith(b"\xff\xd8"))
        self.assertGreater(len(frame.bytes), 50_000)

        crop = self.host.captureFrame("auto", 92, 0.5, 0.5, 0.25, 0.25, True, 4000)
        self.assertTrue(crop.ok)
        self.assertEqual((crop.width, crop.height), (480, 270))
        self.assertEqual((crop.sourceWidth, crop.sourceHeight), (1920, 1080))
        capture_requests = [r for r in self.mock.requests if r["path"] == "/capture"]
        last = capture_requests[-1]["body"]
        self.assertEqual(last["format"], "jpeg")  # "auto" is mapped to jpeg for this host
        self.assertAlmostEqual(last["quality"], 0.92, places=3)
        self.assertEqual(last["crop"], [0.5, 0.5, 0.25, 0.25])

    def test_eval_and_bridge_error_normalization(self):
        # A bridge-level error in /eval is returned as a value the controller understands.
        ok = self.client.eval("window.m7cloud.clickEnter({signedInLobbyOnly:true})")
        self.assertTrue(ok["ok"])
        self.assertFalse(ok["value"]["ok"])
        self.assertEqual(ok["value"]["code"], "webview_not_logged_in")
        self.assertEqual(self.mock.click_enter_calls, 0)

        bad = self.host.sendMouse("bogus", 1, 1, 1, 1, 0, 0.0, "dom", 1000)
        self.assertFalse(json.loads(bad)["ok"])
        self.assertEqual(json.loads(bad)["code"], "invalid_argument")

    def test_input_dispatch_maps_to_bridge_calls(self):
        started = time.monotonic()
        result = json.loads(self.host.sendKey("esc", "tap", 60, "native", 3000))
        self.assertTrue(result["ok"])
        self.assertGreaterEqual(time.monotonic() - started, 0.05)
        self.assertEqual(self.mock.key_events, [["esc", True], ["esc", False]])

        self.assertTrue(json.loads(self.host.sendKey("shiftleft", "down", 0, "native", 3000))["ok"])
        self.assertTrue(json.loads(self.host.sendMouse("click", 960, 540, 960, 540, 0, 0.0, "dom", 3000))["ok"])
        click_call = self.mock.mouse_events[-1]
        self.assertEqual(click_call[0], "click")
        self.assertEqual((click_call[1], click_call[2]), (960.0, 540.0))
        self.assertTrue(click_call[3]["shiftKey"])
        self.assertTrue(json.loads(self.host.sendKey("shiftleft", "up", 0, "native", 3000))["ok"])
        self.assertTrue(json.loads(self.host.sendMouse("click", 1, 2, 1, 2, 0, 0.0, "dom", 3000))["ok"])
        self.assertFalse(self.mock.mouse_events[-1][3]["shiftKey"])

        self.assertTrue(json.loads(self.host.sendMouse("wheel", 960, 540, 960, 540, 0, -10.0, "dom", 3000))["ok"])
        wheel_call = self.mock.mouse_events[-1]
        self.assertEqual(wheel_call[0], "wheel")
        self.assertEqual(wheel_call[3]["deltaY"], -10.0)

        started = time.monotonic()
        self.assertTrue(json.loads(self.host.sendMouse("drag", 100, 100, 400, 400, 120, 0.0, "dom", 3000))["ok"])
        self.assertGreaterEqual(time.monotonic() - started, 0.10)
        drag_call = self.mock.mouse_events[-1]
        self.assertEqual(drag_call[0], "drag")
        self.assertEqual(drag_call[3]["endX"], 400.0)
        self.assertEqual(drag_call[3]["endY"], 400.0)

        self.assertTrue(json.loads(self.host.sendRelativeMove(12.5, -3.25, 3000))["ok"])
        self.assertEqual(self.mock.relative_events[-1], [12.5, -3.25])
        self.assertTrue(json.loads(self.host.releaseAllInputs())["ok"])
        self.assertTrue(json.loads(self.host.setClipboard("redeem-code"))["ok"])
        self.assertIn("releaseAll", self.mock.bridge_methods())
        self.assertIn("setClipboard", self.mock.bridge_methods())

    def test_exit_from_queue_leaves_queue_and_from_game_stops_stream(self):
        self.mock.set_phase("queue")
        result = json.loads(self.host.exitCloudGame(2500))
        self.assertTrue(result["ok"])
        self.assertTrue(result["disconnected"])
        self.assertTrue(result.get("leftQueue"))
        self.assertEqual(self.mock.leave_queue_calls, 1)
        self.assertEqual(self.mock.stop_game_calls, 0)
        self.assertEqual(self.mock.phase, "lobby")

        self.mock.set_phase("game_running")
        result = json.loads(self.host.exitCloudGame(2500))
        self.assertTrue(result["ok"])
        self.assertTrue(result["disconnected"])
        self.assertEqual(self.mock.stop_game_calls, 1)
        self.assertEqual(self.mock.phase, "lobby")

        # At login/lobby nothing consumes cloud time: reset but never click start.
        self.mock.set_phase("login")
        result = json.loads(self.host.exitCloudGame(1500))
        self.assertTrue(result["ok"])
        self.assertEqual(self.mock.stop_game_calls, 1)
        self.assertEqual(self.mock.click_enter_calls, 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
