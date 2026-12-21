# Python adapter: shared cloud controller over the ArkWeb host HTTP API

Task: task-7. Deliverable written 2026-12-20 by `python-adapter`.
Workspace: `/storage/Users/currentUser/march7thassistant-hmos`.
Repo baseline: March7thAssistant `d6dc741` (`repo/`; untouched — `git status` clean).
Code: `harmony/python-bridge/`. Usage details: `harmony/python-bridge/README.md`.
Host protocol: `harmony/HOST-PROTOCOL.md` (host-lab 0.1.0).

## 1. Summary

The shared Python cloud automation core now runs on the host CPython 3.12.16 and
drives the ArkWeb host HAP over its loopback HTTP API instead of Chaquopy/Kotlin
or Selenium/PySide6. Approach chosen: **reuse `AndroidWebCloudController` +
`AndroidWebCloudInput` + `android_task.py` unchanged**, and implement the Kotlin
`WebCloudHost` and `TaskRun` surfaces in Python over HTTP.

Delivered and verified (no account login, no cloud time):

* Login-gated controller: `/probe` must report `loggedIn: true` (and an
  `entryState`) before any task starts; while logged out Python only polls
  `/status` + `/probe` and never calls `/eval`, `/bridge` or `/capture`. Verified
  against the mock host and the **real host-lab login page** (host log evidence).
* One-task worker with a loopback control HTTP server (`/status`, `/start`,
  `/stop`, `/pause`, `/resume`, `/logs`, `/probe`) started before the core
  finishes loading; environment-driven so the embedded HAP can launch it.
* Real `android_task.run(run_mode="WEBVIEW_CLOUD")` path exercised end-to-end
  against the mock host: settings validation, OCR init, controller attach,
  lobby→queue→game transitions, first-frame capture, step/summary callbacks,
  finish_run/stopGame, state restoration. Steps: `ROUTINE` (real composite
  orchestration), `DAILY` (real single-task path + safe preset), `POWER` (safe
  settings/preset validated; task body stubbed in the mock test).
* Screenshot retrieval + OCR on a real 1920×1080 game frame
  (`poc/login-session/ingame-frame.jpg`): 12 lines, Chinese text recognized;
  RapidOCR/ONNX only (ncnn skipped).
* 27-test suite under `harmony/python-bridge/tests/`, runnable with
  `harmony/python-bridge/run_tests.sh` (~55 s).

