# Embedded CPython 3.12 in a HarmonyOS HAP (embed-probe)

Status: **done and verified on device** (2026-12-20). CPython 3.12.16 starts inside the HAP,
imports numpy/Pillow/cv2/onnxruntime/rapidocr, runs RapidOCR on real frames, and can start
`harmony/python-bridge/run_cloud.py serve` with `psutil`/`selenium` available (see §6).

Deliverable for task-5. Date: 2026-12-20. Device: HUAWEI MatePad Edge QXS-W10, HarmonyOS
7.0.0.130 / API 26, aarch64, hdc `127.0.0.1:45037`; bundle `com.dshremote.app` (debug signing
materials reused from `poc/arkweb-probe`, which was not modified).

## 1. What is here

| path | what |
| --- | --- |
| `poc/embed-probe/` | standalone Stage-model ArkTS project (entry module) with the NAPI module that embeds CPython |
| `poc/embed-probe/entry/src/main/cpp/napi_init.cpp` | NAPI bridge: loads libpython, PyConfig init, worker thread, GIL, stdio mirror, status |
| `poc/embed-probe/entry/src/main/cpp/CMakeLists.txt` | builds `libentry.so`; Python 3.12 headers vendored under `cpp/include/python3.12` |
| `poc/embed-probe/entry/src/main/cpp/types/libentry/` | `index.d.ts` / oh-package declaration consumed by ArkTS |
| `poc/embed-probe/scripts/build-payload.py` | assembles runtime payload + HAP native lib dir from the host Python 3.12 + OHOS wheel site |
| `poc/embed-probe/scripts/elf_rename.py` | gives bundled shared libs private SONAMEs and neutralizes RPATH (see §5) |
| `poc/embed-probe/src-python/` | `embed_bootstrap.py` (lib-dir finder + runner) and stage scripts |
| `poc/embed-probe/entry/libs/arm64-v8a/` | generated: `libpython3.12.so.1.0`, `libintl`, all Python extension modules + deps, `python-payload.zip` |
| `poc/embed-probe/entry/build/default/outputs/default/entry-default-signed.hap` | signed HAP |
| `poc/embed-probe/scripts/verify-hap.py` | post-build check: NEEDED closure + LOAD alignment of every packaged lib |
| `poc/embed-probe/scripts/device-test.sh` | install + run one stage + print status/output |
| `poc/embed-probe/evidence/` | captured device outputs (`py-proof.txt`, `py-console.log`, ...) |
| `poc/embed-probe/dist/` | final signed HAPs: `embed-probe-lean-d51c002dfab7ffd4.hap` (216.5 MB) and `embed-probe-with-workspace-6103aa80dfd98cd5.hap` (239.3 MB, includes `harmony/m7a/runtime-extra` for the serve proof) + manifests |
| `poc/embed-probe/extra/` | optional overlay dir copied into the payload (`EMBED_EXTRA_DIR` overrides) |

The runtime source of truth:
- libpython: `/storage/Users/currentUser/.harmonybrew/Cellar/python@3.12/3.12.16_2/lib/libpython3.12.so.1.0`
- stdlib: same Cellar `lib/python3.12` (trimmed: no `test/`, `idlelib/`, `tkinter/`, `ensurepip/`,
  `lib2to3/`, `pydoc_data/`, `unittest/`, `venv/`, no `config-3.12-*`, no `site-packages`)
- site-packages source: `poc/runtime/py312/site` (numpy 2.5.4, Pillow 12.3.0, opencv-python-headless
  5.0.0.93, onnxruntime 1.28.0, rapidocr 3.8.1, shapely, pyclipper, ...), supplemented with
  pure-Python `urllib3/certifi/idna/charset_normalizer` from `poc/runtime/site-ohos312` and
  `antlr4` (requests/rapidocr deps); ncnn, selenium, psutil are intentionally omitted.

## 2. Build & run

