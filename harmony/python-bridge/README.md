# March7thAssistant → HarmonyOS ArkWeb host: Python bridge

`harmony/python-bridge/` lets the **shared March7thAssistant Python cloud automation
core** (the real task code from `repo/`) drive the **ArkWeb host HAP** over its
loopback HTTP API (`harmony/HOST-PROTOCOL.md`), on the harmonybrew CPython 3.12
runtime. It does not use Chaquopy/Kotlin, Selenium, PySide6 or a desktop browser,
and it does not modify `repo/`.

Status: **milestone 1** — login-gated task controller verified against the mock
host and the real host-lab login page; screenshot→RapidOCR→Chinese text verified
on a real 1920×1080 game frame. The **real post-login ArkWeb game stage**
(WebRTC video in ArkWeb + game-layer input acceptance) and therefore a real
end-to-end DAILY/POWER run are **not yet validated** (see “Limitations”).

```
run_cloud.py  (CLI / serve)
  └─ m7a_bridge.Service
       ├─ HostClient / HttpWebHost  ──HTTP──▶ ArkWeb host HAP  127.0.0.1:17891
       │     (Kotlin WebCloudHost method surface)        /status /probe /eval /capture
       │                                                  /navigate /bridge /exit /reset ...
       ├─ login gate: /probe → loggedIn + entryState      (never clicks before login)
       ├─ TaskBridge (Kotlin TaskRun callbacks: log/steps/progress/login/cloud/pause)
       └─ repo/Android/app/src/main/python/android_task.py :: run(run_mode="WEBVIEW_CLOUD")
             └─ module/game/android_cloud.py  AndroidWebCloudController
                  ├─ module/automation/webcloud_input.py  AndroidWebCloudInput
                  ├─ module/ocr  RapidOCR + ONNX Runtime (ncnn skipped)
                  └─ tasks.*  DAILY / POWER / ROUTINE / REDEEM / weekly ...
```

## Files

| Path | Purpose |
|---|---|
| `run_cloud.py` | entry point (`serve` default; `status`, `probe`, `wait-login`, `run TASK`, `tasks`) |
| `m7a_bridge/bootstrap.py` | runtime paths/env, cp312 site-packages, `psutil` OHOS shim, loads `repo` + `android_task.py`, controller factory wiring |
| `m7a_bridge/host_http.py` | loopback host HTTP client, Kotlin-compatible `HttpWebHost`, `FrameResult`, login/probe summary |
| `m7a_bridge/service.py` | login gate, queue/one-task worker, safe presets, settings validation, control API implementation |
| `m7a_bridge/control.py` | tokenless-on-loopback control HTTP server (`/status /logs /probe /start /stop /pause /resume`) |
| `m7a_bridge/bridge.py` | Python `TaskBridge` replacing Kotlin `TaskRun` callbacks |
| `m7a_bridge/state.py` | thread-safe status/state/log ring exposed by `/status` |
| `m7a_bridge/mock_host.py` | mock of `HOST-PROTOCOL.md` (page state machine + frame capture from a real screenshot) |
| `m7a_bridge/cli.py` | argparse CLI and exit codes |
| `tests/` + `run_tests.sh` | 27-test suite (mock host, real shared controller/entry, OCR, control server, CLI subprocesses) |
| `evidence/` | real-host status/wait-login artifacts and the latest test summary |

No `patches/` are needed: the only repo-side adaptation is the process-local
`psutil` shim and the controller factory swap, both inside this layer.

## Requirements / runtime

* `poc/runtime/py312/site` (numpy, Pillow, cv2, onnxruntime, RapidOCR, requests,
  selenium…), or the embedded interpreter's own site-packages.
* CPython 3.12.16 (`/storage/Users/currentUser/.harmonybrew/opt/python@3.12/bin/python3.12`).
* The host HAP (host-lab, bundle `com.hm.hsrguide`, port 17891, dev token
  `m7a-hostlab-dev-token-20261220`) running in the foreground, or `mock_host.py`.

### Why there is a `psutil` shim

On the host CPython build `sys.platform == "linux"` while the installed psutil
wheel only ships its OHOS extension (`_psutil_ohos`). Importing `module.game`
(needed by the shared controller factory) imports psutil and fails with
`PyInit__psutil_linux`. `bootstrap.install_psutil_shim()` pre-seeds
`psutil._common.OHOS = True` so psutil's own selector picks the OHOS extension.
It never rewrites `sys.platform`, and it is a no-op on an interpreter with a
working psutil.

