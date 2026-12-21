# Python runtime feasibility for the March7thAssistant cloud/web mode on HarmonyOS 7

Date: 2026-12-20. Host: HarmonyOS 7 / HongMeng Kernel 1.13.0, aarch64 (API 26 SDK
`ohos-sdk-native 26.0.0.38`), with CPython 3.14.10 and CPython 3.12.16 installed
in `~/.harmonybrew`. Scope: the shared Python core only as far as the Android
"网页版 WebView 云游戏" path needs it. No cloud game login was performed and no
cloud play time was consumed.

Evidence lives in `poc/runtime/evidence/`, reproduction scripts in `poc/runtime/`.
Unless stated otherwise, "works" below means tested on this host, not inside a
HAP.

## TL;DR verdict

* **Python 3.12.16 + the mirror's cp312 OHOS wheels + RapidOCR/ONNX Runtime is
  proven on the target device (as a normal host process).** The lead's additional
  tests (`poc/runtime/py312/RESULTS.md`) loaded numpy/Pillow/cv2/onnxruntime/
  pyclipper/shapely/PyYAML/rapidocr on the device and recognized 92 lines of
  Chinese text from a real 3120×2080 HarmonyOS screenshot. (See §3/§4/§5 for
  timings and caveats.)
* **The shared Python core is still not literally unmodified**, but the gap is
  small and measured:
  1. `module/game/__init__.py` selects the Android web-cloud controller only when
     `sys.platform == "android"`. With `sys.platform == "linux"` (the harmonybrew
     interpreters) import of `module.automation` fails on `selenium` via the
     desktop cloud controller. Forcing `sys.platform = "android"` makes the core
     modules import. A native port needs an `ohos` branch (and an OHOS cloud
     controller/bridge).
  2. With CPython 3.14, the OpenHarmony wheels for `numpy`, `Pillow`, `opencv`,
     `shapely`, `PyYAML`, `psutil`, `requests`, `ruamel.yaml` and the pure-Python
     parts of `rapidocr` work after a documented suffix rename. The three
     remaining native dependencies do **not** exist as cp314 OHOS wheels:
     `pyclipper`, `onnxruntime`, `ncnn`. Without `pyclipper` `rapidocr` cannot
     even import; without `onnxruntime` neither the default OCR engine nor the
     YOLO (`.onnx`) features used by several cloud-mode tasks can run.
  3. With CPython 3.12.16 (installed via `brew install python@3.12` by the lead
     during this study; `~/.harmonybrew/opt/python@3.12`, brew `python@3.12
     3.12.16_2`), the mirror's **cp312** OHOS wheels supply all of the above.
     `onnxruntime 1.28.0`, `pyclipper 1.4.0` and `rapidocr 3.8.1` import and OCR
     runs on a real HarmonyOS screenshot (`poc/runtime/py312/RESULTS.md`:
     92 lines, Chinese correct, init ~4.2 s, but 38.5 s for the first whole
     3120×2080 frame and 15.0 s for a warm 1920×1080 crop — too slow to run on
     every step without ROI cropping/tuning). Two cp312 caveats: the prebuilt
     `ncnn` wheel fails to load (`__emutls_get_address` unresolved; not needed
     when ONNX Runtime works), and the cp312 `psutil` wheel is built for an
     OHOS-target CPython (`_psutil_ohos`, selected only when
     `sys.platform == "ohos"`), so it fails under this Linux-platform Python
     until adapted.
* **No Python-for-OpenHarmony embeddable SDK was found** on the host: the
  harmonybrew CPython builds are host runtimes, and the DevEco command-line
  tools (`/data/service/hnp/hmos-clt.org/...`) contain only hvigor/ohpm/node/SDK.
  Embedding CPython in a HAP is a separate project and was not proven here.
* **Fastest MVP (corrected):** host-side Python 3.12.16 + OHOS cp312 wheels +
  ONNX OCR, with the cloud page in an ArkWeb HAP that exposes the existing
  frame/input bridge protocol to the Python sidecar process. A CDP-driven
  Chromium browser is an alternative bridge if ArkWeb bridging is delayed;
  remote Python remains the fallback. **In-HAP CPython embedding is unproven**
  and is not needed for the MVP.

## 1. Host and toolchain facts

From `evidence/host-env.txt` and `evidence/python312-search.txt`:

