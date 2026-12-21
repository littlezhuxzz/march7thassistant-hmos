"""Stage bridge: check the packages the host-lab bridge needs inside the HAP."""
import os
import sys
import time
import traceback

import embed_bootstrap

fd = os.environ["PYEMBED_FILES_DIR"]
lines = ["stage_bridge python=%s platform=%s" % (sys.version.split()[0], sys.platform)]


def probe(label, fn):
    t0 = time.time()
    try:
        value = fn()
        line = "OK   %-24s %7.0f ms %s" % (label, (time.time() - t0) * 1000, value)
    except BaseException as exc:
        line = "FAIL %-24s %s: %s" % (label, type(exc).__name__, exc)
        traceback.print_exc()
    print(line, flush=True)
    lines.append(line)


def _psutil():
    import psutil

    info = "version=%s backend=%s cpu_count=%s rss=%s" % (
        psutil.__version__,
        psutil._psplatform.__name__ if hasattr(psutil, "_psplatform") else "?",
        psutil.cpu_count(),
        psutil.Process().memory_info().rss,
    )
    return info


def _selenium():
    import selenium
    from selenium import webdriver

    return "version=%s webdriver=%s" % (
        getattr(selenium, "__version__", "?"), getattr(webdriver, "__name__", "?"))


def _bridge_pkg():
    ws = os.environ.get("M7A_WORKSPACE", "")
    if not ws:
        return "M7A_WORKSPACE not set"
    run_cloud = os.path.join(ws, "harmony", "python-bridge", "run_cloud.py")
    if not os.path.isfile(run_cloud):
        return "missing " + run_cloud
    sys.path.insert(0, os.path.dirname(run_cloud))
    import m7a_bridge
    import m7a_bridge.bootstrap as b

    paths = b.default_paths()
    return "m7a_bridge=%s workspace=%s repo=%s repo_ok=%s task_ok=%s" % (
        getattr(m7a_bridge, "__version__", "?"),
        paths.workspace,
        paths.repo,
        (paths.repo / "assets" / "config" / "version.txt").is_file(),
        paths.android_task_path.is_file(),
    )


probe("psutil", _psutil)
probe("selenium", _selenium)
probe("m7a_bridge.bootstrap", _bridge_pkg)

for key in sorted(os.environ):
    if key.startswith("M7A_") or key.startswith("PYEMBED_"):
        lines.append("%s=%s" % (key, os.environ[key]))
lines.append("sys.path=%r" % (sys.path,))
out = os.path.join(fd, "py-bridge.txt")
with open(out, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
print("[bridge] wrote " + out, flush=True)
