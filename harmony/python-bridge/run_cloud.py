#!/usr/bin/env python3
"""March7thAssistant cloud-game controller entry for HarmonyOS host-side Python 3.12.

Run with the harmonybrew CPython 3.12 interpreter, e.g.:

    /storage/Users/currentUser/.harmonybrew/opt/python@3.12/bin/python3.12 \
        harmony/python-bridge/run_cloud.py serve

Configuration comes from environment variables / arguments; see README.md.
"""
from __future__ import annotations

import sys
from pathlib import Path

_HERE = Path(__file__).resolve().parent
if str(_HERE) not in sys.path:
    sys.path.insert(0, str(_HERE))

# The harmonybrew CPython 3.12 build does not have numpy/Pillow/cv2 in its own
# site-packages; they live in the extracted OHOS wheel tree. Add it before
# importing anything that touches PIL (bootstrap itself is stdlib-only).
from m7a_bridge.bootstrap import default_paths  # noqa: E402

_site = default_paths().site_packages
if _site.is_dir() and str(_site) not in sys.path:
    sys.path.insert(0, str(_site))

from m7a_bridge.cli import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main())