## Environment variables

| Variable | Default | Meaning |
|---|---|---|
| `M7A_HOST_URL` | `http://127.0.0.1:17891` | host base URL (or use `M7A_HOST_PORT` with 127.0.0.1) |
| `M7A_HOST_TOKEN` | `m7a-hostlab-dev-token-20261220` | host `X-M7A-Token` |
| `M7A_HOST_TOKEN_HEADER` | `X-M7A-Token` | token header name |
| `M7A_DATA_DIR` | `harmony/python-bridge/state` | **sandbox** for config.yaml, logs, frames, OCR progress; never `repo/` |
| `M7A_PY_SITE` | `<workspace>/poc/runtime/py312/site` if present | extra site-packages (embedded runtime can leave this unset) |
| `M7A_WORKSPACE` | inferred (dir containing `repo/`) | workspace root override (embedded extraction) |
| `M7A_REPO_DIR` | `<workspace>/repo` | repo root override |
| `M7A_ANDROID_TASK` | `<repo>/Android/app/src/main/python/android_task.py` | shared entry override |
| `M7A_CONTROL_PORT` | `17892` | control server port for `serve` (`0` = ephemeral) |
| `M7A_CONTROL_TOKEN` | unset = tokenless on 127.0.0.1 | optional control token (`X-M7A-Control-Token` or `Authorization: Bearer`) |
| `M7A_PRELOAD_OCR` | `1` | warm up RapidOCR while waiting for login in `serve` |
| `M7A_ECHO_LOG` | `1` | echo logs to stderr (set 0 for embedded) |
| `M7A_LOG_FILE` | unset | append echoed logs to a file |
| `M7A_LANGUAGE` | `zh_CN` | core language |
| `M7A_FRAMES_DIR` | `<state>/frames` | where the shared entry writes masked error frames |

`serve` can be started with **no arguments**: it is the default command.
stdout carries only handshake lines (`control_url: ...`), logs go to stderr and
to the `/status` ring (last 80 entries; `GET /logs` up to 1200).

## Quick start (host-side dev)

```bash
cd /storage/Users/currentUser/march7thassistant-hmos
PY=/storage/Users/currentUser/.harmonybrew/opt/python@3.12/bin/python3.12

# 1) real host HAP at 127.0.0.1:17891 (login page; no login is performed)
M7A_ECHO_LOG=0 $PY harmony/python-bridge/run_cloud.py status --no-preload-ocr
M7A_ECHO_LOG=0 $PY harmony/python-bridge/run_cloud.py wait-login --timeout 120
M7A_ECHO_LOG=0 $PY harmony/python-bridge/run_cloud.py serve

# 2) offline mock host instead (simulates login → lobby → queue → game)
PYTHONPATH="$PWD/harmony/python-bridge:$PWD/poc/runtime/py312/site" \
  $PY -m m7a_bridge.mock_host --port 17891 --phase login --workspace "$PWD"
# simulate the user finishing login against the mock:
curl -sS -X POST -d '{"phase":"lobby"}' http://127.0.0.1:17891/_mock/scenario
```

(Stop the real host-lab first or use another port for the mock; the mock’s
`/_mock/*` endpoints are development-only and not part of the real protocol.)

## CLI

```text
run_cloud.py [serve]                      control server + login gate + worker (default)
run_cloud.py status                       one-shot host/login/task status JSON
run_cloud.py probe                        host state/probe summary JSON
run_cloud.py wait-login [--timeout SEC]   wait until /probe reports loggedIn; never clicks
run_cloud.py run TASK [--safe|--no-safe] [--settings JSON|@file] [--no-wait-login]
                      [--login-timeout SEC]
run_cloud.py tasks                        supported tasks + safe presets
```

* `TASK`: `DAILY`, `POWER`, `ROUTINE`, `REDEEM`, `MAIN`, `CURRENCY_WARS[_LOOP]`,
  `DIVERGENT[_LOOP]`, `FORGOTTEN_HALL`, `PURE_FICTION`, `APOCALYPTIC`,
  `UNKNOWABLE` (case-insensitive; `REDEMPTION`, Chinese names and a few aliases
  also work).