```bash
cd poc/embed-probe
python3 scripts/build-payload.py          # stage stdlib/site, flatten native libs, write zip + PayloadMeta.ets
devecocli build                           # builds libentry.so + HAP, signs with reused debug config
python3 scripts/verify-hap.py             # checks NEEDED closure + LOAD congruence in the HAP
hdc -t 127.0.0.1:45037 install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc -t 127.0.0.1:45037 shell aa force-stop com.dshremote.app
hdc -t 127.0.0.1:45037 shell aa start -a EntryAbility -b com.dshremote.app --ps m7a_stage stage_proof.py
# while running: switch stages on the same runtime (onNewWant -> runPython)
hdc -t 127.0.0.1:45037 shell aa start -a EntryAbility -b com.dshremote.app --ps m7a_stage stage_imports.py
hdc -t 127.0.0.1:45037 shell aa start -a EntryAbility -b com.dshremote.app --ps m7a_stage stage_ocr.py

# payload with the host-lab workspace overlay (repo + python-bridge) + serve proof:
EMBED_EXTRA_DIR=/storage/Users/currentUser/march7thassistant-hmos/harmony/m7a/runtime-extra \
  python3 scripts/build-payload.py && devecocli build
# then: --ps m7a_stage stage_cloud_serve.py
```

`m7a_stage` is a Want string parameter stored by `EntryAbility` into `filesDir/m7a-stage.txt`
(overwritten on every launch; absent → `stage_proof.py`). The page polls that file: while the
app is running, another `aa start ... --ps m7a_stage <stage>` triggers `onNewWant` → file
rewrite → `libentry.runPython(...)` on the **existing** Python runtime (no restart). This is how
the worker-thread/GIL path was validated (`pid` unchanged: proof → imports → OCR → `__stop__`).
Stage scripts live in `<filesDir>/python/app/`: `stage_proof.py`, `stage_imports.py`,
`stage_ocr.py`, `stage_info.py`, `stage_ext.py`, `stage_bridge.py` (psutil/selenium probe),
`stage_cloud_serve.py` (starts `run_cloud.py serve` from a workspace overlay). On device:

```bash
hdc -t 127.0.0.1:45037 shell "cat /data/app/el2/100/base/com.dshremote.app/haps/entry/files/py-proof.txt"
# and py-status.json / py-console.log / py-imports.txt / py-ocr.txt / py-fault.log
hdc -t 127.0.0.1:45037 shell "hilog -x | grep PYEMBED"
```

Note: `hdc shell` cannot read `/data/storage/el2/...`; the `/data/app/el2/100/base/<bundle>/haps/entry/files/`
alias is readable for our app's files (same files, different mount view).
The app's own paths at runtime are `filesDir=/data/storage/el2/base/haps/entry/files` and
`libDir=/data/storage/el1/bundle/libs/arm64` (obtained via `dladdr` in native code).

## 3. Runtime layout

### HAP native lib dir (`libs/arm64-v8a/`, extracted to `/data/storage/el1/bundle/libs/arm64`)
- `libpython3.12.so.1.0` (unstripped, 6,904,720 B) + `libintl.so.8`
- all Python C extension modules as **flat** `.so` files (from the wheel site and stdlib
  `lib-dynload`; e.g. `_multiarray_umath.so`, `cv2.abi3.so`, `_imaging.so`,
  `onnxruntime_pybind11_state.so`, `zlib.cpython-312-aarch64-linux-musl.so`)
- every shared-library dependency, flattened and renamed (see §5)
- `python-payload.zip` (lean: 43.0 MB compressed / 78.2 MB extracted / 3,033 files; with the
  `harmony/m7a/runtime-extra` overlay: 65.7 MB / 108.1 MB / 3,990 files)

The lean HAP is **216.5 MB** signed: 165 native files (168.7 MB) + `python-payload.zip` (43.0 MB).
`nativeLib.debugSymbol.strip=false` (stripping would shrink the HAP but breaks wheel libs, §5.2).
Byte-identical unreferenced duplicate libs (e.g. `libavcodec.so.62.28.101` next to
`libavcodec.so.62`) are dropped by the builder. `psutil` and `selenium` are included because
the host-lab bridge imports them when `M7A_LIGHT_GAME` is not set (§5.6).