Not verified (cannot be without the user's login / cloud time):

* Real post-login ArkWeb game stage (WebRTC video + real `/capture` inside
  ArkWeb + synthetic input accepted by the game) — host-lab has only validated
  the login page and synthetic frame pipeline.
* A real DAILY/POWER/ROUTINE run against the cloud game. The real game-ready
  title loop (`_wait_for_webcloud_game_ready`, image-based 点击进入/开始游戏) and
  all vision-driven task steps were stubbed in tests.
* OCR speed/accuracy on real game frames is a open product risk (see §8).

## 2. Why this reuse path

The Android app already separates a WebView host from the shared Python core:

* `repo/Android/app/src/main/python/android_task.py` — 1723-line entry; `run()`
  with `run_mode="WEBVIEW_CLOUD"` dispatches to `_run_webcloud()`, which does
  settings validation (`build_settings` + `WEBCLOUD_FIXED_SETTINGS`), OCR init,
  controller acquisition, fixed step orchestration for ROUTINE/MAIN and
  single-task branches for DAILY/POWER/REDEEM/weekly tasks, progress callbacks,
  error-frame capture, and final cleanup (`finish_run`).
* `repo/module/game/android_cloud.py` — `AndroidWebCloudController`, 1490 lines:
  page readiness, probe/login handling, wallet/queue/stream startup, first-frame
  checks, interruption monitoring, reconnect, exit.
* `repo/module/automation/webcloud_input.py` — `AndroidWebCloudInput`: logical
  1920×1080 mouse/keyboard/relative view input with dispatch accounting.
* Both only depend on a duck-typed host object (`getHostState`, `ensurePageReady`,
  `probePage`, `evalScript`, `captureFrame`, `sendKey`, `sendMouse`,
  `sendRelativeMove`, `releaseAllInputs`, `exitCloudGame`, `setClipboard`,
  `clearLoginData`, `setViewportMode`, `resetSessionState`) and a `TaskRun`-like
  bridge with `isCancelled`/`isPaused`/log callbacks/pause registration.

`cloud_webkit.py` + the macOS host contract would have required porting a
WebKit-specific host and did not reuse the Android login/queue/stream logic.
The Android path needed only: (1) the HTTP adapter, (2) a bridge object, (3) a
psutil import shim, (4) a controller-factory swap, (5) a login-gate wrapper
outside the shared entry. No repository patches were required.

## 3. Architecture

```
run_cloud.py (CLI; default `serve`)
  └─ m7a_bridge.cli → CloudService (service.py)
       ├─ ControlServer (control.py) 127.0.0.1:${M7A_CONTROL_PORT:-17892}
       │    GET /status /logs /probe; POST /start /stop /pause /resume /shutdown
       ├─ HostClient (host_http.py) ──HTTP──▶ host HAP 127.0.0.1:17891
       ├─ HttpWebHost: Kotlin WebCloudHost method surface → /status /probe /eval
       │    /capture /navigate /bridge /clipboard /exit /reset
       ├─ login gate + task queue (serve_forever / run_once)
       │    state: starting → waiting_host → waiting_login → idle → running → …
       ├─ TaskBridge (bridge.py): Kotlin TaskRun callbacks → ControlState + pause_ctl
       └─ bootstrap.py: paths/env, site-packages, psutil shim, android_task loader,
            module.game controller factory swap
              └─ repo/Android/app/src/main/python/android_task.py :: run(WEBVIEW_CLOUD)
                   └─ AndroidWebCloudController + AndroidWebCloudInput
                        └─ module.ocr (RapidOCR ONNX), module.automation, module.screen, tasks.*
```

`State` (`state.py`) is a thread-safe dict + 1200-entry log ring; `/status`
includes an 80-entry tail. Control handler threads never mutate task logic
directly except accepted commands: `/start` queues a validated request, `/stop`
calls `TaskBridge.cancel()` (sets the cancel flag and calls
`pause_ctl.request_stop()`), pause/resume call the shared cooperative pause
controller.

## 4. Shared-core integration details

* `bootstrap.prepare_runtime()` sets `sys.path` (`repo` first, site-packages if
  present), `cwd=repo`, `M7A_DATA_DIR=<sandbox>`, removes any inherited
  `M7A_SESSION_LAYOUT`, sets `MARCH7TH_NON_INTERACTIVE=1` /
  `MARCH7TH_CLOUD_GAME_ENABLE=true`, then installs the psutil shim. It does not
  write to `repo/`; the sandbox `config.yaml` and logs go under `M7A_DATA_DIR`.
* **psutil shim**: this CPython build reports `sys.platform == "linux"`, but the
  wheel contains only `_psutil_ohos` and `_psutil_linux.so` fails with
  `PyInit__psutil_linux`. `bootstrap.install_psutil_shim()` pre-loads
  `psutil._common`, sets `OHOS = True`, then imports psutil (its own selector
  then loads `_psutil_ohos`). `sys.platform` is never changed. This unblocks
  `module.game` → `cloud.py` import and lets all tasks/automation modules import.
  Verified: psutil 7.2.2 `cpu_count()=16`, memory 23.8 GB.
* **Controller factory**: the core's `get_game_controller("cloud")` normally
  resolves to the desktop `CloudGameController` on non-Android platforms (it
  would start a desktop browser). `Core.set_controller(None)` installs a factory
  that lazily creates `AndroidWebCloudController`; `Core.reset_controller()`
  restores the previous factory and `module.game.cloud_game` afterwards. This is
  how `serve` uses the right controller without touching `sys.platform`.
* **Settings**: payloads are built from the sandbox config for all 108
  `android_task.SETTING_KEYS`, merged with per-run safe preset + request
  overrides, validated with the repo's own `build_settings(..., run_mode=
  "WEBVIEW_CLOUD")`. Fixed values: `control_backend=cloud`, `ui_profile=pc_1080`,
  `notification_enable=false`, `activity_journey_highlights_notification_enable=false`,
  `asset_lc3_star_superimpose_enable=false`, `weekly_divergent_stable_mode=true`,
  `unknowable_debug=false`, `cloud_game_login_timeout=10`,
  `game_optimization_enable=true`. Only `SETTING_KEYS` are passed to the entry
  (it re-applies fixed keys itself); per-run overrides are restored after the
  task (progress keys excluded).
* **OCR**: `android_task._init_android_ocr` is reused. NCNN setup fails fast
  (`assets/model/ocr/*.ncnn*` absent / no ncnn runtime), logs a warning, and
  force-selects ONNX Runtime with `_ocr_parameters` (SHA-256 check of the three
  bundled PP-OCRv4 models). `serve` warms up OCR during login wait
  (`M7A_PRELOAD_OCR=0` disables). Resolved mode is `onnx_cpu`; `_using_ncnn=false`.
* **Safe presets** (per-run overlay; all keys validated against `SETTING_KEYS`):
  * DAILY: keeps `daily_enable=true`, disables `daily_memory_one_enable`,
    `daily_material_enable`, power, fuel/reserved power, echo, build target,
    weekly relic cleanup, activities, currency wars/divergent/hall modes, asset
    manager. `reward_enable`/`reward_quest_enable` are left alone because the
    daily-training settlement uses them for claiming and they spend no power.
  * POWER: keeps power spending, forces `use_fuel=false`,
    `use_reserved_trailblaze_power=false`, `prefer_fuel_tickets=false`,
    `power_plan=[]`, no echo/build-target/weekly extras.
  * ROUTINE (safe only when requested): routine without power/echo/weekly.
  * Safe default: true for DAILY/POWER; false otherwise. Explicit `settings`
    override the preset.
* **Login gating**: control `/start` is accepted while logged out (UI-friendly)
  but only `queued`; the worker runs the task only when `refresh_host()` reports
  `ready` (`probe.ok && loggedIn is True && entryState is not null`). CLI `run`
  waits in `wait_for_login()`; `--no-wait-login` returns `login_required`.
  The controller independently re-checks login in `_startup_entry_impl` and
  raises `webview_not_logged_in` before any `clickEnter`. Tests assert zero
  eval/input/capture calls at the login screen.
* **Page/bridge readiness**: if `/status` says `bridgeReady=false` (or the probe
  fails) for >2.5 s, the service calls `/navigate` to the official cloud URL at
  most every 10 s (never auto-clicks). The adapter's `ensurePageReady` reuses a
  ready page, otherwise navigates and polls `/probe`; it rejects non-official
  URLs before sending. A stale `bridgeReady=false` after `/reset` in the mock
  triggers the same recovery; the real host's `/reset {reload:false}` keeps the
  page/bridge and does not need it.

## 5. Host adapter contract

`HttpWebHost` reproduces the Kotlin host API; the mapping table is in the
README. Key semantics verified against `harmony/HOST-PROTOCOL.md` and the
host-lab source:

* `/probe` nests the bridge probe under `probe`; `probe.ok:false` (bridge
  `runSafe` failure) is converted to an error (`webview_bridge_mismatch`),
  `bridge_unavailable` maps to retryable `webview_page_not_ready`.
* `/eval` returns `{ok:true,value}`; JS errors are `{ok:false,code:
  'webview_eval_error'}`. `/bridge`'s outer `ok:true` does not mean success:
  `value.ok:false` is flattened to an error for the controller; outer
  `webview_eval_error` maps to `webview_input_unresponsive` for inputs.
* `/capture`: format `auto`→`jpeg`, quality `92`→`0.92`, crop fractions passed
  through, timeout at least 6000 ms (host uses base64 dataURL + decode; 4 s from
  the Kotlin budget is tight for 1080p), HTTP timeout 8 s. Metadata comes from
  `X-M7A-Format/Width/Height/Source-Width/Source-Height/Frame-Seq`; errors map
  from host codes (`capture_timeout`→`webview_timeout`, `capture_busy/
  handler_unavailable/bridge_unavailable`→`webview_frame_failed`). A missing
  header falls back to decoding the image with Pillow for dimensions.
  `preferSource` is ignored (host has only the video/canvas path).
* Inputs: key tap = `key down` → sleep(holdMs) → `key up` (two `/bridge`
  calls); mouse actions map to `bridge.mouse(action,x,y,extra)`; modifiers are
  tracked in the adapter and passed as `altKey/shiftKey/ctrlKey`; wheel sends
  `{x,y,deltaY}`; drag sends `{endX,endY,durationMs}` and waits the drag
  duration because bridge.js schedules steps with timers; relative view →
  `bridge.relative(dx,dy)`; release → `bridge.releaseAll()` (plus `/eval`
  fallback). `target=native` is dispatched as DOM; the host has no native input.
* Exit: `exitCloudGame(timeout)` mirrors the Kotlin orchestration around the
  host's thin endpoints: release inputs → probe; queue state → `leaveQueue` +
  poll; in game → `/exit {stopGame:true}` + poll `/probe` until not in game;
  then `/reset {reload:false}`; timeout → `/reset {reload:true}` and
  `cleanup_pending`; login/lobby → `/reset` only. `finish_run()` is called by the
  shared entry even when stopped/auth-failed.
* `setViewportMode` only accepts `game_1080` (host has no viewport switch) and
  reloads; `clearLoginData` returns an unsupported error (not used by tasks);
  `resetSessionState` → `/reset {reload:false}`.

## 6. Control HTTP API (for the ArkUI shell / root)

Full schema and examples: README “Control HTTP API”. For ArkTS:

* Launch: set `M7A_CONTROL_PORT` (default 17892), `M7A_HOST_URL` (or
  `M7A_HOST_PORT`), `M7A_HOST_TOKEN`, optionally `M7A_DATA_DIR`,
  `M7A_PRELOAD_OCR`, `M7A_ECHO_LOG=0`; run `run_cloud.py` with **no arguments**
  (default command is `serve`) or with `serve`. All paths can be overridden with
  `M7A_WORKSPACE`/`M7A_REPO_DIR`/`M7A_PY_SITE`/`M7A_ANDROID_TASK`; current
  defaults also work when `repo/` and `harmony/python-bridge/` are extracted to
  the app filesDir.
* stdout: `control_url: http://127.0.0.1:<port>` (control server is listening
  before the shared core finishes loading), `control_token_required: …`,
  `host_url: …`. Logs go to stderr and `/status.logs`.
* Poll `GET /status` (tokenless on loopback unless `M7A_CONTROL_TOKEN` set):
  use `state` (`starting|waiting_host|waiting_login|idle|running|stopping|error`),
  `ready` (idle + logged in + nothing queued/running), `can_start`,
  `login.entry_state` / `login.logged_in` / `login_state`, `host.wallet`,
  `task.{task,state,steps,summary,result}`, `progress`, recent `logs`.
* Start: `POST /start {"task":"DAILY","safe":true}` (DAILY/POWER default safe);
  `200 {accepted:true, queued:true, waiting_for_login:true}` while logged out.
  The task starts automatically after the user logs in on the host page. Use
  `{"task":"POWER","safe":true,"settings":{...}}` for per-run overrides.
* Stop: `POST /stop` (cancels a queued task immediately; for a running task asks
  the shared controller to stop at its next checkpoint and then finish_run stops
  the stream). Busy `/start` → 409 `busy`.
* `GET /logs?since=<seq>&tail=<n>` for incremental log polling; `GET /probe`
  for a fresh host/login summary; `POST /pause`/`/resume` are best-effort (see
  limitations).

## 7. Tests and evidence

Run: `harmony/python-bridge/run_tests.sh` → **27 tests, OK** (~55 s).
Latest summary saved to `harmony/python-bridge/evidence/test-summary.txt`.
Module breakdown and assertions are listed in the README. Highlights:

* `test_controller_flow`: logged-out controller: `start_game_process()` then
  `enter_cloud_game()` raises `webview_not_logged_in`; mock saw 0 clicks, 0
  bridge calls, 0 evals, 0 captures; `capture_error_frame()` returns None (no
  login screenshot). Logged-in lobby: `enter_cloud_game()` → mock
  `game_running` in ~0.35 s with **1** clickEnter and **0** key/mouse events,
  one capture, `finish_run()` → `stopGame`, phase lobby.
* `test_task_runner_mock`: real `android_task.run`; logged-out → result
  `webview_not_logged_in`, mock bridge methods `['releaseAll','releaseAll']`
  only, no click/eval/capture; logged-in ROUTINE → `success` with step/summary
  and OCR logs, 1 clickEnter, 1 capture, 1 stopGame, 0 key/mouse; DAILY with safe
  preset → fake `Daily.run` observed `daily_enable=True`,
  `power_enable=False`, `use_fuel=False`, `echo_of_war_enable=False`, etc., and
  steps `每日实训 started/succeeded`; ROUTINE summary propagated.
* `test_control_service`: queued-while-logged-out (0 eval/bridge/capture until
  login), start after login, `/stop` → stopped, POWER safe override, ROUTINE
  default unsafe, validation errors, busy 409, logs/probe; production path with
  no stub runner: `/start ROUTINE` → real shared entry over mock →
  `succeeded` → `idle/ready` (real factory-created controller, stopGame,
  OCR-ready log, no key/mouse).
* `test_cli_login_gate` + `test_cli_serve`: real subprocesses; `wait-login`
  blocks ≥3.5 s while logged out, hits only `/status` and `/probe`, exits 0
  after the mock "user logs in"; `run` login-required/timeout exit 4 without
  clicks; `serve` prints control_url early and queues/cancels without input.
* `test_ocr_capture`: ONNX mode; real 1080p game frame via controller capture →
  OCR 12 lines in ~5 s incl. Chinese (e.g. `星期日`, `货币战争`, `状态效昊`);
  small sample 600×300 OCR works.
* Real host-lab smoke (login page, no login, no clicks): see
  `harmony/python-bridge/evidence/real-host-smoke.md` and JSON artifacts.
  `status` reported waiting_login/`entryState=login`; `wait-login --timeout 4`
  exited 4; `serve` queued DAILY while logged out and cancelled it; host `/logs`
  showed only `GET /status` and `POST /probe` — no eval, bridge, capture.
  Device host-lab evidence: 57/57 protocol smoke checks
  (`harmony/host-lab/evidence/test-results.txt`).

Test suite timing note: OCR inference on the 1080p frame is 4.9–6.9 s here (the
root observed ~9.9 s on the device host); init 1.3–1.7 s; a full entry run over
the mock (stubbed task body) takes ~2–3 s including OCR init.

## 8. Risks / unverified / recommendations

1. **Real DAILY/POWER end-to-end** is the next milestone: needs the user's
   login in the host HAP + host-lab post-login ArkWeb validation. Recommended
   order: `serve` → user logs in → `start {"task":"DAILY","safe":true}` while
   watching `/status.logs`; fix any task-specific vision/input issues; then
   POWER; expect OCR-heavy steps to be slow.
2. **OCR performance/accuracy**: whole-screen 1080p recognition ~5–10 s with
   errors; the shared task code uses many small-crop template matches and some
   OCR. Consider ROI crops, fewer threads/model tuning, or the system OCR path
   if accuracy remains poor. Keep the title/game-ready loop (`_wait_for_webcloud_game_ready`)
   under observation: it uses image matching + occasional Esc.
3. **ArkWeb game input/capture**: host-lab validated only the login page +
   synthetic frame pipeline; real WebRTC frames inside ArkWeb and synthetic
   mouse/key acceptance are pending. The adapter is ready for `/capture` 1080p
   JPEG headers and DOM-only input. `prefer_frame=False` / PixelCopy fallback
   and login-page screenshots do not exist on this host.
4. **Pause/resume**: `/pause`/`/resume` use `utils.pause` cooperative pausing;
   resume lacks Android's `verify_or_reconnect_after_resume` check. `/stop` is
   tested end-to-end (queued cancellation and running stub runner). If the UI
   needs robust pause/resume, wire `TaskBridge.registerPauseController`'s
   verification callback like Kotlin's `TaskController`.
5. **Host liveness**: host server stops when the HAP backgrounds. Service shows
   `waiting_host` and resumes when it returns; the UI should keep the host and
   Python foreground. No auto-restart of the host HAP from Python.
6. **Security/scoping**: dev token is fixed and documented; control server is
   loopback/tokenless by default; `/eval` can run arbitrary JS in the official
   page only (host allowlists origin). No credentials are read or stored by the
   adapter; the login iframe is never touched (host main-frame only). Logs from
   the repo go through `utils.privacy.scrub_text` in `_TaskLog`.
7. **One task at a time**; only the current/last task is kept in state. Task
   history, schedules and loop/weekly UI are future work. `ROUTINE`/`MAIN` safe
   semantics: safe=true disables power/echo/weekly extras — document this to
   users if exposed.
8. `module.game` import still imports desktop cloud/local/PlayCover modules
   (Selenium etc.) as a side effect on non-Android platforms. They are never
   executed (the cloud factory is swapped); the imports succeeded here only
   after the psutil shim. For a slimmer embedded runtime, the root could stage
   only the needed modules (repo's Android build already excludes desktop
   controllers), but no change is required for the current runtime.

## 9. Invocation summary

```bash
cd /storage/Users/currentUser/march7thassistant-hmos
PY=/storage/Users/currentUser/.harmonybrew/opt/python@3.12/bin/python3.12

# Real host-lab login page (read-only checks; no login, no clicks):
M7A_ECHO_LOG=0 $PY harmony/python-bridge/run_cloud.py status --no-preload-ocr
M7A_ECHO_LOG=0 $PY harmony/python-bridge/run_cloud.py wait-login --timeout 120
M7A_CONTROL_PORT=17892 M7A_HOST_URL=http://127.0.0.1:17891 \
  M7A_HOST_TOKEN=m7a-hostlab-dev-token-20261220 \
  $PY harmony/python-bridge/run_cloud.py serve

# After the user logs in on the tablet:
curl -sS http://127.0.0.1:17892/status
curl -sS -X POST -d '{"task":"DAILY","safe":true}' http://127.0.0.1:17892/start
curl -sS -X POST -d '{}' http://127.0.0.1:17892/stop

# Offline:
harmony/python-bridge/run_tests.sh
```

Embedded HAP: extract `repo/` + `harmony/python-bridge/`, run with libpython and
env `M7A_DATA_DIR=<filesDir>/data`, `M7A_HOST_URL=http://127.0.0.1:17891`,
`M7A_HOST_TOKEN=…`, `M7A_CONTROL_PORT=17892`, `M7A_ECHO_LOG=0`; start
`run_cloud.py` with no args, wait for `control_url:` on stdout (or poll the
control port), then use the control API above. The Python process needs no
PySide6/Chaquopy/Selenium and does not write to the extracted `repo/`.