* `--settings` overrides any of `android_task.SETTING_KEYS` (108 keys) **for one
  run**. Unknown keys are rejected.
* `--safe` (default: **true for DAILY and POWER**, false otherwise) applies a
  one-run preset:
  * **DAILY**: `daily_enable=true`, `daily_memory_one_enable=false`,
    `daily_material_enable=false`, `power_enable=false`, no power plan, no fuel /
    reserved trailblaze power / echo of war / weekly extras / activities.
  * **POWER**: spends trailblaze power as the task requires, but forces
    `use_fuel=false`, `use_reserved_trailblaze_power=false`,
    `prefer_fuel_tickets=false`, `power_plan=[]`, no echo/build-target/weekly
    extras.
  * **ROUTINE (only if safe=true)**: routine without power/echo/weekly extras.
  * Explicit `settings` win over the preset; presets are restored after the run
    (non-progress keys) so they do not silently persist.
* Exit codes: `0` success, `2` task failed, `3` stopped, `4` login required /
  login timeout, `1` other errors.

**Login gate.** `run` waits for `/probe` `loggedIn: true` (and a non-null
`entryState`) before starting anything; `serve` accepts `/start` while logged
out but keeps it `queued` and only begins once login is observed. The shared
controller itself checks the same condition before `clickEnter`; an expiry
during a run returns `webview_not_logged_in` → task state `login_required`.
Python never types credentials, never opens/fills the login iframe, and never
clicks 点击进入/开始游戏 before login. `wait-login`/`serve` only call
`GET /status` and `POST /probe` (verified in the host log).

## Control HTTP API (`serve`)

Listens on `127.0.0.1:${M7A_CONTROL_PORT:-17892}`; tokenless unless
`M7A_CONTROL_TOKEN` is set. JSON in/out.

| Method | Path | Description |
|---|---|---|
| GET | `/status` | opaque status (below) |
| GET | `/logs?since=<seq>&tail=<n>` | `{ok, logs:[…], log_count}` |
| GET | `/probe` | fresh host/login summary |
| POST | `/start` | `{ "task": "DAILY", "safe": true, "settings": { … } }` |
| POST | `/stop` | cancel queued task or request stop of the running task |
| POST | `/pause` / `/resume` | cooperative pause/resume (`utils.pause`; see Limitations) |
| POST | `/shutdown` | stop the worker loop (dev helper) |

`POST /start` responses: `200 {ok:true, accepted:true, task, safe, run_seq, state:"queued", queued:true, waiting_for_login}`;
`409 {ok:false, code:"busy"}` if a task is running or already queued;
`400 {ok:false, code:"missing_task"|"unsupported_task"|"invalid_settings"}`;
`503 service_not_ready` while the core loads.

`GET /status` (the UI should treat it as opaque JSON; key fields):

