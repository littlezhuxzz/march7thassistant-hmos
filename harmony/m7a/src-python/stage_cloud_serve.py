"""Start harmony/python-bridge/run_cloud.py serve inside the embedded runtime.

Dev hook for a payload built with an `EMBED_EXTRA_DIR` overlay that provides
`workspace/repo` and `workspace/harmony/python-bridge` (extracted to
<filesDir>/python/workspace).  All M7A_* values can be overridden by the envJson
passed from ArkTS; the defaults below are the host-lab dev settings.
"""
import os
import runpy
import sys

import embed_bootstrap

files_dir = os.environ["PYEMBED_FILES_DIR"]
# Accept the layouts used by embed-probe ("python/workspace") and by the
# host-lab integration overlay ("python/app" for runtime-extra/app/...).
candidates = [
    os.environ.get("M7A_WORKSPACE", ""),
    os.path.join(files_dir, "python", "workspace"),
    os.path.join(files_dir, "python", "app"),
]
workspace = ""
for candidate in candidates:
    if candidate and os.path.isfile(os.path.join(candidate, "harmony", "python-bridge", "run_cloud.py")):
        workspace = candidate
        break
if not workspace:
    raise SystemExit("no workspace with harmony/python-bridge/run_cloud.py under %r" % (candidates,))
os.environ.setdefault("M7A_WORKSPACE", workspace)
os.environ.setdefault("M7A_DATA_DIR", os.path.join(files_dir, "data"))
os.environ.setdefault("M7A_HOST_URL", "http://127.0.0.1:17891")
os.environ.setdefault("M7A_HOST_TOKEN", "m7a-hostlab-dev-token-20261220")
os.environ.setdefault("M7A_CONTROL_PORT", "17892")
os.environ.setdefault("M7A_LIGHT_GAME", "1")
os.environ.setdefault("M7A_ECHO_LOG", "0")
os.environ.setdefault("M7A_PRELOAD_OCR", "1")

run_cloud = os.path.join(workspace, "harmony", "python-bridge", "run_cloud.py")
if not os.path.isfile(run_cloud):
    raise SystemExit(
        "run_cloud.py not found: %s (build the payload with EMBED_EXTRA_DIR pointing at a "
        "staged workspace/)" % run_cloud)
os.makedirs(os.environ["M7A_DATA_DIR"], exist_ok=True)
print("[serve] workspace=%s data=%s" % (workspace, os.environ["M7A_DATA_DIR"]), flush=True)
sys.argv = [run_cloud, "serve"]
runpy.run_path(run_cloud, run_name="__main__")
