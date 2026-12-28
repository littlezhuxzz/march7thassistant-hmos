"""Bring the shared March7thAssistant core up inside the host CPython 3.12 runtime.

This module is the only place that knows about workspace layout, runtime
quirks and how ``repo/Android/app/src/main/python/android_task.py`` is loaded.
It does **not** modify the repository checkout.
"""
from __future__ import annotations

import importlib
import importlib.util
import json
import os
import sys
import types
from dataclasses import dataclass, field
from pathlib import Path
from types import ModuleType
from typing import Any

GAME_URL = "https://sr.mihoyo.com/cloud/"
VIEWPORT_GAME_1080 = "game_1080"
DEFAULT_LANGUAGE = "zh_CN"
ANDROID_TASK_RELATIVE = Path("Android/app/src/main/python/android_task.py")


class BootstrapError(RuntimeError):
    """The shared core could not be prepared in this runtime."""


@dataclass(frozen=True)
class RuntimePaths:
    workspace: Path
    repo: Path
    site_packages: Path
    state_dir: Path
    android_task_path: Path

    def as_dict(self) -> dict[str, str]:
        return {
            "workspace": str(self.workspace),
            "repo": str(self.repo),
            "site_packages": str(self.site_packages),
            "state_dir": str(self.state_dir),
            "android_task": str(self.android_task_path),
        }


def _expand(raw: str | os.PathLike[str] | None, base: Path) -> Path | None:
    if raw is None or str(raw) == "":
        return None
    path = Path(raw).expanduser()
    return path if path.is_absolute() else (base / path).resolve()


def default_paths(data_dir: str | os.PathLike[str] | None = None) -> RuntimePaths:
    """Resolve workspace paths; everything is overridable through the environment.

    Supported overrides (embedded HAP extraction, host-side dev, tests):
    ``M7A_WORKSPACE`` / ``M7A_REPO_DIR`` / ``M7A_PY_SITE`` / ``M7A_DATA_DIR`` /
    ``M7A_ANDROID_TASK``. No hard dependency on the developer workspace layout:
    paths that do not exist are skipped (the embedded interpreter provides its
    own site-packages on ``sys.path``).
    """
    package_dir = Path(__file__).resolve().parents[1]  # .../harmony/python-bridge or extracted dir
    env_workspace = _expand(os.environ.get("M7A_WORKSPACE"), Path.cwd())
    if env_workspace is not None:
        workspace = env_workspace
    else:
        candidates = [package_dir.parents[1] if len(package_dir.parents) > 1 else package_dir.parent,
                      package_dir.parent, package_dir]
        workspace = next((c for c in candidates if (c / "repo").is_dir()), package_dir.parent)
    repo = _expand(os.environ.get("M7A_REPO_DIR"), workspace) or (workspace / "repo")
    site_override = _expand(os.environ.get("M7A_PY_SITE"), workspace)
    default_site = workspace / "poc" / "runtime" / "py312" / "site"
    if site_override is not None:
        site = site_override
    elif default_site.is_dir():
        site = default_site
    else:
        site = package_dir.parent / "py312" / "site"  # optional fallback next to the bridge
    raw_state = data_dir if data_dir is not None else os.environ.get("M7A_DATA_DIR")
    state = _expand(raw_state, workspace)
    if state is None:
        default_state = workspace / "harmony" / "python-bridge" / "state"
        state = default_state if workspace != package_dir.parent or (workspace / "repo").is_dir() else package_dir / "state"
    task_override = _expand(os.environ.get("M7A_ANDROID_TASK"), repo)
    android_task = task_override or (repo / ANDROID_TASK_RELATIVE)
    return RuntimePaths(
        workspace=workspace,
        repo=repo,
        site_packages=site,
        state_dir=state,
        android_task_path=android_task,
    )