```json
{
  "ok": true, "service": "m7a-python-bridge", "version": "0.1.0", "pid": 123,
  "state": "waiting_login",          // starting | waiting_host | waiting_login | idle | running | stopping | error
  "ready": false,                    // true only when idle + logged in + nothing queued/running
  "can_start": true,                 // false while busy or still loading
  "logged_in": false, "login_state": "logged_out", "host_ready": true,
  "queued": false, "task_running": false,
  "host": {
    "base_url": "http://127.0.0.1:17891", "reachable": true, "status_ok": true, "probe_ok": true,
    "login_state": "logged_out", "ready": false, "logged_in": false, "entry_state": "login",
    "bridge_ready": true, "bridge_version": "2026.12.1", "render_alive": true,
    "page_url": "https://sr.mihoyo.com/cloud/#/", "viewport_mode": "game_1080",
    "network_type": "unknown", "wallet": {…}, "player": {…}, "dialogs": {…}, "queue": {…},
    "error": null, "error_code": null, "http_status": null, "updated_at": 1797763…,
    "host_version": "0.1.0"
  },
  "login": { "logged_in": false, "entry_state": "login", "ready": false,
             "login_state": "logged_out", "bridge_ready": true, "page_url": "…",
             "host_reachable": true, "host_ready": true, "bridge_state": "LOGGED_OUT" },
  "task": {
    "id": "DAILY-1797763-1", "task": "DAILY", "state": "idle",
    "queued": false, "safe": null, "started_at": null, "finished_at": null,
    "elapsed_s": null, "result": null, "message": null,
    "steps": [ {"name":"每日实训","state":"started|succeeded|failed","detail":…,"time_ms":…} ],
    "current_step": null, "summary": null, "cloud_stage": null, "cloud_progress": null,
    "game_ready_ms": null, "exit_confirmed": null, "run_seq": 0,
    "overridden_keys": [], "settings_overrides": {}
  },
  "progress": { "power_plan": …, "last_run_timestamp": …, "already_used_codes": … },
  "control": {"url": "http://127.0.0.1:17892", "port": 17892, "token_required": false,
              "pause_state": "running", "paused": false},
  "supported_tasks": ["APOCALYPTIC", "…", "DAILY", "POWER", "REDEEM", "ROUTINE", …],
  "safe_presets": {"DAILY": ["daily_enable", "…"], "POWER": ["…"], "ROUTINE": ["…"], "REDEEM": []},
  "sandbox": {"workspace": "…", "repo": "…", "site_packages": "…", "state_dir": "…", "android_task": "…"},
  "cloud_settings": {"control_backend": "cloud", "ui_profile": "pc_1080", "notification_enable": false, "…": "…"},
  "logs": [ {"seq": 1, "time_ms": 1797763…, "level": "INFO", "category": "TASK",
             "text": "…", "heading": false} ],
  "log_count": 42, "started_at": …, "updated_at": …
}
```

`task.state`: `idle | queued | starting | running | stopping | succeeded |
failed | stopped | login_required | handoff | cancelled`. `task.result` is the raw
`android_task.run()` string (`success`, `task_failed`, `stopped`,
`webview_not_logged_in`, `cloud_time_exhausted`, …). `handoff` means the run
stopped where only the user can continue (upstream `WEBCLOUD_HANDOFFS`, e.g.
`dreamland_epilogue_walk`): `task.error_code` is the reason and `task.message`
is the guidance text. `steps` comes from
`TaskRun.reportStep` (e.g. DAILY: `每日实训`; ROUTINE: 兑换码/清体力/每日实训/…;
POWER: `清体力`). `progress` comes from `reportProgress` (power plan, run
timestamps, used codes).

Flow: `starting` → (`waiting_host` if host unreachable) → `waiting_login` →
(on login) `idle` (`ready:true`) → `/start` → `queued` (state stays
`waiting_login` if not yet logged in, or `running` directly) → `running` →
`succeeded|failed|stopped|login_required|handoff` → back to `idle`/`waiting_login`.

Example:

```bash
curl -sS http://127.0.0.1:17892/status | jq '{state,ready,login_state,task:.task.state}'
curl -sS -X POST -d '{"task":"DAILY","safe":true}' http://127.0.0.1:17892/start
# user logs in on the tablet; Python starts DAILY automatically
curl -sS -X POST -d '{}' http://127.0.0.1:17892/stop
```

## Shared code reuse

* **`android_task.py :: run(...)`** is called with `run_mode="WEBVIEW_CLOUD"` and
  our host/bridge objects, so task whitelist, settings validation, flat
  ROUTINE/MAIN step orchestration, single-task branches, step/summary/progress
  callbacks, cancellation, error frames, OCR init and final `finish_run()` are
  the upstream implementations.
* **`AndroidWebCloudController`** and **`AndroidWebCloudInput`** are used
  unchanged. Only `module.game._CONTROLLER_FACTORIES["cloud"]`/`cloud_game` are
  temporarily routed to our controller instance and restored afterwards;
  `module.automation`, `module.screen`, all `tasks.*` code run unmodified.
* **Weights:** `build_settings(..., WEBCLOUD_FIXED_SETTINGS)` forces
  `control_backend=cloud`, `ui_profile=pc_1080`, notifications off,
  `weekly_divergent_stable_mode=true`, etc. The sandbox `config.yaml` is created
  from `repo/assets/config/config.example.yaml` under `M7A_DATA_DIR`.
* **OCR:** `android_task._init_android_ocr` is used; NCNN fails fast (no ncnn
  runtime) and it falls back to `force_onnx=True` with
  `_ocr_parameters` (verifies the three bundled ONNX model SHA-256s + keys file).
  `serve` pre-warms OCR during login wait. Host timings: init ≈1.3–1.7 s;
  real 1920×1080 game frame OCR ≈4.9–6.9 s for 11–12 lines (test log), matching
  the root's ~9.9 s device-host observation; recognition errors remain.

