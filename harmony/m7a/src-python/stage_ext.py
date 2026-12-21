"""Stage ext: test loading stdlib C extensions one by one (diagnostic)."""
import importlib
import os
import sys

import embed_bootstrap

mods = ["_bisect", "_heapq", "_json", "_struct", "_random", "zlib", "_bz2"]
lines = ["stage_ext python=%s" % sys.version.split()[0]]
for name in mods:
    print("[ext] importing %s ..." % name, flush=True)
    try:
        m = importlib.import_module(name)
        line = "OK   %s -> %s" % (name, getattr(m, "__file__", ""))
    except BaseException as exc:
        line = "FAIL %s %s: %s" % (name, type(exc).__name__, exc)
    print("[ext] " + line, flush=True)
    lines.append(line)
    embed_bootstrap.set_status("running", "ext: " + line, stage="ext")
out = os.path.join(os.environ["PYEMBED_FILES_DIR"], "py-ext.txt")
with open(out, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
print("[ext] wrote " + out, flush=True)