def _import_psutil_directly() -> str:
    try:
        import psutil  # noqa: F401

        return "native"
    except Exception as exc:  # noqa: BLE001 - we probe several failure modes below
        first_error = exc
        sys.modules.pop("psutil", None)

    spec = importlib.util.find_spec("psutil")
    if spec is None or not spec.submodule_search_locations:
        raise first_error
    package_dir = Path(list(spec.submodule_search_locations)[0])
    if not any(package_dir.glob("_psutil_ohos*")):
        raise first_error

    # The harmonybrew CPython build reports sys.platform == "linux" while the
    # ORT/psutil wheel ships an OHOS-only extension (_psutil_ohos). psutil's
    # own selector checks sys.platform == "ohos" in psutil._common; seed that
    # module with OHOS=True before letting psutil/__init__.py run. This is a
    # process-local compatibility shim, not a global sys.platform rewrite.
    stub = types.ModuleType("psutil")
    stub.__path__ = [str(package_dir)]
    stub.__package__ = "psutil"
    sys.modules["psutil"] = stub
    try:
        common = importlib.import_module("psutil._common")
        if not getattr(common, "OHOS", False):
            common.OHOS = True
        import psutil  # noqa: F401  (replaces the stub with the real package)

        return "ohos-shim"
    finally:
        if sys.modules.get("psutil") is stub:
            sys.modules.pop("psutil", None)


def install_psutil_shim() -> str:
    """Make ``import psutil`` work on harmonybrew CPython 3.12.

    ``module.game.cloud`` imports psutil at module import time. On this
    runtime the plain import fails because the wheel's native extension is
    compiled for OHOS. When the host already provides a working psutil this
    function is a no-op.
    """
    if "psutil" in sys.modules:
        return "already-loaded"
    return _import_psutil_directly()


def prepare_runtime(data_dir: str | os.PathLike[str] | None = None) -> RuntimePaths:
    """Set up sys.path / cwd / data dir and the psutil shim. Idempotent."""
    paths = default_paths(data_dir)
    paths.state_dir.mkdir(parents=True, exist_ok=True)

    site = str(paths.site_packages)
    repo = str(paths.repo)
    # repo must win over site-packages for the shared ``module``/``tasks`` trees
    if paths.site_packages.is_dir() and site not in sys.path:
        sys.path.insert(0, site)
    if repo in sys.path:
        sys.path.remove(repo)
    sys.path.insert(0, repo)

    os.environ["M7A_DATA_DIR"] = str(paths.state_dir)
    # A parent launcher may pin an unrelated layout; M7A_DATA_DIR is our contract.
    os.environ.pop("M7A_SESSION_LAYOUT", None)
    os.environ["MARCH7TH_NON_INTERACTIVE"] = "1"
    os.environ.setdefault("MARCH7TH_CLOUD_GAME_ENABLE", "true")

    if not (paths.repo / "assets" / "config" / "version.txt").is_file():
        raise BootstrapError(f"March7thAssistant assets not found under {paths.repo}")
    if not paths.android_task_path.is_file():
        raise BootstrapError(f"android_task.py not found at {paths.android_task_path}")
    os.chdir(paths.repo)

    install_psutil_shim()
    return paths


