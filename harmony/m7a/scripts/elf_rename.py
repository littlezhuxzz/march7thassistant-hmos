#!/usr/bin/env python3
"""Give every bundled shared library a private SONAME / file name.

OHOS already has system libraries with names like libz.so.1, libssl.so.3,
libjpeg.so.62, ... loaded into every app process.  When our HAP's own copy has
the same SONAME, the loader reuses the *system* copy; if that copy's symbol
versions do not match the symbols our Python extensions were linked against,
the OHOS musl loader segfaults while resolving relocations (find_sym2).
Observed with zlib: `import zlib` crashed the HAP until libz.so.1 was given a
private name.

Rule: every bundled shared library (ELF with no NEEDED libpython) whose name
starts with "lib" is renamed to "p9" + name[3:] (one byte shorter, so the
DT_NEEDED/DT_SONAME strings can be patched in place in .dynstr).  Python
extension modules keep their file names (the meta-path finder imports them by
module name) but their DT_NEEDED entries are patched as well.
"""

import os
import struct
import sys

ELF_MAGIC = b"\x7fELF"


def _sections(blob):
    if blob[:4] != ELF_MAGIC or blob[4] != 2 or blob[5] != 1:
        raise ValueError("not a little-endian ELF64")
    e_shoff = struct.unpack_from("<Q", blob, 0x28)[0]
    e_shentsize = struct.unpack_from("<H", blob, 0x3A)[0]
    e_shnum = struct.unpack_from("<H", blob, 0x3C)[0]
    e_shstrndx = struct.unpack_from("<H", blob, 0x3E)[0]
    shs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        name, stype, flags, addr, offset, size, link, info, align, entsize = struct.unpack_from(
            "<IIQQQQIIQQ", blob, off
        )
        shs.append({"name_off": name, "type": stype, "offset": offset, "size": size,
                    "link": link, "entsize": entsize})
    shstr = shs[e_shstrndx]
    shstrtab = blob[shstr["offset"]: shstr["offset"] + shstr["size"]]

    def name_of(sh):
        start = sh["name_off"]
        end = shstrtab.index(b"\0", start)
        return shstrtab[start:end].decode()

    for sh in shs:
        sh["name"] = name_of(sh)
    return shs


def _dyninfo(blob):
    shs = _sections(blob)
    dyn = next((s for s in shs if s["name"] == ".dynamic"), None)
    dynstr = next((s for s in shs if s["name"] == ".dynstr"), None)
    if dyn is None or dynstr is None:
        return None
    dstr = blob[dynstr["offset"]: dynstr["offset"] + dynstr["size"]]
    needed = []
    soname = None
    runpath_entries = []
    for i in range(0, dyn["size"], 16):
        tag, val = struct.unpack_from("<qQ", blob, dyn["offset"] + i)
        if tag == 0:
            break
        if tag == 1:
            end = dstr.index(b"\0", val)
            needed.append((val, dstr[val:end].decode()))
        elif tag == 14:
            end = dstr.index(b"\0", val)
            soname = (val, dstr[val:end].decode())
        elif tag in (15, 29):  # DT_RPATH / DT_RUNPATH
            runpath_entries.append(dyn["offset"] + i)
    return {"dynstr_off": dynstr["offset"], "needed": needed, "soname": soname,
            "runpath_entries": runpath_entries, "dynstr0": dstr[:1]}


def _patch_string(blob, dynstr_off, off, old, new):
    if len(new) > len(old):
        raise ValueError("replacement longer than original: %r -> %r" % (old, new))
    start = dynstr_off + off
    assert blob[start:start + len(old)] == old.encode(), (old, blob[start:start + len(old)])
    blob[start:start + len(old)] = new.encode() + b"\0" * (len(old) - len(new))


def rename_bundled_libs(libs_dir):
    files = sorted(f for f in os.listdir(libs_dir) if ".so" in f)
    infos = {}
    blobs = {}
    for name in files:
        path = os.path.join(libs_dir, name)
        with open(path, "rb") as fh:
            data = fh.read()
        if data[:4] != ELF_MAGIC:
            continue
        blobs[name] = bytearray(data)
        infos[name] = _dyninfo(data)

    # classify: extension modules depend on libpython (and keep their filename)
    ext = set()
    for name, info in infos.items():
        # Wheel extensions link libpython explicitly; CPython's own lib-dynload
        # modules are recognised by the cpython-312 ABI tag (they resolve Python
        # symbols through the global scope instead).
        if ".cpython-" in name or ".abi3.so" in name:
            ext.add(name)
        elif info and any(dep == "libpython3.12.so.1.0" for _off, dep in info["needed"]):
            ext.add(name)

    mapping = {}
    for name in files:
        if name in blobs and name not in ext and name != "libpython3.12.so.1.0":
            if not name.startswith("lib"):
                print("[rename] WARN: bundled shared lib without lib prefix, keeping name: %s" % name)
                continue
            mapping[name] = "p9" + name[3:]

    # rewrite DT_NEEDED of every ELF (extensions, shared libs, libpython)
    for name in files:
        if name not in blobs:
            continue
        blob = blobs[name]
        info = infos[name]
        if not info:
            continue
        changed = False
        for off, dep in info["needed"]:
            new = mapping.get(dep)
            if new:
                _patch_string(blob, info["dynstr_off"], off, dep, new)
                changed = True
        # Neutralize DT_RPATH/DT_RUNPATH: the HAP lib dir is flat and is searched
        # by the linker anyway; $ORIGIN paths (common in OHOS wheels) are useless
        # there and were observed to make the in-app loader crash on dlopen.
        for entry_off in info["runpath_entries"]:
            if info["dynstr0"] == b"\0":
                struct.pack_into("<Q", blob, entry_off + 8, 0)
                changed = True
        if name in mapping and info["soname"]:
            off, son = info["soname"]
            new_soname = mapping.get(son)
            if new_soname is None and son.startswith("lib"):
                new_soname = "p9" + son[3:]
            if new_soname:
                _patch_string(blob, info["dynstr_off"], off, son, new_soname)
                changed = True
        if changed:
            with open(os.path.join(libs_dir, name), "wb") as fh:
                fh.write(blob)

    for old, new in mapping.items():
        old_path = os.path.join(libs_dir, old)
        new_path = os.path.join(libs_dir, new)
        if os.path.exists(new_path):
            raise SystemExit("target name collision: %s" % new_path)
        os.replace(old_path, new_path)

    print("[rename] renamed %d shared libs (%d extension modules untouched)" % (len(mapping), len(ext)))
    return mapping


if __name__ == "__main__":
    target = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "entry", "libs", "arm64-v8a")
    rename_bundled_libs(target)