| item | value |
| --- | --- |
| OS | `HarmonyOS localhost HongMeng Kernel 1.13.0 ... aarch64 Toybox` |
| default `python3` | 3.14.10 (`~/.venv`, base `~/.harmonybrew/opt/python@3.14`) |
| 3.14 ABI | `sys.platform=linux`, `SOABI=cpython-314-aarch64-linux-musl`, `EXT_SUFFIX=.cpython-314-aarch64-linux-musl.so` |
| extra interpreter | Python 3.12.16 at `~/.harmonybrew/opt/python@3.12/bin/python3.12`, brew `python@3.12 3.12.16_2`, `sys.platform=linux`, `SOABI=cpython-312-aarch64-linux-musl`; not on `PATH` |
| also installed | `python@3.15` (3.15.2) |
| pip | 26.3, config index `https://pypi.cnb.cool/OpenHarmonyPCDeveloper/pypi/-/packages/simple` (trusted host) |
| network | `pypi.org/simple` 200 (4.7 s), `pypi.flet.dev` 200; the CNB mirror occasionally times out / TLS-resets, use `--retries 5 --timeout 60` |
| C/C++ | OHOS SDK clang 15.0.4 (`aarch64-unknown-linux-ohos`), sysroot at `~/.harmonybrew/Cellar/ohos-sdk-native/26.0.0.38/sysroot`; no `gcc`/`g++` |
| build tools | cmake 4.5.1, ninja 1.13.2, rustc 1.100.1, node 26.14.0 |
| Python 3.14 headers/libs | `~/.harmonybrew/opt/python@3.14/include/python3.14`, `libpython3.14.so.1.0` |
| DevEco CLI | `/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/{hvigor,ohpm,sdk,node}` |

A trivial CPython 3.14 extension was compiled with the OHOS clang in 0.43 s and
imported on the host (`poc/runtime/hello_ext.c`, `poc/runtime/hello_ext*.so`):

```bash
$SDK/llvm/bin/clang --target=aarch64-linux-ohos --sysroot=$SDK/sysroot \
  -shared -fPIC -O2 -I"$INC" -o "hello_ext.cpython-314-aarch64-linux-musl.so" hello_ext.c
# import hello_ext -> "hello from C extension on C-ext, Python 3.14.10 ..."
```

So building a small C/C++ extension is easy. Note for custom wheels on OHOS:
the musl loader resolves symbols of `dlopen()`ed libraries only through the
main program's dependency chain, so extensions should link `libpython`
explicitly (the OHOS wheels do; prior lxml work in
`~/WorkBuddy/2026-10-21-15-40-47/tmp_lxml/patch_elf.py` documents the same
constraint). The OHOS-built extensions here have `DT_NEEDED libpython3.14.so.1.0`
or `libpython3.12.so.1.0`.

## 2. What the cloud/web mode actually needs

Source of truth: `Android/app/build.gradle` `stageProjectAssets`. The Android
build shows the exact shared core subset; the Python stage contains 709 files,
173 `.py` files, 22.28 MB of raw repository files (`module/config`, `module/game`
minus desktop controllers, `module/automation` minus CDP/local/PlayCover,
`module/ocr`, `module/screen`, selected `tasks/*`, `utils/*`, assets,
`assets/model/*.onnx`). A static AST scan of that set is in
`evidence/import-scan-packaged.txt`.

### Required runtime imports for web-cloud mode

| import | role | cloud-mode notes |
| --- | --- | --- |
| `PIL` | frame conversion (RGBA/JPEG→RGB), screenshots, error frames | used by controller, automation, OCR |
| `numpy` | template matching, CV math | 27 staged files |
| `cv2` | template matching / image ops | 19 staged files |
| `rapidocr==3.8.1` | OCR | creates det/rec sessions; default engine ONNX Runtime, OpenVINO optional |
| `pyclipper` | needed by `rapidocr` (DB post-processing) | indirect, not imported by repo code |
| `onnxruntime` | OCR engine on host (no ncnn config) **and** YOLO models | `module/automation/automation.py:723-741` `_get_yolo_session` |
| `ncnn` | optional Android OCR engine | only if `ncnn_config` passed; Android entry does |
| `shapely`, `PyYAML`, `six`, `tqdm`, `omegaconf`, `colorlog`, `requests` | required by `rapidocr` metadata | see `rapidocr-3.8.1.dist-info/METADATA` |
| `ruamel.yaml` | config | 3 staged files |
| `psutil` | memory checks, process utilities | `ocr.py`, `screen.py`, `utils/runs.py` |
| `requests` | redemption-code fetch, notifications | notifications are disabled in cloud fixed settings |
| `websocket-client` | desktop-only in this repo | not in `Android/app/requirements.txt`; pure Python, installs anyway |

Not needed for the cloud/app path (desktop-only or lazy):
`selenium`, `mss`, `pyautogui`, `PySide6`, `openvino`, `openvino_telemetry`,
`py7zr`, `matrix-nio`, `keyboard`, `opencc`/`polib` (optional fallback for
localization). `win32*` imports are inside `sys.platform`/`try` guards.

Cloud mode does **not** eliminate `onnxruntime`: even if the ncnn OCR engine is
used, `tasks/weekly/divergent_universe.py` and `tasks/weekly/unknowable.py`
(and tools) load `assets/model/divergent.onnx` through `onnxruntime`, and
`assets/model/skip.onnx` (autoplot) uses the same path. Therefore the OHOS
runtime needs at least one of: a cp314 `onnxruntime` build, a cp312 interpreter
+ cp312 wheel, or replacing the RapidOCR/YOLO ONNX paths with Core Vision Kit /
remote OCR.