def install_light_game_module(repo: str | os.PathLike[str]) -> ModuleType:
    """Install a cloud-only ``module.game`` package without desktop dependencies.

    The embedded runtime ships only the cloud stack (no psutil/selenium/pyautogui).
    Importing the real ``module.game.__init__`` would import ``module.game.cloud``
    (selenium, psutil) and ``module.game.local`` (psutil) even though only the
    ``cloud`` backend is ever used.  This stub keeps the package path so real
    submodules (``module.game.android_cloud``, ``module.game.base`` ...) still
    import normally, while providing the small surface the shared Android task
    entry needs: ``get_game_controller``, ``_CONTROLLER_FACTORIES``, ``cloud_game``
    and ``require_desktop_task``.  The adapter's ``Core.set_controller`` fills in
    the cloud factory/controller exactly as it does for the real package.
    """
    existing = sys.modules.get("module.game")
    if existing is not None and getattr(existing, "_m7a_light_game", False):
        return existing

    # The parent package must exist before we seed its submodule.
    importlib.import_module("module")

    stub = types.ModuleType("module.game")
    stub.__path__ = [str(Path(repo) / "module" / "game")]  # type: ignore[attr-defined]
    stub.__package__ = "module.game"
    stub._m7a_light_game = True  # type: ignore[attr-defined]
    stub._CONTROLLER_FACTORIES = {"cloud": None}  # type: ignore[attr-defined]
    stub.cloud_game = None  # type: ignore[attr-defined]

    def get_game_controller(backend: Any = None) -> Any:
        name = "cloud" if backend is None else str(backend)
        if name != "cloud":
            raise ValueError(f"the embedded cloud runtime only provides the cloud backend, not {name!r}")
        factory = getattr(stub, "_CONTROLLER_FACTORIES", {}).get("cloud")
        if factory is None:
            raise RuntimeError("cloud game controller is not configured yet")
        return factory()

    def require_desktop_task(config: Any, task: str) -> None:
        # The cloud backend is always a desktop-capable task backend; the real
        # implementation only rejects ADB / PlayCover.
        return None

    stub.get_game_controller = get_game_controller  # type: ignore[attr-defined]
    stub.require_desktop_task = require_desktop_task  # type: ignore[attr-defined]
    sys.modules["module.game"] = stub
    return stub


def load_android_task(path: str | os.PathLike[str] | None = None) -> ModuleType:
    """Load the shared Android task entry as an isolated module (no bytecode write)."""
    target = Path(path) if path is not None else default_paths().android_task_path
    existing = sys.modules.get("m7a_android_task")
    if existing is not None and getattr(existing, "__file__", None) == str(target):
        return existing
    spec = importlib.util.spec_from_file_location("m7a_android_task", str(target))
    if spec is None or spec.loader is None:
        raise BootstrapError(f"cannot load android_task.py from {target}")
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