### App files dir (`/data/storage/el2/base/haps/entry/files`)
```
python/
  lib/python3.12/            stdlib (pure Python + encodings, json, etc.)
  lib/python3.12/site-packages/  third-party pure Python + OCR models
  app/                       stage scripts + test images (+ optional overlay: repo/, harmony/)
  .payload-id                sha256 prefix of python-payload.zip; mismatch => wipe + re-extract
py-status.json               {"state","message","script","elapsed_ms","error",...}
py-console.log               mirrored Python stdout/stderr
py-proof.txt / py-imports.txt / py-ocr.txt / py-info.txt / py-ext.txt / py-fault.log
```
Extraction uses ArkTS `zlib.decompressFile(libDir + "/python-payload.zip", filesDir + "/python")`.
The payload zip is shipped in the **HAP lib dir** (not rawfile) on purpose: `zlib.decompressFile`
only accepts real paths, and `entry/libs/arm64-v8a/` is the one directory where we can ship a
file that the app can read as a path but cannot tamper with. `nativeLib.collectAllLibs=true` makes
hvigor package non-`.so` files there.

## 4. Embedding design (NAPI)

`napi_init.cpp` exports (see `types/libentry/index.d.ts`):

```ts
export interface PyResult { ok: boolean; message: string; }
export const getLibDir: () => string;
export const startPython: (filesDir: string, scriptPath: string, envJson: string) => PyResult;
export const runPython: (scriptPath: string, envJson: string) => PyResult;
export const stopPython: () => PyResult;
export const getStatus: () => string;   // raw py-status.json
export const getLog: () => string;      // tail of py-console.log
```

- `startPython` spawns a **dedicated owner thread**; the ArkTS UI thread never blocks. The thread
  `dlopen`s `<libDir>/libpython3.12.so.1.0` with `RTLD_NOW|RTLD_GLOBAL`, resolves the PyConfig API
  with `dlsym` (no link-time dependency on libpython), and initialises with:
  - `PyConfig_InitIsolatedConfig` (`isolated=1`, `use_environment=0`, `user_site_directory=0`,
    `install_signal_handlers=0`) + `PyPreConfig` `utf8_mode=1`;
  - `home = <filesDir>/python`, `program_name = python3`, `write_bytecode=1`, `site_import=1`;
  - explicit `module_search_paths`: `.../python/lib/python3.12`, `.../lib-dynload` (empty; the
    extensions live in the HAP lib dir), `.../lib/python3.12/site-packages`;
  - `argv = ["python3"]`.
- The first script runs on the owner thread; after it finishes the owner calls `PyEval_SaveThread()`
  and waits on a condition variable (keeps the main thread state alive). Status contract:
  native writes `ready` once the interpreter is initialized and before the first script starts;
  the Python runner then writes `running` and `ok`/`error`. A long-running first script
  (`run_cloud.py serve`) therefore leaves the status at `running` (and `runPython` is not
  available until the first script returns — do not expect to queue stages while serve runs).
- Subsequent `runPython` calls spawn short worker threads that take the GIL with
  `PyGILState_Ensure`, call `embed_bootstrap.run_script(scriptPath, envJson)`, and release it.
  Script runs are serialized by a mutex. `stopPython` lets the owner restore the thread state and
  call `Py_FinalizeEx`.
- `embed_bootstrap.run_script` (pure Python, in site-packages) catches exceptions and writes
  `py-status.json`; it merges the caller's `envJson` into `os.environ` (e.g. `M7A_DATA_DIR`,
  `M7A_HOST_URL`, `M7A_HOST_TOKEN`, `M7A_CONTROL_PORT`), ensures writable `TMPDIR`/`HOME` under
  filesDir, and executes the script with `runpy.run_path(run_name="__main__")`.
- **Extension finder**: `embed_bootstrap` appends a `sys.meta_path` finder that maps any extension
  module basename to `<libDir>/<basename>.so` (also `.abi3.so`, `.cpython-312-aarch64-linux-musl.so`,
  ...). This is required because package dirs contain only `.py`/data, while all `.so` are flat in
  the HAP lib dir. The spec must carry `origin=<path>` (without it CPython raises
  `TypeError: bad argument type for built-in operation`). `cv2/config-3.py` is patched to add
  `PYEMBED_LIBDIR` to `PYTHON_EXTENSIONS_PATHS`, because cv2's bootstrap re-imports the native
  `cv2` module and needs the flat lib dir on that temporary path.