### ncnn vs ONNX Runtime selection

* `module/ocr/ocr.py::instance_ocr(...)`: if `ncnn_config` is supplied and the
  first-start probe is OK, `build_ncnn_rapidocr` is tried; it reuses RapidOCR's
  preprocessing/decoding and injects `NcnnInferSession`. On any failure the code
  falls back to `RapidOCR(params=...)` (ONNX Runtime CPU, OpenVINO if usable).
* `Android/app/src/main/python/android_task.py::_init_android_ocr` builds the
  ncnn config from `assets/model/ocr/*.ncnn.{param,bin}` and a RapidOCR-bundled
  dict, verifies SHA-256, picks big-core thread count, uses a crash-probe file,
  and falls back to ORT.
* The desktop/host path has no ncnn config, so `RapidOCR` defaults to ONNX
  Runtime.

### Models and assets (sizes measured)

| asset | size | notes |
| --- | --- | --- |
| `rapidocr/models/ch_PP-OCRv4_det_infer.onnx` | 4.75 MB | bundled in both OHOS and PyPI wheel? in the wheel installed from the mirror: yes |
| `rapidocr/models/ch_PP-OCRv4_rec_infer.onnx` | 10.86 MB | |
| `rapidocr/models/ch_ppocr_mobile_v2.0_cls_infer.onnx` | 0.59 MB | `Global.use_cls=False`, not needed in practice |
| `Android/app/src/main/ocr-models/*.ncnn.{bin,param}` | 15.4 MB | ncnn OCR (det 4.69 MB, rec 10.75 MB) |
| `assets/model/divergent.onnx` | 4.97 MB | YOLO door/event, used by divergent/unknowable |
| `assets/model/skip.onnx` | 9.71 MB | YOLO autoplot |
| `assets/images` / `config` / `locales` / `touch_720` | 8.4 / 2.7 / 2.7 / 0.78 MB | cloud-mode template images, config, translations |
| `assets/cloud/webkit_bridge.js` | 70 KB | macOS WebKit JS bridge (frames/input) |

The upstream Android requirement pins `opencv-python==5.0.0.93`,
`Pillow==12.3.0`, `numpy==2.4.6`, `pyclipper==1.4.0`, `Shapely==2.1.2`,
`PyYAML==6.0.3`, `onnxruntime==1.27.0`, `ncnn==1.0.20261020`,
`rapidocr==3.8.1`, `ruamel.yaml==0.19.1`, `requests==2.34.2`, `psutil==7.2.2`.
`pyproject.toml` additionally declares `requires-python = ">=3.12,<3.15"` because
the pinned ONNX Runtime lacks a 3.15 wheel.

## 3. Wheel availability and install tests

`pip debug --verbose` on the 3.14 interpreter lists 141 compatible tags
(`cp314-cp314-linux_aarch64`, `cp314-cp314-musllinux_1_2_aarch64`, ...); it does
**not** list any `ohos` tag. `pip index versions numpy` returns no version, and
plain `pip install numpy==2.4.6` fails with `No matching distribution found`.

The configured mirror `pypi.cnb.cool/OpenHarmonyPCDeveloper/pypi` publishes
`ohos_aarch64` wheels. Pages were fetched for each package into
`evidence/index/`; the important availability is:

| package | pinned | cp314 OHOS | cp312 OHOS | test result |
| --- | --- | --- | --- | --- |
| numpy | 2.4.6 | 2.5.5 (2.4.6 cp312 only) | 2.4.6 | cp314 2.5.5 OK; cp312 2.4.6 OK |
| Pillow | 12.3.0 / 13.0.0 | 13.0.0 (12.3.0 cp312) | 12.3.0 | both OK |
| opencv-python | 5.0.0.93 Android, 4.13.0.92 pyproject | 4.14.0.94 | 5.0.0.93 (cp312-abi3) | both OK (the exact pinned desktop 4.13.0.92 is not on the mirror) |
| opencv-python-headless | 5.0.0.93 | 5.0.0.93 (cp312-abi3) | same | installed (abi3; not import-tested separately) |
| pyclipper | 1.4.0 | **none** | 1.4.0 | cp314 FAIL (no dist); cp312 OK |
| shape | 2.1.2 | 2.1.2 | 2.1.2 | OK |
| PyYAML | 6.0.3 | 6.0.3 | 6.0.3 | OK |
| onnxruntime | 1.27.0 | **none** | 1.26.0 / 1.28.0 | cp314 FAIL; cp312 1.28.0 OK, real sessions work |
| ncnn | 1.0.20261020 | **none** | 1.0.20260526 | cp314 FAIL; cp312 imports fail at load |
| requests | 2.34.2 | pure | pure | OK |
| psutil | 7.2.2 | 7.2.2 (`_psutil_linux.abi3.so`) | 7.2.2 (`_psutil_ohos`) | cp314 OK; cp312 FAIL under `sys.platform=linux` |
| ruamel.yaml | 0.19.1 | pure (fallback) | pure | OK |
| rapidocr | 3.8.1 | pure | pure | cp314 imports only if pyclipper present; cp312 imports and runs |

