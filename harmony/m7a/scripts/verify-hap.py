#!/usr/bin/env python3
"""Sanity-check a built embed-probe HAP before installing it.

Checks, for every ELF under libs/arm64-v8a/ in the (signed) HAP:
  * every PT_LOAD segment satisfies p_offset % p_align == p_vaddr % p_align
    (hvigor's llvm-strip breaks this for OHOS wheel libs -> musl dlopen crash);
  * every DT_NEEDED is either shipped in the HAP lib dir or is a known system lib;
  * python-payload.zip exists and contains embed_bootstrap.py.

Usage: python3 scripts/verify-hap.py [path-to-hap]
"""

import os
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_HAP = os.path.join(ROOT, "entry", "build", "default", "outputs", "default",
                           "entry-default-signed.hap")
LLVM_READELF = os.environ.get(
    "LLVM_READELF",
    "/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default/openharmony/native/llvm/bin/llvm-readelf",
)
SYSTEM_LIBS = {
    "libc.so", "libm.so", "libdl.so", "libc++_shared.so", "libpython3.12.so.1.0",
    "libace_napi.z.so", "libhilog_ndk.z.so", "libnative_display_manager.so",
    "libpasteboard.so", "libpixelmap.so", "libudmf.so", "libz.so",
    "libhitrace_ndk.z.so", "libffrt.so", "libdeviceinfo_ndk.z.so",
    "libohhidebug.so", "libohbattery_info.so",
}


def load_congruence(blob):
    e_phoff = struct.unpack_from("<Q", blob, 0x20)[0]
    e_phentsize = struct.unpack_from("<H", blob, 0x36)[0]
    e_phnum = struct.unpack_from("<H", blob, 0x38)[0]
    bad = []
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        p_type, p_flags, p_offset, p_vaddr, p_paddr, p_filesz, p_memsz, p_align = struct.unpack_from(
            "<IIQQQQQQ", blob, off
        )
        if p_type == 1 and p_align > 1 and (p_offset % p_align) != (p_vaddr % p_align):
            bad.append((hex(p_offset), hex(p_vaddr), hex(p_align)))
    return bad


def main():
    hap = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_HAP
    if not os.path.isfile(hap):
        sys.exit("HAP not found: %s" % hap)
    tmp = tempfile.mkdtemp(prefix="embed-hap-verify-")
    names = []
    with zipfile.ZipFile(hap) as zf:
        names = zf.namelist()
        libs = [n for n in names if n.startswith("libs/arm64-v8a/") and ".so" in n]
        for n in libs:
            zf.extract(n, tmp)
        payload = [n for n in names if n.endswith("python-payload.zip")]
        if payload:
            zf.extract(payload[0], tmp)
    local = {os.path.basename(n) for n in libs}
    failures = []
    needed_all = {}
    for n in libs:
        path = os.path.join(tmp, n)
        with open(path, "rb") as fh:
            blob = fh.read()
        base = os.path.basename(n)
        bad = load_congruence(blob)
        if bad:
            failures.append("%s: broken PT_LOAD congruence %r" % (base, bad))
        out = subprocess.run([LLVM_READELF, "-d", path], capture_output=True, text=True).stdout
        needed = re.findall(r"Shared library: \[([^\]]+)\]", out)
        needed_all[base] = needed
        for dep in needed:
            if dep not in local and dep not in SYSTEM_LIBS:
                failures.append("%s: unresolved NEEDED %s" % (base, dep))
    for base, deps in needed_all.items():
        if base == "libentry.so":
            print("libentry.so NEEDED:", deps)
    if payload:
        with zipfile.ZipFile(os.path.join(tmp, payload[0])) as zf:
            if not any(n.endswith("embed_bootstrap.py") for n in zf.namelist()):
                failures.append("python-payload.zip: embed_bootstrap.py missing")
            print("python-payload.zip: %d entries, %.1f MB" % (
                len(zf.namelist()), os.path.getsize(os.path.join(tmp, payload[0])) / 1e6))
    else:
        failures.append("python-payload.zip missing from libs/arm64-v8a")
    print("libs checked: %d (HAP %.1f MB)" % (len(libs), os.path.getsize(hap) / 1e6))
    if failures:
        print("FAIL:")
        for f in failures:
            print("  - " + f)
        sys.exit(1)
    print("OK: LOAD congruence and NEEDED closure look good")


if __name__ == "__main__":
    main()
