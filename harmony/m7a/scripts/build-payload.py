#!/usr/bin/env python3
"""Assemble the embedded CPython 3.12 runtime for the embed-probe HAP.

Outputs (all inside the project):
  entry/libs/arm64-v8a/*.so*      native runtime: libpython, libintl, wheel
                                  extensions and every dependency, flattened
  entry/libs/arm64-v8a/python-payload.zip
                                  pure-Python stdlib/site + app scripts + OCR
                                  models, extracted to filesDir by ArkTS
  entry/src/main/ets/payloadmeta/PayloadMeta.ets   payload id constant
  payload/manifest.json           manifest + sizes

Run:  python3 scripts/build-payload.py
"""

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WORKSPACE = os.path.dirname(os.path.dirname(ROOT))
SITE = os.path.join(WORKSPACE, "poc", "runtime", "py312", "site")
SUPPLEMENT = os.path.join(WORKSPACE, "poc", "runtime", "site-ohos312")
SUPPLEMENT_NAMES = (
    "antlr4", "antlr4_python3_runtime-4.13.2.dist-info", "certifi",
    "certifi-2026.11.20.dist-info", "charset_normalizer",
    "charset_normalizer-3.4.9.dist-info", "idna", "idna-3.22.dist-info",
    "urllib3", "urllib3-2.8.1.dist-info",
)
STDLIB = os.environ.get(
    "PY312_STDLIB",
    "/storage/Users/currentUser/.harmonybrew/Cellar/python@3.12/3.12.16_2/lib/python3.12",
)
HB = os.environ.get("HARMONYBREW", "/storage/Users/currentUser/.harmonybrew")
HB_LIB = os.path.join(HB, "lib")
HB_OPENSSL3 = os.path.join(HB, "opt", "openssl@3", "lib")
PY_LIB = os.path.join(os.path.dirname(STDLIB), "libpython3.12.so.1.0")
LIBS = os.path.join(ROOT, "entry", "libs", "arm64-v8a")
PAYLOAD = os.path.join(ROOT, "payload")
PAYLOAD_ROOT = os.path.join(PAYLOAD, "python")  # zipped as the "python" tree
SRC_PY = os.path.join(ROOT, "src-python")
SLUG = os.environ.get("SKIP_NCNN", "1")

LLVM_READELF = os.environ.get(
    "LLVM_READELF",
    "/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default/openharmony/native/llvm/bin/llvm-readelf",
)