## Host protocol mapping (`harmony/HOST-PROTOCOL.md`)

| Controller expects (Kotlin `WebCloudHost`) | Adapter does |
|---|---|
| `getHostState()` | `GET /status` → JSON (drops `ok`) |
| `ensurePageReady(url, "game_1080", ms)` | reuses page if `/status.bridgeReady && /probe ok`; else `POST /navigate {url}` (only official origin) and polls `/probe` until ready/deadline; never clicks game buttons |
| `probePage(ms)` | `POST /probe` → unwrap `probe`; `probe.ok:false` → `{ok:false,code,message}`; `bridge_unavailable` → `webview_page_not_ready` |
| `evalScript(expr, ms)` | `POST /eval {script,timeoutMs}` → `{ok:true,value}` / host error object; transport errors → `webview_page_not_ready` |
| `captureFrame("auto",92,crop,prefer,ms)` | `POST /capture {format:"jpeg",quality:0.92,crop,timeoutMs≥6000}`; reads `X-M7A-*` headers into `FrameResult`; errors mapped (`webview_no_frame`, `capture_timeout→webview_timeout`, `capture_busy/handler_unavailable/bridge_unavailable→webview_frame_failed`, …); `preferSource` is ignored (no PixelCopy window fallback) |
| `setViewportMode("game_1080")` | only 1080p supported → `POST /reload`; other modes rejected |
| `sendKey(name, tap/down/up, holdMs, target, ms)` | `/bridge {method:"key",args:[name,down]}`; tap = down + sleep(hold) + up; modifiers tracked for mouse extras; `native` target is dispatched as DOM (host has no native injection) |
| `sendMouse(action, x,y,endX,endY,duration,deltaY,mode,ms)` | `/bridge {method:"mouse",args:[action,x,y,extra]}`; `wheel` sends `{x,y,deltaY}`; `drag` sends `{endX,endY,durationMs}` and waits for the duration (bridge timers run page-side) |
| `sendRelativeMove(dx,dy,ms)` | `/bridge {method:"relative",args:[dx,dy]}` |
| `releaseAllInputs()` | `/bridge {method:"releaseAll"}` + `/eval` fallback |
| `setClipboard(text)` | `POST /clipboard {text}` |
| `clearLoginData()` | unsupported (not used by task flow) |
| `resetSessionState()` | `POST /reset {reload:false}` |
| `exitCloudGame(ms)` | release inputs → probe; if queued: `/bridge leaveQueue` + poll until cleared; if in game: `/exit {stopGame:true}` + poll `/probe` until not in game; `/reset {reload:false}`; timeout → `/reset {reload:true}` + `cleanup_pending`; at login/lobby → just `/reset` (never clicks start) |

Kotlin callbacks are implemented by `m7a_bridge.bridge.TaskBridge`:
`isCancelled/isPaused`, `log(time_ms, level, category, text, heading)`,
`reportStep/reportSummary/reportProgress`, `ocrStarting/ocrReady`,
`webPageReady/gameReady/cleaning/webExitConfirmed`,
`webLoginChanged/cloudState`, `onPauseStateChanged/registerPauseController`.

## Tests

```bash
cd /storage/Users/currentUser/march7thassistant-hmos
harmony/python-bridge/run_tests.sh                      # 27 tests, ~55 s
harmony/python-bridge/run_tests.sh 'test_host_adapter.py'   # optional pattern filter
# pytest-style single test: use M7A_PYTHON + PYTHONPATH as in run_tests.sh
```

Coverage (all without account login or cloud time):

* `test_host_adapter.py` (9): token 403s, `/probe` envelope unwrap + login summary,
  status fields, ensurePageReady reuse/navigate/allowlist, JPEG/crop capture +
  headers + 409 no-frame, eval/bridge error normalization, key/mouse/wheel/drag/
  relative/release/clipboard dispatch, queue-leave + stopGame exit, auth.
* `test_controller_flow.py` (3): real `AndroidWebCloudController`: logged-out
  login gate sends **no** eval/input/capture and doesn't click; logged-in lobby →
  queue → game via mock, real capture (1920×1080), `finish_run` stops stream;
  crop geometry (960×540 at offset 480,270 → scale 1.0).