- **stdio mirror**: before initialisation, native code `dup2`s fd 1/2 onto a pipe; a logger thread
  forwards lines to hilog (tag `PYEMBED`, prefix `py> `) and to `filesDir/py-console.log`.
- **Environment**: native sets `PYEMBED_LIBDIR`, `PYEMBED_FILES_DIR`, `PYEMBED_HOME`; ArkTS passes
  app env through the `envJson` argument. Nothing host-specific (harmonybrew paths) is required at
  runtime except constants baked into `libpython`'s RUNPATH, which is neutralized/packaged (§5).
- Writable dirs: `filesDir/tmp`, `filesDir/home` (created by bootstrap); cwd is `/` (appspawn),
  `sys.executable` is empty, `sys.platform == "linux"`, `SOABI cpython-312-aarch64-linux-musl`.
- **psutil on the embedded runtime**: the OHOS wheel only has `PyInit__psutil_ohos`; psutil
  selects it through `psutil._common.OHOS`, which is False on `sys.platform == "linux"`.
  `embed_bootstrap.run_script` pre-seeds the `psutil` stub + `_common.OHOS=True` before every
  script, so `import psutil` uses the OHOS backend via the lib-dir finder. The bridge's own
  `install_psutil_shim()` then sees `"psutil" in sys.modules` and returns `"already-loaded"`.
  Without the preseed the bridge shim raises because it looks for `_psutil_ohos*` inside the
  package dir, while in this HAP the extension lives in the lib dir.

## 5. Hard-won findings

### 5.1 Loading `.so` from the app sandbox is impossible
`dlopen("/data/storage/el2/base/haps/entry/files/probe.so")` is rejected by the linker namespace
(`check ns accessible failed namespace=moduleNs_default` …) and the OHOS musl then **SIGSEGVs**
inside `dlopen_impl`. Only the HAP native lib dir works: libs packaged in `entry/libs/.../*.so`
are extracted by the installer to `/data/storage/el1/bundle/libs/arm64` and load fine by name or
absolute path, and their `DT_NEEDED` dependencies are found there. Hence the architecture: all
native code in the HAP lib dir, all Python/data extracted to filesDir.