EXCLUDE_PKGS = ("ncnn", "ncnn.libs", "bin", "selenium")
EXCLUDE_DIST_PREFIXES = ("ncnn", "selenium")
SITE_EXCLUDE_SUBDIRS = (
    os.path.join("onnxruntime", "transformers"),
    os.path.join("onnxruntime", "quantization"),
    os.path.join("onnxruntime", "tools"),
    os.path.join("onnxruntime", "datasets"),
    os.path.join("onnxruntime", "backend"),
    os.path.join("numpy", "f2py"),
    os.path.join("numpy", "typing"),
    os.path.join("numpy", "testing"),
    os.path.join("rapidocr", "inference_engine", "openvino"),
    os.path.join("rapidocr", "inference_engine", "paddle"),
    os.path.join("rapidocr", "inference_engine", "pytorch"),
    os.path.join("rapidocr", "inference_engine", "tensorrt"),
    os.path.join("rapidocr", "inference_engine", "mnn"),
)
SITE_EXCLUDE_FILES = (
    # Byte-identical duplicates of *_infer.onnx (which android_task.py references).
    os.path.join("rapidocr", "models", "ch_PP-OCRv4_det_mobile.onnx"),
    os.path.join("rapidocr", "models", "ch_PP-OCRv4_rec_mobile.onnx"),
    os.path.join("rapidocr", "models", "ch_ppocr_mobile_v2.0_cls_mobile.onnx"),
    os.path.join("rapidocr", "models", "ppocrv5_dict.txt"),
    os.path.join("cv2", "LICENSE-3RD-PARTY.txt"),
)
EXTRA_EXCLUDE_SUBDIRS = (
    os.path.join("app", "repo", "assets", "touch_720"),
    os.path.join("app", "repo", "assets", "locales", "en_US"),
    os.path.join("app", "repo", "assets", "locales", "ja_JP"),
    os.path.join("app", "repo", "assets", "locales", "ko_KR"),
    os.path.join("app", "repo", "assets", "locales", "zh_TW"),
)
TEST_SO_NAMES = {
    "_ctypes_test.cpython-312-aarch64-linux-musl.so",
    "_multiarray_tests.so",
    "_operand_flag_tests.so",
    "_rational_tests.so",
    "_struct_ufunc_tests.so",
    "_testbuffer.cpython-312-aarch64-linux-musl.so",
    "_testcapi.cpython-312-aarch64-linux-musl.so",
    "_testclinic.cpython-312-aarch64-linux-musl.so",
    "_testimportmultiple.cpython-312-aarch64-linux-musl.so",
    "_testinternalcapi.cpython-312-aarch64-linux-musl.so",
    "_testmultiphase.cpython-312-aarch64-linux-musl.so",
    "_testsinglephase.cpython-312-aarch64-linux-musl.so",
    "_umath_tests.so",
    "_xxtestfuzz.cpython-312-aarch64-linux-musl.so",
}
STDLIB_EXCLUDE_DIRS = (
    "test", "config-3.12-aarch64-linux-musl", "site-packages", "lib-dynload",
    "__pycache__", "idlelib", "ensurepip", "lib2to3", "tkinter", "turtledemo",
    "unittest", "pydoc_data", "venv", "__phello__",
)
STDLIB_EXCLUDE_FILES = ("EXTERNALLY-MANAGED", "sitecustomize.py", "usercustomize.py")
SYSTEM_LIBS = {
    "libc.so", "libm.so", "libdl.so", "libc++_shared.so", "libpython3.12.so.1.0",
    "libnative_display_manager.so", "libpasteboard.so", "libpixelmap.so",
    "libudmf.so", "libhwui.so", "libEGL.so", "libGLESv3.so", "libvulkan.so",
}


def log(msg):
    print("[payload] " + msg, flush=True)


def needed_libs(path):
    try:
        out = subprocess.run([LLVM_READELF, "-d", path], capture_output=True, text=True, timeout=30).stdout
    except Exception as exc:
        log("readelf failed for %s: %s" % (path, exc))
        return []
    return re.findall(r"Shared library: \[([^\]]+)\]", out)


def _is_native(path):
    return path.endswith(".so") or ".so." in os.path.basename(path) or "linux-ohos" in os.path.basename(path)


def copy_tree(src, dst, ignore_names=(), skip_suffixes=(), skip_native=False, skip_rel_paths=(), _root=None):
    copied = 0
    base = src if _root is None else _root
    skip_set = set(skip_rel_paths)
    os.makedirs(dst, exist_ok=True)
    for name in os.listdir(src):
        if name in ignore_names:
            continue
        sp = os.path.join(src, name)
        rel = os.path.relpath(sp, base)
        if rel in skip_set:
            continue
        dp = os.path.join(dst, name)
        if os.path.isdir(sp):
            copied += copy_tree(sp, dp, ignore_names, skip_suffixes, skip_native, skip_rel_paths, base)
        else:
            if any(name.endswith(s) for s in skip_suffixes):
                continue
            if skip_native and _is_native(sp):
                continue
            shutil.copy2(sp, dp)
            copied += 1
    return copied


def dir_size(path):
    total = 0
    for root, _dirs, files in os.walk(path):
        for f in files:
            try:
                total += os.path.getsize(os.path.join(root, f))
            except OSError:
                pass
    return total


