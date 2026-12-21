"""Bootstrap for the CPython runtime embedded in the m7a embed-probe HAP.

Loaded by the native NAPI module right after Py_InitializeFromConfig().  It:
  * installs a sys.meta_path finder that resolves Python extension modules
    from the HAP native lib dir (the only directory the OHOS linker lets us
    dlopen from; app-sandbox files under filesDir are rejected);
  * merges the env JSON passed from ArkTS;
  * runs the requested script with runpy and mirrors status to py-status.json.
"""

import importlib.machinery
import json
import os
import runpy
import sys
import time
import traceback

_LIB_SUFFIXES = (
    ".so",
    ".abi3.so",
    ".cpython-312-aarch64-linux-musl.so",
    ".cpython-312-aarch64-linux-ohos.so",
)

_FAULT_FH = None
_PSUTIL_PRESEEDED = False


class _LibDirFinder:
    """Map any extension module fullname to a flat .so in the HAP lib dir."""

    def __init__(self, libdir):
        self.libdir = libdir

    def find_spec(self, fullname, path=None, target=None):
        base = fullname.rsplit(".", 1)[-1]
        for suffix in _LIB_SUFFIXES:
            candidate = os.path.join(self.libdir, base + suffix)
            if os.path.exists(candidate):
                return importlib.machinery.ModuleSpec(
                    fullname,
                    importlib.machinery.ExtensionFileLoader(fullname, candidate),
                    origin=candidate,
                )
        return None

    def __repr__(self):
        return "<_LibDirFinder %r>" % (self.libdir,)


def install_libdir_finder():
    libdir = os.environ.get("PYEMBED_LIBDIR", "")
    if not libdir or not os.path.isdir(libdir):
        print("[embed] WARN: PYEMBED_LIBDIR missing or not a dir: %r" % (libdir,), flush=True)
        return
    if any(isinstance(f, _LibDirFinder) for f in sys.meta_path):
        return
    sys.meta_path.append(_LibDirFinder(libdir))
    print("[embed] libdir finder installed for %s" % libdir, flush=True)


install_libdir_finder()


def files_dir():
    return os.environ.get("PYEMBED_FILES_DIR", "")


def _write_json_atomic(path, obj):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, ensure_ascii=False)
    os.replace(tmp, path)


def set_status(state="running", message="", **extra):
    fd = files_dir()
    if not fd:
        return
    obj = {"state": state, "message": message, "updated": time.time()}
    obj.update(extra)
    try:
        _write_json_atomic(os.path.join(fd, "py-status.json"), obj)
    except OSError as exc:
        print("[embed] status write failed: %s" % (exc,), flush=True)


def _preseed_psutil():
    """Make psutil use its OHOS backend even though sys.platform is "linux".

    The OHOS psutil wheel ships only PyInit__psutil_ohos; psutil/__init__.py
    picks the backend from psutil._common.OHOS.  harmony/python-bridge installs
    the same shim, but its probe requires _psutil_ohos* inside the package dir,
    while in this HAP the extension lives in the lib dir and is served by the
    meta-path finder.  Pre-seeding here lets both plain `import psutil` and the
    bridge's `install_psutil_shim()` (which then returns "already-loaded") work.
    """
    global _PSUTIL_PRESEEDED
    if _PSUTIL_PRESEEDED or "psutil" in sys.modules:
        return
    _PSUTIL_PRESEEDED = True
    try:
        import importlib.util
        spec = importlib.util.find_spec("psutil")
    except Exception:
        return
    if spec is None or not spec.submodule_search_locations:
        return
    try:
        import psutil  # noqa: F401
        return
    except Exception:
        sys.modules.pop("psutil", None)
    try:
        import types
        package_dir = str(list(spec.submodule_search_locations)[0])
        stub = types.ModuleType("psutil")
        stub.__path__ = [package_dir]
        stub.__package__ = "psutil"
        sys.modules["psutil"] = stub
        try:
            common = importlib.import_module("psutil._common")
            if not getattr(common, "OHOS", False):
                common.OHOS = True
            import psutil  # noqa: F401  (replaces the stub)
            print("[embed] psutil OHOS backend enabled for embedded runtime", flush=True)
        finally:
            if sys.modules.get("psutil") is stub:
                sys.modules.pop("psutil", None)
    except Exception as exc:
        print("[embed] psutil preseed failed: %s" % (exc,), flush=True)


def _enable_faulthandler():
    global _FAULT_FH
    if _FAULT_FH is not None:
        return
    fd = files_dir()
    if not fd:
        return
    try:
        import faulthandler

        _FAULT_FH = open(os.path.join(fd, "py-fault.log"), "a", buffering=1, encoding="utf-8")
        faulthandler.enable(file=_FAULT_FH, all_threads=True)
    except Exception as exc:  # pragma: no cover - diagnostic only
        print("[embed] faulthandler unavailable: %s" % (exc,), flush=True)


def run_script(script_path="", env_json=""):
    """Run *script_path* as __main__ (called from the NAPI owner/worker threads)."""
    fd = files_dir()
    start = time.time()
    _enable_faulthandler()
    _preseed_psutil()

    if env_json:
        try:
            env = json.loads(env_json)
            if isinstance(env, dict):
                for key, value in env.items():
                    if value is None:
                        os.environ.pop(str(key), None)
                    else:
                        os.environ[str(key)] = str(value)
        except Exception as exc:
            print("[embed] bad env json %r: %s" % (env_json[:200], exc), flush=True)

    if fd:
        for sub in ("tmp", "home", "home/.cache"):
            try:
                os.makedirs(os.path.join(fd, sub), exist_ok=True)
            except OSError:
                pass
        os.environ.setdefault("TMPDIR", os.path.join(fd, "tmp"))
        os.environ.setdefault("TEMP", os.environ["TMPDIR"])
        os.environ.setdefault("TMP", os.environ["TMPDIR"])
        os.environ.setdefault("HOME", os.path.join(fd, "home"))
        os.environ.setdefault("XDG_CACHE_HOME", os.path.join(fd, "home", ".cache"))
    if not script_path or not os.path.isfile(script_path):
        msg = "script not found: %r" % (script_path,)
        print("[embed] " + msg, flush=True)
        set_status("error", msg, script=str(script_path), elapsed_ms=0)
        return

    name = os.path.basename(script_path)
    set_status("running", "running " + name, script=script_path)
    print("[embed] ===== running %s =====" % script_path, flush=True)

    script_dir = os.path.dirname(os.path.abspath(script_path))
    inserted = False
    if script_dir not in sys.path:
        sys.path.insert(0, script_dir)
        inserted = True

    code = 0
    err_text = ""
    try:
        runpy.run_path(script_path, run_name="__main__")
    except SystemExit as exc:
        code = exc.code if isinstance(exc.code, int) else (0 if exc.code is None else 1)
        if code:
            err_text = "SystemExit(%r)" % (exc.code,)
    except BaseException:
        err_text = traceback.format_exc()
        print(err_text, flush=True)
        code = 1
    finally:
        if inserted:
            try:
                sys.path.remove(script_dir)
            except ValueError:
                pass
        try:
            sys.stdout.flush()
            sys.stderr.flush()
        except Exception:
            pass

    elapsed = int((time.time() - start) * 1000)
    state = "ok" if code == 0 else "error"
    message = ("done " if code == 0 else "failed ") + name
    set_status(state, message, script=script_path, elapsed_ms=elapsed, error=err_text[:16000])
    print("[embed] %s (%d ms)" % (message, elapsed), flush=True)