### 5.2 Do NOT let hvigor strip prebuilt Python/wheel libraries
OHOS wheel `.so` files carry a 64K-aligned LOAD segment at vaddr 0x20000 containing
`.note.ohos.ident` + `.dynsym` + `.dynstr`. `DoNativeStrip` (hvigor's llvm-strip) removes debug
sections and shrinks this segment's `p_offset` (e.g. 0x10000 -> 0xf870) without preserving
`p_offset % p_align == p_vaddr % p_align`. The app's musl then maps the wrong bytes and **crashes
in `find_sym2` inside `dlopen_impl` with no useful log** (`SIGSEGV(SEGV_MAPERR) @ NULL`, fault
frames `find_sym2 -> run_loadtasks -> dlopen_impl`). The same files load fine on the host.
This matches an [Okular-on-HarmonyOS port write-up](https://ai6s.net/6b24133840858c2d8822cfac.html)
("hvigor 的 llvm-strip … 破坏 patchelf 改过的 LOAD 段对齐，musl dlopen 读到错地址、find_sym2 崩溃且无日志").
Fix: `entry/build-profile.json5` → `buildOption.nativeLib.debugSymbol.strip = false`; verify by
checking LOAD congruence of an extracted HAP lib (`p9bz2.so.1.0`: 0x10000/0x20000).
Harmonybrew-built libs lack that segment layout, which is why they loaded even when stripped —
a misleading early observation.

### 5.3 Private SONAMEs for bundled libraries
Even with the strip fix, shipping libraries whose SONAME collides with already-loaded system libs
(e.g. `libz.so.1`, `libssl.so.3`, `libjpeg.so.62`, ...) is risky, and HAP lib-dir copies can
interpose symbols into system libraries. `elf_rename.py` renames every bundled shared library
`libX` → `p9X` and rewrites `DT_NEEDED`/`DT_SONAME` references (in place in `.dynstr`; `p9` is one
byte shorter than `lib`, so it always fits). Python extension modules keep their filenames (the
finder imports them by module name) but their `DT_NEEDED` entries are rewritten too. `libpython`
keeps its name and SONAME (`libpython3.12.so.1.0`) because extension modules depend on it. Turn
this off only if you know the symbols match the system copies. Before this, the host Python
binary could not even start when the HAP libs dir was on `LD_LIBRARY_PATH` for the same reason.
(An earlier iteration also accidentally renamed libpython's SONAME; do not do that.)

### 5.4 Wheel-bundled vs harmonybrew dependencies
Early in debugging, the wheel's `libz.so.1` crashed on load while harmonybrew's zlib loaded.
That difference was actually the strip bug (§5.2): harmonybrew's libs lack the affected 64K
segment layout, wheel libs do not. With stripping disabled, both load. The builder still
prefers harmonybrew's `libz.so.1`/`libz.so` (matching the stdlib `zlib` extension's build) and
keeps a NEEDED-closure check (everything resolved or explicitly system); all other shared
libraries come from the OHOS wheels unless harmonybrew supplies the same SONAME.

### 5.5 Other observations
- `libintl.so.8` is required by libpython and nearly every extension; it lives in the HAP lib dir
  and resolves automatically (no preload needed).
- `libpython` is loaded with `RTLD_GLOBAL`; extensions' `NEEDED libpython3.12.so.1.0` then
  resolve via the already-loaded library.
- `onnxruntime`'s `onnxruntime_pybind11_state.so` is self-contained; `libonnxruntime.so.1.28.0`
  and `libonnxruntime_providers_shared.so` are NOT required for CPU inference (the only effect of
  dropping them is a harmless "Init provider bridge failed" warning) — saves ~32 MB.
- The wheel site lacks `urllib3/certifi/idna/charset_normalizer`; pulled from
  `poc/runtime/site-ohos312`. `charset_normalizer`'s mypyc modules (`md.so`, `cd.so`,
  `ada92cb5d92a588d1b93__mypyc.so`) are needed and are shipped as libs.
- `ncnn` is excluded (its cp312 wheel is broken); `psutil`/`selenium` are included (§5.6).
  requests' pure-Python deps and `antlr4` were supplemented as described above.
- Payload zip extraction took ~1.7 s for the 43 MB lean payload on a payload-id change (cold,
  measured from hilog; includes deleting the old `python/` tree). The 39 MB earlier build took
  ~0.9 s.
- Python init after dlopen took ~175 ms on device; proof stage ran in ~60-80 ms.
- `verify-hap.py` caught the strip bug class and now guards every build (LOAD congruence + NEEDED
  closure, including `libohhidebug.so`/`libohbattery_info.so` used only by psutil's OHOS ext).

### 5.6 psutil / selenium / `run_cloud.py serve` in the embedded runtime
- `selenium 4.44.0` and `psutil 7.2.2` import in-app (`stage_bridge.py`): psutil reports backend
  `psutil._psohos`, cpu_count 16; selenium's `webdriver` imports. The host-lab bridge can also use
  its new `M7A_LIGHT_GAME=1` mode, which stubs `module.game` and avoids both packages.
- `harmony/python-bridge/run_cloud.py serve` was started **inside the HAP** from a payload built
  with `EMBED_EXTRA_DIR=harmony/m7a/runtime-extra` overlaid (their `app/repo` +
  `app/harmony/python-bridge` extracted to `<filesDir>/python/app/`). `stage_cloud_serve.py`
  resolves the workspace, sets M7A defaults, and runs the real `run_cloud.py serve` with
  `runpy`. Evidence (`evidence/py-console.log`, `evidence/py-bridge.txt`, control server output):
  - `[embed] psutil OHOS backend enabled for embedded runtime`
  - `control_url: http://127.0.0.1:<port>` (ephemeral port in the probe because the ArkTS
    `envJson` sets `M7A_CONTROL_PORT=0`; the final app should pass `17892`);
  - `[logs] 共享核心已加载：repo=<filesDir>/python/app/repo，沙箱数据目录=<filesDir>，宿主=http://127.0.0.1:0`
    (the probe's `envJson` intentionally sets placeholder HOST_URL/CONTROL_PORT; in the final app
    pass the real host-lab URL/token/port and `M7A_DATA_DIR=<filesDir>/data`);
  - `GET /status` and `GET /logs` on the in-app control port returned JSON (`state: waiting_host`
    with the placeholder host, `host_unreachable`; the app process stayed alive and preloaded
    RapidOCR with `force_onnx`).
  With the final app's real `M7A_HOST_URL=http://127.0.0.1:17891` + token (host and Python in the
  same foreground HAP), the bridge sees the host. (Our probe cannot prove the host-connected path
  because host-lab's server stops when backgrounded; the Python side is proven independent of it.)
- Note the env precedence: values passed in `envJson` from ArkTS win over the stage script's
  `setdefault` defaults (our probe passes placeholders).

## 6. Device results (final lean HAP, 2026-12-20, QXS-W10)

All runs are in-app with `com.dshremote.app`, HAP `dist/embed-probe-lean-d51c002dfab7ffd4.hap`
(sha256 `f77ac9bc3e397e391f98f5952b7b1e6803427451e86c22877860d6209868c3a8`), no companion process,
and no cloud-page interaction.

| step | result |
| --- | --- |
| Python start | CPython 3.12.16 (`Clang 15.0.4`), `sys.platform=linux`, machine aarch64, prefix `<filesDir>/python`, cwd `/`, executable empty; starts on the NAPI owner pthread (~175 ms after libpython dlopen) |
| proof | `py-proof.txt` written, ~66 ms; `sys.path` = app, stdlib, lib-dynload, site-packages; meta_path has `_LibDirFinder(<HAP lib dir>)` |
| imports (fresh launch stage, 2.2–2.3 s) | numpy 2.5.4 422–491 ms, PIL.Image 12.3.0 133–154 ms, cv2 5.0.0 35–37 ms, onnxruntime 1.28.0 69–70 ms, shapely 2.1.2 81–82 ms, pyclipper 1.4.0 5 ms, yaml 6.0.3 82 ms, ruamel.yaml 0.19.1 195 ms, requests 2.34.2 520 ms, websocket 1.9.2 34 ms, rapidocr 3.8.1 525–593 ms; RSS 242 MB |
| OCR (fresh launch) | 600×300 bundled image, 9 lines recognized (same text/scores as host): import 0.53 s, init 0.283 s, infer 4.364 s, RSS 274 MB, stage 5.19 s |
| OCR on running runtime (`runPython` after proof/imports, same pid) | init 0.277–0.368 s, infer 4.22–4.59 s, RSS 345–353 MB, stage 4.50–4.96 s |
| worker/GIL path | proof → `aa start --ps m7a_stage stage_imports.py` → `stage_ocr.py` on the same pid (56726); status `ok`; `__stop__` → status `stopped` ("python finalized"), app still alive |
| psutil/selenium | psutil 7.2.2 backend `psutil._psohos` (8 ms), selenium 4.44.0 webdriver (8 ms) |
| `run_cloud.py serve` (overlay HAP) | starts in-app, psutil preseed active, shared core loaded from extracted repo, OCR force-ONNXRuntime, in-app control server answered `/status`+`/logs`; state `waiting_host` only because probe env had placeholder host |
| payload extraction | ~1.7 s for 43 MB on id change (old tree removed), via `zlib.decompressFile` |

Evidence: `poc/embed-probe/evidence/` (`py-proof.txt`, `py-imports.txt`, `py-ocr.txt`,
`py-status.json`, `py-console.log`, `py-fault.log`, `py-bridge.txt`, `hap-sha256.txt`),
Note `py-bridge.txt` and the serve log lines came from
the overlay HAP (`dist/embed-probe-with-workspace-6103aa80dfd98cd5.hap`, sha256
`dafcf5e70bbba2b48865f86e7fed93dd34c510bb0295edf78bae669aad66b856`); the final installed app is
the lean HAP.

## 7. Known limitations / next steps
- HAP is large (216.5 MB lean): no debug stripping (§5.2); site-packages still includes numpy
  tests, onnxruntime tools/transformers, non-mobile RapidOCR models, selenium; duplicate
  full-versioned libs are dropped but could be trimmed further with a realign-aware pre-strip.
- `stopPython` finalizes CPython; there is no re-initialization in the same process (restart the
  app). The first script runs on the owner thread: if it is a long-running server, `runPython`
  can only be used after it returns and `stopPython` is not observed until it returns.
- `sys.platform == "linux"` (harmonybrew build). The psutil preseed handles psutil's OHOS backend;
  code that branches on `sys.platform == "ohos"` itself still needs its own handling, and ncnn is
  unavailable (ONNX Runtime only).
- No `subprocess`/`os.fork`: apps cannot exec; the automation logic must stay in-process or use
  the ArkWeb host bridge.
- `sys.executable` is empty; some packages that shell out to `sys.executable` will not work.
- Temp/home dirs redirect into filesDir; TMPDIR/HOME are best-effort via `os.environ`.
- The app owns bundle `com.dshremote.app`; the final host-lab app (`com.hm.hsrguide`) should copy
  the runtime pieces below.

## 8. Integrating with host-lab (`com.hm.hsrguide`)

Copy from `poc/embed-probe`:
1. `entry/src/main/cpp/` (NAPI module, CMakeLists, vendored Python headers, `types/libentry/`).
2. `src-python/` and `scripts/` (payload builder, ELF renamer, HAP verifier).
3. `entry/libs/arm64-v8a/` (generated; rebuild with `python3 scripts/build-payload.py`).
4. `entry/src/main/ets/payloadmeta/PayloadMeta.ets` (generated PAYLOAD_ID).
5. The ArkTS glue in `entry/src/main/ets/pages/Index.ets`:
   - `ensurePayload()`: compare `filesDir/python/.payload-id` with `PAYLOAD_ID`, `removeTree()` the
     old `filesDir/python`, `zlib.decompressFile(libDir + '/python-payload.zip', filesDir + '/python')`,
     write the marker. `libDir = libentry.getLibDir()`.
   - `boot()`: `libentry.startPython(filesDir, filesDir + '/python/app/<stage>.py', JSON.stringify(env))`.
   - `refresh()`: poll `libentry.getStatus()` / `libentry.getLog()` (500 ms) for UI.
   - `runStage()`: `libentry.runPython(...)` for later stages on the same runtime.
6. `entry/oh-package.json5`: add `"libentry.so": "file:./src/main/cpp/types/libentry"`.
7. `entry/build-profile.json5`: add `externalNativeOptions` + `nativeLib.collectAllLibs=true` +
   `nativeLib.debugSymbol.strip=false` (as in embed-probe), `deviceTypes` includes tablet/phone.
8. `EntryAbility`: optionally read `want.parameters['m7a_stage']` and write
   `filesDir/m7a-stage.txt` (embed-probe does this; it makes device tests scriptable without UI).

Runtime contract for the host bridge (verified in-app, §5.6 and §6):
- **Env is data, not baked-in.** Pass from ArkTS via the third argument of `startPython`:
  ```ts
  const env: Record<string, string> = {
    'M7A_HOST_URL': 'http://127.0.0.1:17891',
    'M7A_HOST_TOKEN': 'm7a-hostlab-dev-token-20261220',
    'M7A_CONTROL_PORT': '17892',
    'M7A_DATA_DIR': filesDir + '/data',
    'M7A_WORKSPACE': filesDir + '/python/app',       // runtime-extra overlay layout
    'M7A_LIGHT_GAME': '1',
    'M7A_ECHO_LOG': '0'
  };
  libentry.startPython(filesDir, filesDir + '/python/app/harmony/python-bridge/run_cloud.py',
                       JSON.stringify(env));
  ```
  `envJson` keys are merged into `os.environ` before the script starts and override defaults.
  `M7A_WORKSPACE` must contain `repo/` (with `assets/config/version.txt`,
  `Android/app/src/main/python/android_task.py`, module/tasks/utils/assets) and
  `harmony/python-bridge/` (`run_cloud.py` + `m7a_bridge/`). The embedded interpreter's
  site-packages and lib-dir finder are already on `sys.path`; `M7A_PY_SITE` is not needed
  (`bootstrap.default_paths()` merely checks `workspace/poc/runtime/py312/site`, skips it when
  absent, and `prepare_runtime()` adds `repo/` at `sys.path[0]` and chdirs to it).
  `M7A_REPO_DIR` / `M7A_ANDROID_TASK` override the derived repo paths if needed.
- **Overlay**: put `runtime-extra/app/...` content in `extra/` (or pass
  `EMBED_EXTRA_DIR=/.../harmony/m7a/runtime-extra`) before `scripts/build-payload.py`. It is
  copied into the zip root, so `app/repo` + `app/harmony/python-bridge` extract to
  `<filesDir>/python/app/...`. Then `M7A_WORKSPACE=<filesDir>/python/app` (or
  `<filesDir>/python/workspace` if staged there; `stage_cloud_serve.py` probes both).
  Do not put `.so` in the overlay: all native code must go through the HAP lib dir.
- **Starting serve**: run `run_cloud.py` (no args, or `serve`) via `startPython` with the env
  above. It prints `control_url:`, `control_token_required:`, `host_url:` to stdout (mirrored
  to hilog/py-console.log), binds the control port and serves `/status /logs /probe /start ...`.
  Its loading phase takes ~5–8 s (imports + forced-ONNX OCR warmup) on the device. It is a
  long-running first script: native status stays `running`; `runPython` / `stopPython` are not
  useful while it runs (kill the app process to stop). Start the host-lab ArkWeb host in the
  **same foreground HAP** (the combined final app), since the standalone host-lab server stops
  when backgrounded.
- Scripts communicate via `py-status.json` (state: ready/running/ok/error; message, script,
  elapsed_ms, error) and their own output files; stdout/stderr are mirrored to hilog
  (`PYEMBED` tag, `py> ` prefix) and `filesDir/py-console.log`.
- NAPI calls never block the UI thread: `startPython` only spawns the owner thread; `runPython`
  returns as soon as the worker is queued. `stopPython` finalizes CPython (no re-init in the
  same process). The running app picks up new `m7a_stage` Want params through `onNewWant` →
  `m7a-stage.txt` → `runPython` (optional probe convenience).
- Do not add native code that links libpython at build time; keep using `dlopen` + `dlsym`.
- Keep all `.so` in the HAP lib dir and all `.py`/data under filesDir; never copy `.so` into
  filesDir (dlopen there is rejected and crashes the linker, §5.1).
- **Runtime files to copy into `harmony/m7a`**:
  1. `entry/src/main/cpp/` — `napi_init.cpp`, `CMakeLists.txt`, `types/libentry/`, `include/python3.12/`.
  2. `entry/libs/arm64-v8a/` — `libpython3.12.so.1.0`, `libintl/p9intl`, 113 Python extension modules,
     51 `p9*` shared libs, `python-payload.zip` (216.5 MB HAP's native part).
  3. `scripts/build-payload.py`, `scripts/elf_rename.py`, `scripts/verify-hap.py`,
     `scripts/device-test.sh`, `src-python/` (bootstrap + stages).
  4. Generated `entry/src/main/ets/payloadmeta/PayloadMeta.ets`.
  5. ArkTS glue (`ensurePayload`, recursive `removeTree`, `startPython`, `runPython`, `getStatus`,
     `getLog` polling, `onNewWant` stage switch) from `entry/src/main/ets/pages/Index.ets`, and the
     `EntryAbility` helper for `m7a_stage`.
  6. `entry/oh-package.json5`: `"libentry.so": "file:./src/main/cpp/types/libentry"`;
     `entry/build-profile.json5`: `externalNativeOptions` + `nativeLib.collectAllLibs=true` +
     `debugSymbol.strip=false`; `entry/src/main/module.json5`: INTERNET permission.
  Then build the payload with `EMBED_EXTRA_DIR=harmony/m7a/runtime-extra`, run
  `devecocli build` and check with `python3 scripts/verify-hap.py`.
- The exact tested HAPs are in `poc/embed-probe/dist/`; the **lean** one
  (`embed-probe-lean-d51c002dfab7ffd4.hap`) is installed on the device at hand-off, the
  **overlay** one (`embed-probe-with-workspace-6103aa80dfd98cd5.hap`) is the serve proof.
