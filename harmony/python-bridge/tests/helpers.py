"""Shared bootstrap for the python-bridge tests.

Imports are ordered so the harmonybrew CPython 3.12 interpreter sees the cp312
OHOS wheel tree (PIL/numpy/cv2/onnxruntime/rapidocr) and the sandbox data dir
before anything imports ``module.config``.
"""
from __future__ import annotations

import atexit
import shutil
import sys
import tempfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
BRIDGE_DIR = TESTS_DIR.parent
WORKSPACE = BRIDGE_DIR.parents[1]
SITE_PACKAGES = WORKSPACE / "poc" / "runtime" / "py312" / "site"
REPO = WORKSPACE / "repo"
RUN_CLOUD = BRIDGE_DIR / "run_cloud.py"
FIXTURE_TITLE = WORKSPACE / "poc" / "login-session" / "game-real-frame.jpg"
FIXTURE_INGAME = WORKSPACE / "poc" / "login-session" / "ingame-frame.jpg"
OCR_SAMPLE = WORKSPACE / "poc" / "runtime" / "ocr-small.png"

for _path in (str(BRIDGE_DIR), str(SITE_PACKAGES)):
    if _path not in sys.path:
        sys.path.insert(0, _path)

from m7a_bridge import bootstrap  # noqa: E402

STATE_DIR = Path(tempfile.mkdtemp(prefix="m7a_bridge_tests_"))
PATHS = bootstrap.prepare_runtime(STATE_DIR)
atexit.register(shutil.rmtree, STATE_DIR, ignore_errors=True)

_CORE = None


def core():
    """Load the shared core once (config/logger/OCR/game packages)."""
    global _CORE
    if _CORE is None:
        _CORE = bootstrap.load_core(PATHS)
        _CORE.apply_cloud_defaults()
    return _CORE


def ensure_ocr():
    loaded = core()
    if getattr(loaded.ocr, "ocr", None) is None:
        loaded.preload_ocr()
    return loaded


def make_controller(service_core, mock_server, *, default_token="m7a-hostlab-dev-token-20261220"):
    """Build a real AndroidWebCloudController wired to a mock host with fast timings."""
    from m7a_bridge.bridge import TaskBridge
    from m7a_bridge.host_http import HostClient, HttpWebHost
    from m7a_bridge.state import ControlState

    controller = service_core.controller_cls(cfg=service_core.cfg, logger=service_core.log)
    for key, value in {
        "_poll_interval_s": 0.03,
        "_queue_poll_interval_s": 0.03,
        "_first_frame_timeout_s": 5.0,
        "_login_hydrate_wait_s": 0.1,
        "_entry_ready_timeout_s": 4.0,
        "_interruption_check_interval_s": 999.0,
        "_ensure_page_timeout_ms": 5000,
    }.items():
        setattr(controller, key, value)
    bridge = TaskBridge(ControlState())
    bridge.reset_for_run()
    host = HttpWebHost(HostClient(mock_server.base_url, default_token))
    controller.attach_web_host(host, bridge)
    return controller, bridge, host