@dataclass
class Core:
    """Handles into the shared core, loaded lazily and cached for one process."""

    paths: RuntimePaths
    entry: ModuleType
    cfg: Any = None
    log: Any = None
    game_module: ModuleType | None = None
    ocr_module: ModuleType | None = None
    ocr: Any = None
    controller_cls: Any = None
    _controller: Any = field(default=None, repr=False)
    _factory_installed: bool = field(default=False, repr=False)
    _previous_factory: Any = field(default=None, repr=False)
    _previous_cloud_game: Any = field(default=None, repr=False)
    _ocr_mode: str = field(default="onnx_cpu", repr=False)
    _cv_client: Any = field(default=None, repr=False)
    _mslite_client: Any = field(default=None, repr=False)

    # ------------------------------------------------------------------ setup
    def load(self) -> "Core":
        """Import config/logger/OCR/game packages. Safe to call more than once."""

        if self.cfg is not None:
            return self
        from module.config import cfg
        from module.logger import log
        import module.ocr as ocr_module
        if os.environ.get("M7A_LIGHT_GAME", "0") == "1":
            game_module = install_light_game_module(self.paths.repo)
        else:
            import module.game as game_module
        from module.game.android_cloud import AndroidWebCloudController

        self.cfg = cfg
        self.log = log
        self.ocr_module = ocr_module
        self.ocr = ocr_module.ocr
        self.game_module = game_module
        self.controller_cls = AndroidWebCloudController
        try:
            from .compat_patches import install_all_compat_patches

            install_all_compat_patches(include_task_modules=False)
        except Exception as exc:  # noqa: BLE001 - compat patches must never block boot
            try:
                self.log.warning(f"安装 HarmonyOS 兼容补丁失败：{exc}")
            except Exception:  # noqa: BLE001
                pass
        if os.environ.get("M7A_PERF_PATCHES", "1").strip() != "0":
            try:
                from .perf_patches import install_all_perf_patches

                install_all_perf_patches()
            except Exception:  # noqa: BLE001 - perf patches must never block boot
                pass
        return self

    # --------------------------------------------------------- cloud settings
    def setting_keys(self) -> frozenset[str]:
        return frozenset(self.entry.SETTING_KEYS)

    def fixed_settings(self) -> dict[str, Any]:
        return dict(self.entry.WEBCLOUD_FIXED_SETTINGS)

    def current_payload(self) -> dict[str, Any]:
        """Every key android_task.build_settings() requires, from the sandbox config."""
        self.load()
        return {key: self.cfg.get_value(key) for key in sorted(self.entry.SETTING_KEYS)}

    def validate_payload(self, payload: dict[str, Any]) -> dict[str, Any]:
        """Run the repo's own validation and return the effective settings."""
        self.load()
        raw = json.dumps(payload, ensure_ascii=False)
        return self.entry.build_settings(raw, run_mode=self.entry.RUN_MODE_WEBVIEW_CLOUD)

    def apply_cloud_defaults(self) -> dict[str, Any]:
        """Validate the current sandbox config and persist the fixed cloud values."""
        payload = self.current_payload()
        effective = self.validate_payload(payload)
        self.cfg.set_values(effective)
        return effective

    # ----------------------------------------------------------- OCR startup
    def _ensure_ocr_wrapper(self, preferred_mode: str) -> Any:
        from .core_vision_ocr import CoreVisionOcrClient, install_core_vision_ocr
        from .mslite_ocr import MsLiteOcrClient

        runtime_params = getattr(self.entry, "_ocr_parameters", None)
        if self._cv_client is None:
            fallback_on_empty = os.environ.get("M7A_OCR_FALLBACK_ON_EMPTY", "0").strip() == "1"
            self._cv_client = CoreVisionOcrClient(
                files_dir=os.environ.get("PYEMBED_FILES_DIR") or str(self.paths.state_dir),
                fallback_on_empty=fallback_on_empty,
            )
        if self._mslite_client is None:
            self._mslite_client = MsLiteOcrClient(
                models_dir=os.environ.get("M7A_MSLITE_MODELS_DIR") or (self.paths.workspace / "models" / "mslite"),
            )
        install_core_vision_ocr(
            self.ocr,
            self._cv_client,
            mslite_client=self._mslite_client,
            runtime_params=runtime_params,
            logger=self.log,
            preferred_mode=preferred_mode,
        )
        return runtime_params

    def ocr_status(self) -> dict[str, Any]:
        ms_info = self._mslite_client.last_status if self._mslite_client is not None else {}
        if self.ocr is None:
            return {
                "requested_mode": self._ocr_mode,
                "active_mode": None,
                "ready": False,
                "core_vision_enabled": self._ocr_mode == "core_vision",
                "core_vision_active": False,
                "mslite_active": False,
                "npu_device": str(ms_info.get("device") or ""),
                "mslite_ready_count": int(ms_info.get("readyCount") or 0),
                "mslite_npu_count": int(ms_info.get("npuCount") or 0),
                "fallback_on_empty": False,
                "languages": [],
            }
        cv_active = bool(getattr(self.ocr, "_m7a_cv_active", False))
        ms_active = bool(getattr(self.ocr, "_m7a_mslite_active", False))
        ms_inst = getattr(self.ocr, "_m7a_mslite_instance", None)
        cur_ocr = getattr(self.ocr, "ocr", None)
        onnx_ready = bool(cur_ocr is not None and cur_ocr is not ms_inst)
        return {
            "requested_mode": self._ocr_mode,
            "active_mode": getattr(self.ocr, "_resolved_mode", None),
            "ready": cv_active or ms_active or onnx_ready,
            "core_vision_enabled": bool(getattr(self.ocr, "_m7a_cv_preferred", self._ocr_mode == "core_vision")),
            "core_vision_active": cv_active,
            "mslite_active": ms_active,
            "npu_device": str(ms_info.get("device") or ""),
            "mslite_ready_count": int(ms_info.get("readyCount") or 0),
            "mslite_npu_count": int(ms_info.get("npuCount") or 0),
            "fallback_on_empty": bool(self._cv_client.fallback_on_empty) if self._cv_client is not None else False,
            "languages": list(self._cv_client.supported_languages) if self._cv_client is not None else [],
        }

    def switch_ocr_engine(self, mode: str) -> dict[str, Any]:
        """Switch active OCR backend at runtime and initialize it immediately."""
        self.load()
        import time

        from .core_vision_ocr import normalize_ocr_engine_mode, set_ocr_preferred_mode

        target = normalize_ocr_engine_mode(mode)
        self._ocr_mode = target
        runtime_params = self._ensure_ocr_wrapper(preferred_mode=target)
        set_ocr_preferred_mode(self.ocr, target)
        started = time.monotonic()
        self.ocr.instance_ocr(runtime_params=runtime_params)
        elapsed = round(time.monotonic() - started, 2)
        status = self.ocr_status()
        status["elapsed_s"] = elapsed
        status["mode"] = status["active_mode"]
        return status

    def preload_ocr(self) -> dict[str, Any]:
        """Initialise OCR backend using ``M7A_OCR_ENGINE`` (default ``onnx_cpu``)."""
        self.load()
        from .core_vision_ocr import normalize_ocr_engine_mode

        return self.switch_ocr_engine(normalize_ocr_engine_mode())

    def shutdown_ocr(self) -> None:
        if self.ocr is not None:
            try:
                self.ocr.exit_ocr()
            except Exception:  # noqa: BLE001 - best effort at shutdown
                pass
        if self._mslite_client is not None:
            try:
                self._mslite_client.release()
            except Exception:  # noqa: BLE001 - best effort at shutdown
                pass

    # ----------------------------------------------------- controller factory
    def set_controller(self, controller: Any) -> None:
        """Route the shared core's ``"cloud"`` backend to our controller instance.

        ``module.game.get_game_controller()`` reads ``_CONTROLLER_FACTORIES``;
        tasks that lazily import ``module.game.cloud_game`` read the attribute.
        """
        self.load()
        holder = self

        def factory():
            existing = getattr(holder, "_controller", None)
            if existing is not None:
                return existing
            created = self.controller_cls(cfg=self.cfg, logger=self.log)
            holder._controller = created
            return created

        if not self._factory_installed:
            self._previous_factory = self.game_module._CONTROLLER_FACTORIES.get("cloud")
            self._previous_cloud_game = getattr(self.game_module, "cloud_game", None)
            self.game_module._CONTROLLER_FACTORIES["cloud"] = factory
            self._factory_installed = True
        self._controller = controller
        self.game_module.cloud_game = controller
        try:
            from .compat_patches import install_all_compat_patches

            install_all_compat_patches(include_task_modules=True)
        except Exception:  # noqa: BLE001 - compat patches must never block task start
            pass

    def reset_controller(self) -> None:
        """Drop the controller bound to this run and restore the core's previous wiring.

        Restoring (rather than leaving ``cloud_game = None``) keeps lazy imports
        such as ``module.automation`` working between runs and keeps multiple
        Core wrappers from clobbering each other.
        """
        self._controller = None
        if not self._factory_installed:
            return
        if self.game_module is not None:
            self.game_module._CONTROLLER_FACTORIES["cloud"] = self._previous_factory
            self.game_module.cloud_game = self._previous_cloud_game
        self._factory_installed = False
        self._previous_factory = None
        self._previous_cloud_game = None

    def controller(self):
        return self._controller


def load_core(paths: RuntimePaths | None = None) -> Core:
    """Prepare runtime + import shared modules. Returns a ready :class:`Core`."""
    paths = paths or prepare_runtime()
    entry = load_android_task(paths.android_task_path)
    core = Core(paths=paths, entry=entry)
    core.load()
    return core
