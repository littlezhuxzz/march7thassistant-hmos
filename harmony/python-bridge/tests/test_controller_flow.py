"""Real AndroidWebCloudController + HttpWebHost against the mock host: login gate and startup."""
from __future__ import annotations

import sys
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import helpers as H  # noqa: E402

from m7a_bridge.mock_host import MockHostServer  # noqa: E402

FIXTURE = str(H.FIXTURE_TITLE)


class ControllerFlowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.core = H.core()
        # Stop the desktop controller from starting anything; only our injected controller is used.

    def _controller(self, server):
        controller, bridge, host = H.make_controller(self.core, server)
        self.addCleanup(self._finished, controller)
        return controller, bridge, host

    @staticmethod
    def _finished(controller):
        try:
            controller.finish_run()
        except Exception:
            pass

    def test_logged_out_controller_never_clicks_or_sends_input(self):
        from module.game.cloud_errors import WebCloudError

        with MockHostServer(phase="login", fixture=FIXTURE, auto_start=False) as server:
            controller, bridge, host = self._controller(server)
            self.assertTrue(controller.start_game_process())
            with self.assertRaises(WebCloudError) as ctx:
                controller.enter_cloud_game()
            self.assertEqual(ctx.exception.code, "webview_not_logged_in")

            mock = server.mock
            self.assertEqual(mock.click_enter_calls, 0, "must not click 点击进入/开始游戏 before login")
            self.assertEqual(mock.bridge_methods(), [], "no bridge input at all before login")
            self.assertEqual(mock.capture_calls, 0)
            self.assertEqual(mock.evals, [], "must not run clickEnter / start scripts before login")
            self.assertEqual(mock.select_queue_calls, 0)
            self.assertIsNone(controller.capture_error_frame(), "must not capture a login page as an error frame")
            # finish_run must not try stopGame on a page that never started a stream.
            controller.finish_run()
            self.assertEqual(mock.stop_game_calls, 0)
            self.assertEqual(mock.phase, "login")
            self.assertEqual(mock.click_enter_calls, 0)

    def test_logged_in_lobby_enters_game_captures_frame_and_exits(self):
        with MockHostServer(phase="lobby", fixture=FIXTURE, auto_start=True, queue_probes=2, loading_probes=1) as server:
            controller, bridge, host = self._controller(server)
            self.assertTrue(controller.start_game_process())
            started = time.monotonic()
            self.assertTrue(controller.enter_cloud_game())
            self.assertLess(time.monotonic() - started, 10.0)
            mock = server.mock
            self.assertEqual(mock.phase, "game_running")
            self.assertEqual(mock.click_enter_calls, 1)
            self.assertGreaterEqual(mock.capture_calls, 1)
            self.assertEqual(mock.key_events, [])
            self.assertEqual(mock.mouse_events, [])
            self.assertTrue(any("clickEnter" in script for script in mock.evals))
            self.assertTrue(any("applyStreamSettings" in script for script in mock.evals))
            # Local storage injection happens before entering the lobby.
            self.assertTrue(any("clgm_web_app_settings_hkrpg_cn" in script for script in mock.evals))

            image, position, scale = controller.capture_frame()
            self.assertEqual(image.size, (1920, 1080))
            self.assertEqual(position[:2], (0, 0))
            self.assertEqual(scale, 1.0)
            self.assertGreater(controller.frame_sequence, 0)
            self.assertTrue(controller.is_in_game())

            self.assertTrue(controller.finish_run())
            self.assertEqual(mock.phase, "lobby")
            self.assertEqual(mock.stop_game_calls, 1)
            self.assertIn("stopGame", mock.bridge_methods())
            self.assertEqual(mock.key_events, [])
            self.assertEqual(mock.mouse_events, [])

    def test_capture_crop_geometry_matches_logical_1080p(self):
        with MockHostServer(phase="game_running", fixture=FIXTURE, auto_start=False) as server:
            controller, bridge, host = self._controller(server)
            image, position, scale = controller.capture_frame(crop=(0.25, 0.25, 0.5, 0.5))
            self.assertEqual(image.size, (960, 540))
            self.assertEqual(scale, 1.0)
            self.assertEqual(position, (480, 270, 960, 540))


if __name__ == "__main__":
    unittest.main(verbosity=2)