`evidence/pypi-upstream-tags.txt` shows what upstream PyPI offers: manylinux
only for `onnxruntime`, `opencv-python(-headless)`, `pyclipper`; musllinux for
numpy/Pillow/PyYAML/shapely/psutil/ncnn. So upstream cannot fill the cp314 gap
either.

### Install mechanism that works for OHOS wheels

```bash
python -m pip install --no-deps --only-binary=:all: \
  --platform ohos_aarch64 --python-version 3.14 --implementation cp --abi cp314 \
  --target poc/runtime/site-ohos numpy==2.5.5 ...
```

Then rename/copy the OHOS-named extension modules to plain `.so`
(`poc/runtime/install_ohos_wheels.sh` does both steps):

```bash
for f in $(find "$TARGET" -name '*.cpython-314-aarch64-linux-ohos.so'); do
  cp "$f" "${f%.cpython-314-aarch64-linux-ohos.so}.so"
done
```

Results (`evidence/ohos-site-imports.txt`, `evidence/ohos312-imports.txt`):

* CPython 3.14 + `site-ohos` (32 extensions renamed): numpy 2.5.5, Pillow
  13.0.0, cv2 4.14.0, shapely 2.1.2, psutil 7.2.2, PyYAML 6.0.3, ruamel.yaml
  0.19.1, requests 2.34.2, websocket-client, omegaconf, tqdm all import and basic
  calls work. `rapidocr` fails `ModuleNotFoundError: No module named 'pyclipper'`;
  `onnxruntime` and `ncnn` are absent.
* CPython 3.12 + `site-ohos312` (37 extensions renamed): numpy 2.4.6, Pillow
  12.3.0, cv2 5.0.0, shapely 2.1.2, PyYAML, ruamel.yaml, requests, pyclipper
  1.4.0, onnxruntime 1.28.0, rapidocr 3.8.1 import. Real inference checks:
  `ort.InferenceSession('assets/model/skip.onnx')` loads in 0.4 s and exposes
  `images [1,3,416,416]`; RapidOCR initialized in 4.43 s and ran on
  `assets/screenshot/March7th.png` in 3.64 s (result only `['￥']` — this is a
  promotional screenshot, not a game frame, so timing is indicative only).
  Two failures: `ncnn` fails with `__emutls_get_address: symbol not found`;
  `psutil` fails because the cp312 wheel contains `_psutil_ohos` /
  `_psohos.py` and selects it only when `sys.platform == "ohos"`
  (`_common.py: OHOS = sys.platform == "ohos"`). A symlink/rename cannot fix
  `psutil` (`PyInit__psutil_linux` is absent); it needs an OHOS-platform
  interpreter or a small patch to select `_psohos`.

### Extension suffix and ELF note: why OHOS wheels work and PyPI musllinux wheels do not

OHOS wheels contain extension modules named
`*.cpython-314-aarch64-linux-ohos.so`; this interpreter searches
`*.cpython-314-aarch64-linux-musl.so`, `.abi3.so`, `.so`. Copying to `.so` is
enough, because `.so` is in `_imp.extension_suffixes()`.

PyPI musllinux wheels, by contrast, have the matching `-linux-musl.so` suffix
but fail with `ImportError: Error loading shared library ...: Permission denied`.
The cause is not ABI symbols or missing files: the loader requires the OHOS
identification note. `evidence/elf-note-diagnosis.txt` shows:

* OHOS wheel `ncnn.so` and our locally built extension contain
  `.note.ohos.ident` (owner `OHOS`, `NT_VERSION`).
