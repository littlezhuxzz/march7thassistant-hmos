"""Stage proof: write filesDir/py-proof.txt and report runtime facts."""
import json
import os
import platform
import sys
import threading
import time

import embed_bootstrap

fd = os.environ["PYEMBED_FILES_DIR"]
app_dir = os.path.dirname(os.path.abspath(__file__))
lines = [
    "py-proof OK",
    "timestamp: " + time.strftime("%Y-%m-%d %H:%M:%S"),
    "python: " + sys.version.replace("\n", " "),
    "executable: " + str(sys.executable),
    "prefix: " + str(sys.prefix),
    "platform: " + str(sys.platform) + " " + platform.machine(),
    "cwd: " + os.getcwd(),
    "pid: " + str(os.getpid()),
    "thread: " + threading.current_thread().name,
    "app_dir: " + app_dir,
    "libdir: " + os.environ.get("PYEMBED_LIBDIR", ""),
    "files_dir: " + fd,
    "sys.path:",
]
for entry in sys.path:
    lines.append("  " + str(entry))
lines.append("env M7A_*:")
for key in sorted(os.environ):
    if key.startswith("M7A_") or key.startswith("PYEMBED_"):
        lines.append("  %s=%s" % (key, os.environ[key]))
lines.append("meta_path: " + repr(sys.meta_path))

out = os.path.join(fd, "py-proof.txt")
with open(out, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
for line in lines:
    print(line, flush=True)

import embed_bootstrap as _eb

_eb.set_status("running", "proof file written", output=out)
print("[proof] wrote " + out, flush=True)