* `test_task_runner_mock.py` (4): real `android_task.run(run_mode="WEBVIEW_CLOUD")`:
  logged-out run returns `webview_not_logged_in` with zero eval/input/capture and
  only `releaseAll` from finish_run; logged-in ROUTINE with stubbed game-ready
  loop and step body returns `success`, emits steps/summary/OCR-ready logs and
  calls `stopGame`; DAILY single-step path with the safe preset uses only
  non-power settings and reports `每日实训` step state; safe presets only contain
  valid `SETTING_KEYS` and pass the repo's `build_settings`.
* `test_control_service.py` (5): token/tokenless control server routes; full
  service + control API with a stub runner: task accepted while logged out stays
  queued with no `/eval`, `/bridge` or `/capture` until `/probe` reports
  login; starts on login, stop → `stopped`, busy 409, safe defaults/overrides,
  invalid/unknown settings rejected, logs/probe; **production path** (no stub
  runner): `/start ROUTINE` → login gate → real `android_task.run` over the mock
  host → `succeeded` → idle (`ready:true`), with real controller factory wiring
  and `stopGame`.
* `test_cli_login_gate.py` (3 subprocesses): `wait-login` blocks while logged out,
  only hits `/status`+`/probe`, exits 0 after the mock switches to lobby, never
  clicks/evals; `run DAILY --no-wait-login` exits 4 `login_required` with no
  clicks; `run --login-timeout` exits 4 `login_timeout` with no clicks.
* `test_cli_serve.py` (1 subprocess): `serve` prints `control_url` before the
  core is loaded (early control server), env config, `/status` fields,
  `/start` queues while logged out, `/stop` cancels, busy 409, nothing touches
  game input.
* `test_ocr_capture.py` (2): OCR is ONNX (not ncnn); mock host serves the real
  `poc/login-session/ingame-frame.jpg`, controller captures 1920×1080, repo OCR
  recognizes 12 lines incl. Chinese text; small OCR sample also works.

Evidence from the real host-lab (login page, no login, no clicks):
`evidence/real-host-status.json`, `evidence/real-host-wait-login-timeout.json`,
`evidence/real-host-smoke.md` (host log lines show only `/status` and `/probe`).

## Limitations / unverified

1. **Real post-login ArkWeb game stage** (WebRTC video, real 1920×1080 capture
   inside ArkWeb, game-layer input acceptance) is not validated yet (host-lab
   §8.1 and root's 海泰 Chromium test only). Real DAILY/POWER automation against
   the cloud game therefore remains untested; mock runs stub only the
   game-ready click loop and task body.
2. **OCR cost/accuracy** on real game frames is high (≈5–10 s/frame, errors like
   `状态效昊`). Whole-screen OCR-based steps may be too slow for unattended
   runs; ROI crops / model or thread tuning / alternative OCR are follow-ups.
3. **No window/PixelCopy capture**: host `/capture` only reads the game
   `<video>`/canvas. The login page has no video (`409 webview_no_frame`), so no
   login screenshots; `prefer_frame=False` fallback is effectively unavailable.
4. **DOM-only input** (`native` target ignored); real ArkWeb game acceptance
   of synthetic mouse/keyboard must be verified post-login.
5. **Pause/resume**: `/pause`/`/resume` call the shared in-memory pause control,
   but resume does not run Android's `verify_or_reconnect_after_resume` reconnect
   check (the verification callback is stored on the bridge only). `/stop` was
   tested; pause/resume flow is not end-to-end tested.
6. `clearLoginData` is unsupported; `viewportMode` is 1080p only (login is an
   iframe on the same page); one task at a time per process; no task history
   beyond the current/last task in `/status`; progress persists to the sandbox
   `config.yaml` only when the repo code writes it.
7. The host server stops when the HAP goes to background → service shows
   `waiting_host`/errors and recovers when the host is foreground again; only
   loopback, dev token, no TLS.
8. Source/task auto-selection, `开始游戏` title-screen clicks inside the stream
   (`_wait_for_webcloud_game_ready`), and all real vision/template matching were
   not exercised against the cloud game in this milestone; the real title screen
   is only photographed in `poc/login-session`.
