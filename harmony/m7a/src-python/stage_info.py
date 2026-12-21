"""Stage info: filesystem / runtime diagnostics useful while porting."""
import json
import os
import shutil
import sys
import time

import embed_bootstrap

fd = os.environ["PYEMBED_FILES_DIR"]
libdir = os.environ.get("PYEMBED_LIBDIR", "")
lines = [
    "py-info",
    "python=%s" % sys.version.replace("\n", " "),
    "prefix=%s" % sys.prefix,
    "sys.path=%r" % (sys.path,),
    "libdir=%s" % libdir,
]
try:
    st = os.statvfs(fd)
    lines.append("free bytes at filesDir: %d" % (st.f_bavail * st.f_frsize))
except OSError as exc:
    lines.append("statvfs failed: %s" % exc)
for folder in (fd, os.path.join(fd, "python")):
    try:
        lines.append("%s entries: %r" % (folder, sorted(os.listdir(folder))[:40]))
    except OSError as exc:
        lines.append("%s listdir failed: %s" % (folder, exc))
try:
    lines.append("libdir entries=%d, e.g. %r" % (len(os.listdir(libdir)), sorted(os.listdir(libdir))[:20]))
except OSError as exc:
    lines.append("libdir listdir failed: %s" % exc)
try:
    import numpy
    import ctypes

    lines.append("numpy=%s ctypes=%s" % (numpy.__version__, ctypes.__file__))
except Exception as exc:
    lines.append("numpy/ctypes failed: %r" % (exc,))
# fingerprint the runtime files we ship so we know exactly what ran on device
for rel in ("py-proof.txt", "py-imports.txt", "py-ocr.txt", "py-status.json"):
    p = os.path.join(fd, rel)
    try:
        lines.append("%s %d bytes" % (p, os.path.getsize(p)))
    except OSError:
        pass
out = os.path.join(fd, "py-info.txt")
with open(out, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
for line in lines:
    print(line, flush=True)
embed_bootstrap.set_status("running", "info written", output=out)
