"""Stage imports: import the heavy stack one module at a time and time it."""
import importlib
import os
import sys
import time

import embed_bootstrap

fd = os.environ["PYEMBED_FILES_DIR"]
mods = [
    "numpy",
    "PIL.Image",
    "cv2",
    "onnxruntime",
    "shapely",
    "pyclipper",
    "yaml",
    "ruamel.yaml",
    "requests",
    "websocket",
    "rapidocr",
]
lines = ["py-imports start python=%s platform=%s" % (sys.version.split()[0], sys.platform)]
failed = []
for name in mods:
    t0 = time.time()
    try:
        mod = importlib.import_module(name)
        dt = (time.time() - t0) * 1000
        ver = getattr(mod, "__version__", "")
        file = getattr(mod, "__file__", "")
        line = "OK   %-12s %8.0f ms version=%s file=%s" % (name, dt, ver, file)
        print(line, flush=True)
        lines.append(line)
    except BaseException as exc:
        dt = (time.time() - t0) * 1000
        line = "FAIL %-12s %8.0f ms %s: %s" % (name, dt, type(exc).__name__, exc)
        print(line, flush=True)
        lines.append(line)
        failed.append(name)
        import traceback

        traceback.print_exc()
    embed_bootstrap.set_status("running", "imported %s" % name, imported=name)

try:
    with open("/proc/self/status", encoding="utf-8") as fh:
        for raw in fh:
            if raw.startswith(("VmRSS:", "VmHWM:")):
                lines.append(raw.strip())
except OSError:
    pass

out = os.path.join(fd, "py-imports.txt")
with open(out, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
print("[imports] failures=%r wrote %s" % (failed, out), flush=True)
if failed:
    raise SystemExit(1)