* The PyPI musllinux ncnn wheel (also the lead's `poc/runtime/ncnn-local2`) has
  only `.note.gnu.build-id` / `.note.gnu.property`.
* Negative control: removing `.note.ohos.ident` from the working locally built
  `hello_ext` makes `import hello_ext` fail with the same `Permission denied`.
  The NEEDED libraries are all present (`libc.musl-aarch64.so.1` is satisfied
  by `/lib/ld-musl-aarch64.so.1`). Therefore musllinux wheels cannot be used on
  HarmonyOS without re-linking with the OHOS toolchain; rebuilding the three
  missing packages from source with OHOS clang is the sanctioned route.

This also settles the `ncnn` question from the lead: ncnn-local2's failure is
the missing `.note.ohos.ident`, not a missing dependency or extension suffix.

### Python 3.12 availability

`~/.harmonybrew/opt/python@3.12/bin/python3.12` is Python 3.12.16 (brew
`python@3.12 3.12.16_2`), installed by the lead during this study. It was not on
PATH initially (so the first probe missed it); `brew info python@3.12` now reports
it installed. The earlier `ls` showing only 3.14/3.15 predates that install. It
is a harmonybrew Linux-platform build (`sys.platform=linux`, SOABI
`cpython-312-aarch64-linux-musl`), so the same `--platform ohos_aarch64` (or
manual wheel extraction) + suffix-rename dance is required.

The cp312 wheel set from the mirror covers everything the Android app references:

* tested OK on this host with Python 3.12: numpy 2.5.4 (lead) / 2.4.6 (ours),
  Pillow 12.3.0, opencv-python-headless 5.0.0.93 (`cv2 5.0.0`), onnxruntime
  1.28.0, pyclipper 1.4.0, shapely 2.1.2, PyYAML 6.0.3, ruamel.yaml 0.19.1,
  requests 2.34.2, six/tqdm/omegaconf/colorlog, rapidocr 3.8.1 (pure Python);
* **ONNX OCR actually ran on a real device screenshot** (lead's
  `poc/runtime/py312/RESULTS.md`, artifacts `poc/runtime/ocr_*.png`):
  * full 3120×2080 screenshot: 92 lines, Chinese/URL/symbols correct; init
    ~4.2 s, first inference 38.5 s;
  * 1920×1080 crop: 48 lines, cold ~45 s, warm 15.0 s;
  * 1000×500 crop: 17 lines, cold 18.4 s, warm 7.8 s;
  * 600×300 crop: 9 lines, cold 7.9 s, warm 3.9 s.
  So availability is solved; **speed is not**. Whole-screen OCR at these speeds
  is unsuitable for interactive automation; ROI crops, smaller/mobile models,
  thread tuning, or Core Vision Kit / a faster backend are required;
* version changes vs. `Android/app/requirements.txt`: `onnxruntime 1.28.0`
  instead of 1.27.0 (mirror has 1.26.0/1.28.0), `ncnn 1.0.20260526` instead of
  1.0.20261020 (only build on the mirror; and it fails to load — see below);
* cp312 failures/caveats:
  * `ncnn` 1.0.20260526: `ImportError: Error relocating ... ncnn.so:
    __emutls_get_address: symbol not found`. Not needed for the ONNX OCR path;
  * `psutil` 7.2.2: the wheel contains `_psutil_ohos`/`_psohos.py` and selects
    it only when `sys.platform == "ohos"` (`_common.py: OHOS = sys.platform ==
    "ohos"`). Under this Linux-platform Python it imports `_pslinux` and fails;
    a symlink/rename cannot fix the module init name. The lead's note suggests
    either an OHOS-platform interpreter or a startup hack such as setting
    `psutil._common.OHOS = True` / patching the branch; this was not completed
    in this study.

A true OHOS-target CPython 3.12 (`sys.platform == "ohos"`) would accept the
mirror wheels natively and avoid the psutil caveat; the prior WorkBuddy
diagnosis (`~/WorkBuddy/2026-10-21-16-26-18/`) recorded such an environment
(OpenHarmony, Python 3.12.9, `sys.platform=ohos`) in October 2026, but it is not
present now. Building one from CPython source with OHOS clang was not attempted.

## 4. Shared-core import / run status on this host

Test command: `PYTHONPATH=poc/runtime/site-ohos:<repo> python3 ...` and the
3.12 equivalent. Results:

* With the natural `sys.platform == "linux"`, `import module.automation.automation`
  fails at `from module.game import ...` → `module.game.cloud` → `selenium`.
  `module/game/__init__.py` lines 9-19 branch on `sys.platform == "android"`;
  only that branch uses `AndroidWebCloudController` and avoids the desktop
  controller imports. On Android the APK also stages only `android_cloud.py`
  (not `cloud.py`).
* With `sys.platform = "android"` forced, the following import successfully on
  both 3.14 and 3.12 sites: `module.config`, `module.ocr`,
  `module.ocr.ncnn_engine`, `module.game.android_cloud`, `module.automation`,
  `module.screen.screen`, `tasks.daily.daily`. `.venv312` + `site-ohos312`
  additionally lets `rapidocr` import; ONNX Runtime 1.28.0, pyclipper, YOLO
  (skip.onnx, 0.4 s load) and real RapidOCR inference run (lead's results above).
* Consequently no full cloud task was executed here: OCR under 3.14 cannot
  initialize (missing pyclipper/onnxruntime/ncnn), no OHOS bridge/controller
  exists, and account use is out of scope. Under 3.12 the compute layer is proven on the device (as a normal host process,
  via RapidOCR/ONNX on a real screenshot); what remains is the platform branch,
  the OHOS controller/bridge, psutil adaptation and OCR performance tuning. The
  project's own `module.ocr.ocr` wrapper was not exercised end-to-end in this
  study; the proven OCR path is direct RapidOCR.

## 5. Thin bridge + Python elsewhere; interfaces and latency

### Bridge surface (already defined by the Python side)

`module/game/android_cloud.py` + `module/automation/webcloud_input.py` use this
host API (all synchronous JSON/bytes calls in Android, via Chaquopy):

* frames: `captureFrame(format="auto", quality=92, cropLeft, cropTop, cropWidth,
  cropHeight, preferSource, timeoutMs)` → `{ok, bytes, format(rgba|jpeg|png|webp),
  width, height, sourceWidth, sourceHeight, frameSeq}`; `preferSource=False`
  falls back to a window PixelCopy screenshot.
* input: `sendMouse(action, ...)` (`move`, `down`, `up`, `click`, `wheel`,
  `drag`; DOM or native mode), `sendKey(name, mode tap|down|up, holdMs, target
  native|dom)`, `sendRelativeMove(dx, dy)`, `releaseAllInputs()`.
* session/page: `getHostState()`, `ensurePageReady(...)`, `probePage(timeout)`
  (returns JSON with entryState, loggedIn, player, passportRect), `evalScript`,
  `setViewportMode`, `setClipboard`, `exitCloudGame`, `resetSessionState`,
  `clearLoginData`, `checkWebViewCompatibility`.
* task callbacks from Python to Kotlin, implemented by `_TaskLog`/`TaskRun`:
  `isCancelled()`, `log(timeMs, level, category, text, heading)`,
  `reportStep`, `reportSummary`, `reportProgress(json)`, `ocrStarting`,
  `ocrReady(ms)`, `cleaning`, pause state, game/cloud event callbacks.
* frame semantics: content is the cloud `<video>`/`<canvas>`; JS draws it into an
  offscreen canvas, reads `getImageData` RGBA (or encodes JPEG) and sends it over
  a WebMessage channel; Python converts RGBA via `PIL.Image.frombuffer` or JPEG/
  PNG via `PIL.Image.open`. The JS bridge is `assets/cloud/webkit_bridge.js`
  (macOS) / `Android/app/src/main/assets/webcloud/bridge.js` (Android, 94 KB).
  `logical` resolution is 1920×1080 (`pc_1080`).

A HarmonyOS bridge can reuse exactly these method signatures; input can be
dispatched with ArkWeb/ArkTS mouse/key events (or DOM events via JS), frames via
ArkWeb canvas capture + JS→native transfer. The Python controller only needs an
OHOS class implementing this surface.

### Latency budget (measured on the host; `evidence/bench-frame.txt`)

| operation | measured |
| --- | --- |
| raw 1920×1080 RGBA frame | 8,294,400 B (7.91 MiB) |
| raw frame over local socketpair (Python→Python) | median 8.67 ms (p95 10.0 ms) |
| PIL RGBA `frombuffer`+`convert("RGB")` | 15.8 ms (p95 17.5 ms) |
| cv2 RGBA→RGB | 3.3 ms |
| cv2 resize 1080p→540p | 1.7 ms |
| cv2 JPEG q92 encode / decode (random-noise worst case, 2.0 MB) | 27.1 ms / 41.8 ms |
| cv2 `matchTemplate` 80×160 over 1080p (uncorrelated noise, worst case) | 465 ms |
| RapidOCR (3.12 + ORT 1.28.0) on `assets/screenshot/March7th.png`, one text found | 3.64 s after 4.43 s init (smaller/simpler image than the lead's crops; timings differ by image size — both documented) |
| RapidOCR (3.12 + ORT 1.28.0), real 3120×2080 screenshot, 92 lines (lead) | init ~4.2 s, first inference 38.5 s |
| RapidOCR same image, 1920×1080 crop / warm (lead) | 15.0 s (48 lines) |
| RapidOCR same image, 1000×500 / 600×300 warm crops (lead) | 7.8 s (17 lines) / 3.9 s (9 lines) |

The automation loop is wait-driven (tens to thousands of ms between polls); it
does not need 60 fps. Same-process or local-socket RGBA is comfortable at 1080p;
over a network, send JPEG/WebP or only the crop/ROI needed (the Python API already
supports crop fractions and returns `(image, rect, scale)`). For remote deployment,
OCR on the far side adds RTT; WAN input RTT (~30-100 ms) is acceptable for a
bot. **OCR dominates**: on the real device screenshot above, whole-screen OCR is
far above the interactive budget, so a production loop must OCR only ROI crops,
possibly with a smaller model / tuned thread count, or move OCR to Core Vision
Kit / a remote service. These numbers are host measurements (the host is the
MatePad Edge itself, QXS-W10); ArkWeb capture/encode time and HarmonyOS IPC
overhead were not measured here.

### Chrome DevTools Protocol / browser control path

A browser-based path avoids ArkWeb embedding: if a Chromium-based browser on
HarmonyOS can be launched with `--remote-debugging-port`, Python can drive the
cloud page over CDP. The repo already has `module/automation/cdp_input.py`
(CDP-based input; excluded from the Android package) and a desktop
`cloud.py`/`webkit_bridge` architecture. With CDP:

* navigate/login normally in the browser; run the same JS bridge (`bridge.js`)
  via `Runtime.evaluate` to select the video/canvas and read frames;
* get frames via `Page.captureScreenshot` or a canvas `toDataURL`/ArrayBuffer
  protocol; dispatch trusted input via `Input.dispatchMouseEvent`,
  `Input.dispatchKeyEvent`, `Input.insertText`;
* only `websocket-client` + `requests` are needed on the Python side (both
  already install/serve fine here; no native OHOS wheels involved);
* caveats: needs a Chromium/DevTools endpoint available in the HarmonyOS
  environment (not verified in this task; the host has a browser-relay skill
  for 海泰浏览器, but whether it exposes CDP is untested), and the cloud page's
  pointer-lock/background behavior may need the repo's
  `DISABLE_POINTER_LOCK_SCRIPT`.

This is the lowest-effort PoC control path because it requires no ArkTS bridge
and keeps Python as an ordinary host process. The product path still needs the
ArkWeb HAP bridge.

### Embedding in a HAP, WASM/Pyodide, remote execution

* **Native CPython in HAP:** required for a self-contained consumer app. We
  found the OHOS clang/CMake toolchain, Python headers and `libpython3.14.so`
  for the host build, and built a loadable extension, but no Python-for-OHOS
  import library/SDK or Chaquopy-like bridge. The system/harmonybrew Python is
  not an app-embeddable artifact. The main work is: cross-build CPython (or
  obtain an OHOS build) with a matching ABI, package its stdlib/native modules,
  put it in the HAP, expose frames/input through an ArkTS N-API bridge, and
  validate app-sandbox permissions. Also every native wheel (numpy/cv2/
  onnxruntime/...) must match that exact build and link `libpython`. Not proven;
  estimate: days-to-weeks, not hours. (The app's own docs currently say native
  HarmonyOS NEXT cannot run the Android APK.)
* **WASM/Pyodide:** Pyodide wheels are wasm32 and cannot load OHOS ARM64
  extensions; would require a separate pure-WASM stack (no pyclipper/onnxruntime
  native wheels). Loading Pyodide + ONNX Runtime Web (wasm) inside ArkWeb for
  1080p OCR is slow and large; it is not a drop-in for this core. Not
  recommended beyond a demo.
* **Remote execution (thin bridge, Python elsewhere):** run the Python core and
  OCR on a PC/server with the full normal stack, and let the HAP/ArkWeb (or a
  CDP browser) act as the frame/input bridge. Same protocol as §5; network
  traffic is dominated by JPEG/ROI frames (~0.1-2 MB each) and OCR results.
  This is the shortest path to a working cloud automation MVP if on-device
  Python embedding or the three missing cp314 wheels are not solved, at the cost
  of a server dependency and account/network latency.

## 6. Recommendation and missing pieces

**Answer to "can the shared Python core run unmodified on the HarmonyOS
device?"** The compute stack now **runs on the device** under CPython 3.12.16 as
a normal host process — RapidOCR/ONNX recognized 92 Chinese lines on a real
screenshot (`poc/runtime/py312/RESULTS.md`). It is still not the *unmodified*
core: `module/game/__init__.py` must learn `ohos`, an OHOS
controller/bridge must be supplied, and the cp312 `psutil` wheel needs its
OHOS-backend selection adapted. CPython 3.14 is not viable for this core yet
(no cp314 OHOS wheels for `pyclipper`/`onnxruntime`/`ncnn`). In-HAP CPython
embedding remains unproven.

1. **Runtime for the MVP: host-side CPython 3.12.16 + cp312 OHOS wheels.**
   Install the mirror wheels (manual unzip or
   `install_ohos_wheels.sh`/manifest in `requirements-ohos-cp312.txt`), rename
   OHOS-suffixed extensions to `.so`, adjust the two pins (`onnxruntime 1.28.0`,
   `ncnn 1.0.20260526`) and skip ncnn (ONNX Runtime is proven). Add the psutil
   OHOS-backend adaptation (`_psutil_ohos`/`_psohos` when `sys.platform` is not
   `ohos`, or set `psutil._common.OHOS` before import). This is the fastest path
   to working cloud automation.
2. **Platform branch.** Add `ohos` to `module/game/__init__.py` (and any other
   `sys.platform == "android"` checks that gate the cloud controller, ncnn
   probes, paths, or `utils/platform` behavior), and add an OHOS cloud
   controller. A temporary host-test hack is `sys.platform = "android"` before
   imports; do not ship that.
3. **Bridge: ArkWeb HAP ↔ Python sidecar.** The corrected fastest architecture is
   an ArkWeb HAP that owns login, the cloud page, canvas frame capture
   (`bridge.js`) and input dispatch, exposing the §5 protocol (JSON/bytes over a
   local socket/WebSocket or shared memory) to the Python 3.12 sidecar process on
   the same device. Reuse the existing method signatures
   (`captureFrame`/`sendMouse`/`sendKey`/`sendRelativeMove`/`probePage`/...),
   `logical` 1920×1080, RGBA or JPEG frames, and the task callbacks. If ArkWeb
   bridging slips, a Chromium browser driven via CDP from host Python is an
   alternative (no ArkTS work, but depends on a CDP-capable browser on HarmonyOS).
4. **OCR performance before UX work.** At the measured speeds (15 s for a warm
   1080p crop, 38.5 s first 3120×2080 frame) whole-screen OCR per step is not
   acceptable. Start with ROI crops, parallel/thread settings, and a smaller
   model; evaluate HarmonyOS Core Vision Kit (ArkTS side, returning JSON text
   boxes) or remote OCR. The task layer mostly needs text + boxes; an OCR shim
   behind `module/ocr/ocr.py`'s interface can be swapped later.
5. **In-HAP CPython is a separate project.** No Python-for-OHOS embeddable
   SDK/library was found; harmonybrew Python is a host runtime. For a
   self-contained consumer HAP, cross-building CPython, bundling stdlib/native
   modules, an ArkTS N-API bridge and sandbox validation are still required.
   Until then, ship the host sidecar (PoC/PC) or a remote Python service.

**Recommended MVP architecture (corrected):** Python 3.12.16 core running as a
normal process on the HarmonyOS device with the cp312 wheel set and RapidOCR on
ONNX Runtime; the cloud page in an ArkWeb HAP that communicates frame/input with
the Python sidecar over a local protocol; ROI crops + JPEG for frames and
tunable OCR threading. This uses the proven compute stack, avoids the cp314
wheel gap and in-HAP embedding, and leaves only the platform branch, the OHOS
controller/bridge and performance tuning. A CDP browser or remote Python are
fallbacks; in-HAP CPython is the long-term product path.

## 7. Evidence index

| file | contents |
| --- | --- |
| `evidence/host-env.txt` | uname, python versions/SOABI, pip config/tags, toolchain, SDK, prior WorkBuddy note |
| `evidence/python312-search.txt` | `brew info python@3.12` (installed 3.12.16_2), available interpreters |
| `evidence/pypi-upstream-tags.txt` | upstream PyPI wheel tags for all pinned versions |
| `evidence/index/*.html` | raw simple-index pages fetched from the OHOS mirror |
| `evidence/ohos-index-install.txt` | cp314 mirror install attempts (platform override) |
| `evidence/ohos-site-install.txt` | cp314 canonical site build output |
| `evidence/ohos-import-check.txt` | first cp314 import test before suffix rename (shows linux-ohos vs linux-musl mismatch) |
| `evidence/ohos-site-imports.txt` | cp314 imports after suffix rename |
| `evidence/ohos312-install.txt` / `ohos312-imports.txt` | cp312 wheel installs and imports (onnxruntime/rapidocr OK; ncnn/psutil fail) |
| `evidence/pypi-musl-install.txt` | upstream musllinux wheel install attempt/output |
| `evidence/elf-note-diagnosis.txt` | `.note.ohos.ident` evidence and negative control |
| `evidence/import-scan-packaged.txt` | third-party imports of the exact 709 staged files (173 .py) |
| `evidence/import-scan-webcloud.txt` | broader seed scan (over-approximates desktop modules) |
| `evidence/bench-frame.txt` | 1080p frame processing and loopback-transfer timings |
| `poc/runtime/install_ohos_wheels.sh` | reproducible install+suffix helper |
| `poc/runtime/requirements-ohos-cp314.txt`, `requirements-ohos-cp312.txt` | tested mirror packages (and known gaps) |
| `poc/runtime/py312/RESULTS.md` | **lead's device proof:** Python 3.12.16 + cp312 OHOS wheels, real OCR timings (92 lines on 3120×2080 screenshot) |
| `poc/runtime/ocr_test.py`, `ocr_bench.py`, `ocr-*.png` | OCR test/bench scripts and crops from the real device screenshot |
| `poc/runtime/verify_runtime.py`, `bench_frame.py`, `hello_ext.c` | import checker, benchmark, toolchain smoke test |
| `poc/runtime/scan_packaged_imports.py`, `scan_imports.py` | import scanners |
| `poc/runtime/probe_host.sh`, `probe_elf_note.sh` | re-generate host/note evidence |

Note: `poc/runtime/.venv`, `.venv312`, `site-ohos`, `site-ohos312`,
`pypi-musl-site` and `site-ohos-sofix` are scratch artifacts; they can be
deleted/rebuilt with the scripts. No system Python or system packages were
modified; all installs were into `poc/runtime/`.