def main():
    if not os.path.isdir(SITE) or not os.path.isdir(STDLIB) or not os.path.isfile(PY_LIB):
        sys.exit("missing inputs: SITE=%s STDLIB=%s PY_LIB=%s" % (SITE, STDLIB, PY_LIB))

    # ---------------------------------------------------------------- staging
    if os.path.isdir(PAYLOAD):
        shutil.rmtree(PAYLOAD)
    if os.path.isdir(LIBS):
        shutil.rmtree(LIBS)
    os.makedirs(LIBS)
    os.makedirs(os.path.join(PAYLOAD_ROOT, "lib", "python3.12"))
    os.makedirs(os.path.join(PAYLOAD_ROOT, "app"))

    # stdlib (pure Python + data; C extensions live in the HAP lib dir)
    stdlib_dst = os.path.join(PAYLOAD_ROOT, "lib", "python3.12")
    n_std = copy_tree(
        STDLIB, stdlib_dst,
        ignore_names=STDLIB_EXCLUDE_DIRS + STDLIB_EXCLUDE_FILES + ("__pycache__",),
        skip_suffixes=(".pyc", ".pyo"),
    )
    log("stdlib files: %d (%d KB)" % (n_std, dir_size(stdlib_dst) // 1024))

    # site-packages (pure Python + models; .so/.so.* stripped and shipped as libs)
    site_dst = os.path.join(stdlib_dst, "site-packages")
    site_ignore = set(EXCLUDE_PKGS) | {"__pycache__"}
    n_site = copy_tree(
        SITE, site_dst,
        ignore_names=tuple(site_ignore),
        skip_suffixes=(".pyc", ".pyo", ".pyi"),
        skip_native=True,
        skip_rel_paths=SITE_EXCLUDE_SUBDIRS + SITE_EXCLUDE_FILES,
    )
    # requests' pure-Python deps live in the older site-ohos312 staging dir
    for name in SUPPLEMENT_NAMES:
        src_p = os.path.join(SUPPLEMENT, name)
        dst_p = os.path.join(site_dst, name)
        if os.path.isdir(src_p) and not os.path.exists(dst_p):
            n_site += copy_tree(src_p, dst_p, skip_suffixes=(".pyc", ".pyo", ".pyi"), skip_native=True)
            log("supplemented %s" % name)
    # drop dist-info of excluded packages
    for name in list(os.listdir(site_dst)):
        if any(name.startswith(p) for p in EXCLUDE_DIST_PREFIXES):
            shutil.rmtree(os.path.join(site_dst, name), ignore_errors=True)
            n_site -= 1
    log("site files: %d (%d KB)" % (n_site, dir_size(site_dst) // 1024))

    # our Python sources: bootstrap into site-packages; stage_* only when requested
    shutil.copy2(os.path.join(SRC_PY, "embed_bootstrap.py"), os.path.join(site_dst, "embed_bootstrap.py"))
    if os.environ.get("INCLUDE_STAGE_SCRIPTS", "0") == "1":
        for name in sorted(os.listdir(SRC_PY)):
            if name.startswith("stage_") and name.endswith(".py"):
                shutil.copy2(os.path.join(SRC_PY, name), os.path.join(PAYLOAD_ROOT, "app", name))
        for img in ("ocr-small.png", "ocr-mid.png"):
            src = os.path.join(WORKSPACE, "poc", "runtime", img)
            if os.path.isfile(src):
                shutil.copy2(src, os.path.join(PAYLOAD_ROOT, "app", img))
    # Optional overlay for host-lab integration: copy an arbitrary tree into the
    # extraction payload (e.g. EMBED_EXTRA_DIR=.../stage/workspace -> extracted
    # to <filesDir>/python/workspace).  Build-only input, not committed.
    extra_dir = os.environ.get("EMBED_EXTRA_DIR", os.path.join(ROOT, "extra"))
    extra_count = 0
    if os.path.isdir(extra_dir) and any(os.scandir(extra_dir)):
        extra_count = copy_tree(
            extra_dir,
            PAYLOAD_ROOT,
            ignore_names=("__pycache__",),
            skip_suffixes=(".pyc", ".pyo"),
            skip_rel_paths=EXTRA_EXCLUDE_SUBDIRS,
        )
        log("extra overlay: %d files from %s" % (extra_count, extra_dir))
    # Precompile zh_CN .po -> .mo at build time so embedded runtime needs no polib.
    po_file = os.path.join(PAYLOAD_ROOT, "app", "repo", "assets", "locales", "zh_CN", "LC_MESSAGES", "march7th.po")
    mo_file = os.path.join(PAYLOAD_ROOT, "app", "repo", "assets", "locales", "zh_CN", "LC_MESSAGES", "march7th.mo")
    if os.path.isfile(po_file):
        msgfmt = shutil.which("msgfmt") or os.path.join(HB, "bin", "msgfmt")
        msguniq = shutil.which("msguniq") or os.path.join(HB, "bin", "msguniq")
        if msgfmt and os.path.isfile(msgfmt):
            compile_src = po_file
            dedup_po = None
            if msguniq and os.path.isfile(msguniq):
                dedup_po = po_file + ".dedup.tmp"
                u_res = subprocess.run([msguniq, "--use-first", "-o", dedup_po, po_file], capture_output=True, text=True, timeout=30)
                if u_res.returncode == 0 and os.path.isfile(dedup_po):
                    compile_src = dedup_po
            res = subprocess.run([msgfmt, "-o", mo_file, compile_src], capture_output=True, text=True, timeout=30)
            if dedup_po and os.path.exists(dedup_po):
                os.remove(dedup_po)
            if res.returncode == 0 and os.path.isfile(mo_file):
                log("compiled locale: %s (%d KB)" % (os.path.relpath(mo_file, PAYLOAD_ROOT), os.path.getsize(mo_file) // 1024))
            else:
                log("WARN: msgfmt failed (%d): %s" % (res.returncode, (res.stderr or res.stdout).strip()))
        else:
            log("WARN: msgfmt not found; zh_CN march7th.mo not precompiled")

    # Always sync canonical harmony/python-bridge/m7a_bridge/ so manual copies cannot drift.
    bridge_src = os.path.join(WORKSPACE, "harmony", "python-bridge", "m7a_bridge")
    bridge_dst = os.path.join(PAYLOAD_ROOT, "app", "harmony", "python-bridge", "m7a_bridge")
    if os.path.isdir(bridge_src):
        if os.path.isdir(bridge_dst):
            shutil.rmtree(bridge_dst)
        n_bridge = copy_tree(bridge_src, bridge_dst, ignore_names=("__pycache__",), skip_suffixes=(".pyc", ".pyo"))
        log("synced canonical m7a_bridge: %d files" % n_bridge)

    # cv2 loader: native cv2.abi3.so lives in the HAP lib dir, not in site/cv2.
    # Its bootstrap inserts LOADER_DIR then imports "cv2" again; make sure the
    # HAP lib dir is also on that temporary path so the extension is found.
    cfg = os.path.join(site_dst, "cv2", "config-3.py")
    with open(cfg, "a", encoding="utf-8") as fh:
        fh.write(
            "\n# PYEMBED: resolve the cv2 extension from the HAP native lib dir.\n"
            "import os as _pyembed_os\n"
            "_pyembed_libdir = _pyembed_os.environ.get('PYEMBED_LIBDIR')\n"
            "if _pyembed_libdir:\n"
            "    PYTHON_EXTENSIONS_PATHS.append(_pyembed_libdir)\n"
        )

    # ------------------------------------------------------------- native libs
    libs = {}  # basename -> source path
    origin = {}
    order = []

    def add_lib(path, why="site"):
        name = os.path.basename(path)
        if name in libs:
            return False
        libs[name] = path
        origin[name] = why
        order.append(name)
        return True

    # site native modules
    for root, dirs, files in os.walk(SITE):
        rel = os.path.relpath(root, SITE)
        top = rel.split(os.sep)[0]
        if top in EXCLUDE_PKGS or top in ("bin",) or any(top.startswith(p) for p in EXCLUDE_DIST_PREFIXES):
            continue
        for f in files:
            if "linux-ohos" in f:
                continue
            if not (f.endswith(".so") or ".so." in f):
                continue
            if f in TEST_SO_NAMES:
                continue
            if top == "PIL" and (f == "_avif.so" or f.startswith("libavif.") or f.startswith("libdav1d.")):
                continue  # use opencv's builds; PIL AVIF plugin disabled
            if f in ("libz.so", "libz.so.1"):
                continue  # prefer harmonybrew's zlib-ng-compat build (matches libpython)
            if top == "onnxruntime" and (f.startswith("libonnxruntime.so") or f == "libonnxruntime_providers_shared.so"):
                continue  # pybind state carries ORT statically; unused by CPU inference
            add_lib(os.path.join(root, f), "site")

    # charset_normalizer's optional mypyc-compiled modules live next to it in
    # the older staging dir (their plain .so files are not part of our SITE).
    for base, _dirs, files in os.walk(SUPPLEMENT):
        rel = os.path.relpath(base, SUPPLEMENT).split(os.sep)[0]
        if rel not in ("charset_normalizer",):
            continue
        for f in files:
            if f.endswith(".so") and "linux-ohos" not in f:
                add_lib(os.path.join(base, f), "supplement")
    mypyc_dir = os.path.join(SUPPLEMENT)
    for f in os.listdir(mypyc_dir):
        if f.endswith("__mypyc.so"):
            add_lib(os.path.join(mypyc_dir, f), "supplement")

    # stdlib C extensions
    dyn = os.path.join(STDLIB, "lib-dynload")
    for f in sorted(os.listdir(dyn)):
        if f.endswith(".so") and f not in TEST_SO_NAMES:
            add_lib(os.path.join(dyn, f), "lib-dynload")

    add_lib(PY_LIB, "python")
    add_lib(os.path.join(HB_LIB, "libintl.so.8"), "harmonybrew")

    # harmonybrew fallback index for remaining NEEDED
    hb_index = {}
    for base in (HB_LIB, HB_OPENSSL3):
        if not os.path.isdir(base):
            continue
        for f in sorted(os.listdir(base)):
            fp = os.path.join(base, f)
            if os.path.isfile(fp) and ".so" in f:
                hb_index.setdefault(f, fp)

    unresolved = set()
    extra_missing = []
    changed = True
    while changed:
        changed = False
        for name in list(libs):
            for dep in needed_libs(libs[name]):
                if dep in libs:
                    continue
                if dep in SYSTEM_LIBS or dep in unresolved:
                    continue
                src = hb_index.get(dep)
                if src:
                    add_lib(src, "harmonybrew")
                    changed = True
                else:
                    unresolved.add(dep)
        if unresolved:
            # system-provided candidates are expected to resolve at load time
            for dep in sorted(unresolved):
                if dep not in ("libintl.so.8",):
                    extra_missing.append(dep)
            unresolved = set()

    # Drop byte-identical, unreferenced copies (wheel dirs carry both
    # libavcodec.so.62 and libavcodec.so.62.28.101, etc.).  Python extension
    # modules are loaded by module name, so they are never dropped.
    dep_map = {name: needed_libs(src) for name, src in libs.items()}
    referenced = set()
    for deps in dep_map.values():
        referenced.update(deps)
    extensions = {n for n, deps in dep_map.items() if "libpython3.12.so.1.0" in deps}
    import hashlib as _hashlib
    by_digest = {}
    for name, src in libs.items():
        with open(src, "rb") as fh:
            digest = _hashlib.sha256(fh.read()).hexdigest()
        by_digest.setdefault((os.path.getsize(src), digest), []).append(name)
    dropped = []
    for names in by_digest.values():
        if len(names) < 2:
            continue
        for name in names:
            if name in extensions or name in referenced or name == "libpython3.12.so.1.0":
                continue
            # keep the shortest alias among identical unreferenced copies
            others = [n for n in names if n != name and (n in referenced or n in extensions)]
            if others:
                dropped.append(name)
                continue
            shortest = min(names, key=lambda n: (len(n), n))
            if name != shortest:
                dropped.append(name)
    for name in dropped:
        del libs[name]
        log("dropped duplicate copy: %s" % name)

    # copy libs (skip basenames that collide: first wins, log)
    dups = {}
    for name, src in libs.items():
        dst = os.path.join(LIBS, name)
        if os.path.exists(dst):
            dups.setdefault(name, []).append(src)
            continue
        shutil.copy2(src, dst)

    # Private SONAMEs: avoid reusing system copies of libz/libssl/... at load
    # time (see scripts/elf_rename.py for why this is required on OHOS).
    sys.path.insert(0, os.path.join(ROOT, "scripts"))
    from elf_rename import rename_bundled_libs
    rename_map = rename_bundled_libs(LIBS)

    # ------------------------------------------------------------- payload zip
    zip_path = os.path.join(LIBS, "python-payload.zip")
    zip_tmp = zip_path + ".tmp"
    n_files = 0
    with zipfile.ZipFile(zip_tmp, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6, allowZip64=True) as zf:
        for root, _dirs, files in os.walk(PAYLOAD_ROOT):
            for f in files:
                full = os.path.join(root, f)
                arc = os.path.relpath(full, PAYLOAD_ROOT).replace(os.sep, "/")
                zf.write(full, arc)
                n_files += 1
    os.replace(zip_tmp, zip_path)

    with open(zip_path, "rb") as fh:
        digest = hashlib.sha256(fh.read()).hexdigest()
    payload_id = digest[:16]

    meta_dir = os.path.join(ROOT, "entry", "src", "main", "ets", "payloadmeta")
    os.makedirs(meta_dir, exist_ok=True)
    with open(os.path.join(meta_dir, "PayloadMeta.ets"), "w", encoding="utf-8") as fh:
        fh.write("// Generated by scripts/build-payload.py -- do not edit by hand.\n")
        fh.write("export const PAYLOAD_ID: string = '%s';\n" % payload_id)

    lib_total = sum(os.path.getsize(os.path.join(LIBS, f)) for f in os.listdir(LIBS) if f != "python-payload.zip")
    manifest = {
        "payload_id": payload_id,
        "payload_zip_bytes": os.path.getsize(zip_path),
        "payload_zip_files": n_files,
        "payload_tree_bytes": dir_size(PAYLOAD_ROOT),
        "libs_count": len(libs),
        "libs_bytes": lib_total,
        "libs_duplicates": dups,
        "unresolved_system_libs": sorted(set(extra_missing)),
        "renamed_libs": rename_map,
        "stdlib_files": n_std,
        "site_files": n_site,
        "extra_files": extra_count,
        "source": {
            "site": SITE, "stdlib": STDLIB, "libpython": PY_LIB,
            "harmonybrew": HB,
        },
    }
    with open(os.path.join(PAYLOAD, "manifest.json"), "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2)
    log("libs: %d files, %.1f MB -> %s" % (len(libs), lib_total / 1e6, LIBS))
    log("payload: %d files, tree %.1f MB, zip %.1f MB, id %s" % (
        n_files, dir_size(PAYLOAD_ROOT) / 1e6, os.path.getsize(zip_path) / 1e6, payload_id))
    log("unresolved (expected system) libs: %r" % sorted(set(extra_missing)))
    if dups:
        log("duplicate basenames: %r" % dups)
    log("manifest: %s" % os.path.join(PAYLOAD, "manifest.json"))


if __name__ == "__main__":
    main()
