# M7A Host Lab — loopback HTTP protocol (v0.1.0)

**Status:** stable for milestone 1 (login-page host + capture pipeline + input bridge verified on device; post-login ArkWeb game stage still to be validated with the user's account).
**Date:** 2026-12-20
**Deliverable:** [`harmony/host-lab/`](host-lab/) (HAP source, signed HAP, evidence) + this document.
**Audience:** `python-adapter` (task-7), root/lead, anyone integrating the embedded or external Python cloud controller.

---

## 0. TL;DR

| Item | Value |
|---|---|
| App bundle | `com.hm.hsrguide` (dev-signed with the `hmhsrguide` backup profile; do not confuse with `com.example.*` or `com.dshremote.app`) |
| Installable HAP | `host-lab/dist/m7a-host-lab-0.1.0-signed.hap` (sha256 `d689be3e9b45024afba9ba946faa3cc3cd22048e349393faed2fb32ee6cb183b`, 374,716 bytes) |
| Base URL | `http://127.0.0.1:17891` (IPv4 loopback only) |
| Auth | `X-M7A-Token: m7a-hostlab-dev-token-20261220` on **every** request; missing/wrong → `403` |
| Page | `https://sr.mihoyo.com/cloud/`, desktop Windows Chrome UA (`Chrome/144.0.0.0` on this device), full-screen/maximized |
| Bridge | project `bridge.js` `2026.12.1` injected at document start on `https://sr.mihoyo.com` only |
| Lock permissions | manifest `ohos.permission.LOCK_WINDOW_CURSOR` (system_grant/normal, API 22+); ArkWeb 7.0.0.117 still reports `pointer-lock`/`keyboard-lock` as `denied`, so the document-start helper shims those two `navigator.permissions.query` names to `granted` (page lock gate verified; **no endpoint/protocol changes**) |
| Core endpoints | `GET /ping`, `GET /status`, `POST /probe`, `POST /eval`, `POST /capture`, `POST /navigate`, `POST /reload`, `GET /logs` |
| Convenience endpoints | `POST /bridge`, `POST /clipboard`, `POST /exit`, `POST /reset` |
| Server lifecycle | starts when the ability is foreground, stops when it goes to background; loopback only |
| Device validation | **57/57** smoke checks passed (`host-lab/evidence/test-results.txt`); document-start bridge, probe, eval, capture (JPEG + PNG + crop), concurrency, keep-alive, polling fallback. **Lock-permission fix** verified separately (`host-lab/evidence/permission-fix.txt`): the page sees `pointer-lock`/`keyboard-lock` = `granted` (native ArkWeb query still `denied`), the page's lock-permission gate passes with no dialog. |
| Not validated yet | real post-login game stage inside **ArkWeb** (WebRTC/H.264 stream, real 1920×1080 frames, synthetic input accepted by the game). The bridge and capture signatures were validated on Chromium 132 by the lead; the host's capture path was validated on ArkWeb with a temporary synthetic video. After the lock-permission fix, **title-screen synthetic click acceptance still needs the lead's post-login retest** (we did not enter the game or click 开始游戏). |

**The host never logs in, never clicks 开始游戏/`clickEnter`, and never consumes cloud time.** It only loads the page, injects the project bridge, and exposes the page to the Python controller. The Python controller decides when to call `clickEnter` / `stopGame`.

---

## 1. What the host is

- An ArkTS `entry` HAP with a single full-screen `Web` component loading the official 云·星穹铁道 cloud page.
- `bridge.js` is copied **verbatim** from [`repo/Android/app/src/main/assets/webcloud/bridge.js`](../repo/Android/app/src/main/assets/webcloud/bridge.js) into `entry/src/main/resources/rawfile/bridge.js` (sha256 `6618d814b31d0fa921a88888c1b05d6caf686c56793fe7c29e67fff54131839c`).
- A small document-start helper (`rawfile/host-listener.js`) installs the `window.message` listener for `WebMessagePort`, publishes `window.m7frameChannel`, and caches capture JSON for the host's polling fallback.
- `host-listener.js` also carries the pointer/keyboard-lock permission compatibility shim described in §3.2.1; the manifest requests `ohos.permission.LOCK_WINDOW_CURSOR`.
- An in-HAP HTTP/1.1 server (`@ohos.net.socket` `TCPSocketServer`, bound to `127.0.0.1:17891`) exposes the page/bridge to Python.
- Minimal UI: the page fills the screen; a small non-interactive status chip at bottom-left shows `M7A host :17891 · bridge 2026.12.1 · <title> · fg`. The page remains visible and interactive so the user can log in.

Out of scope for this HAP: account login automation, system-level input injection, OCR, task logic, viewport mode switching, cookie export, background execution. Those belong to the Python controller / later milestones.

---

## 2. Build, install, start, uninstall

### 2.1 Build (environment quirk)

The default `devecocli` on `PATH` in this environment is the harmonybrew 1.3.1-stable build; it fails with `DevEco Studio installation not found in default locations` because it does not auto-use the OpenHarmony command-line tools. The npm-installed 1.3.13-alpha wrapper does. This exact command works:

```bash
cd harmony/host-lab
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
export COMMAND_LINE_TOOL_PATH=/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0
/storage/Users/currentUser/npm/bin/devecocli build
# → entry/build/default/outputs/default/entry-default-signed.hap
```

Notes:

- `build-profile.json5` intentionally **omits `compileSdkVersion`**. The installed CLT is 26.0.1 while the backup profile had 26.0.0; hvigor rejects the mismatch with `00303313`. `compatibleSdkVersion`/`targetSdkVersion` remain `26.0.0`, `runtimeOS` `HarmonyOS`.
- Signing config is kept locally in `build-profile.json5` (gitignored; see `build-profile.json5.example`, with cert/profile in `~/.ohos/config`); the profile covers the test device. No signing material was regenerated (devecocli auth is not logged in).
- `AppScope/app.json5`: `bundleName` `com.hm.hsrguide`, vendor `m7a-hostlab`, version `0.1.0` (`versionCode` 1000001).
- `entry/src/main/module.json5`: `deviceTypes` `["phone","tablet","2in1"]`, `ohos.permission.INTERNET`. No background/keep-alive permission is requested.

### 2.2 Install / start / stop / uninstall

```bash
HAP=/storage/Users/currentUser/march7thassistant-hmos/harmony/host-lab/dist/m7a-host-lab-0.1.0-signed.hap
HDC="/storage/Users/currentUser/.harmonybrew/bin/hdc -t 127.0.0.1:45037"

$HDC install -r "$HAP"
$HDC shell "aa start -a EntryAbility -b com.hm.hsrguide"
# If another window/teammate app took the foreground:
$HDC shell "aa start -a EntryAbility -b com.hm.hsrguide"

# stop / uninstall (cleanup)
$HDC shell "aa force-stop com.hm.hsrguide"
$HDC uninstall com.hm.hsrguide
```

The installed HAP is also staged at `host-lab/dist/m7a-host-lab-0.1.0-signed.hap`. Rebuild + install takes ~20–30 s.

### 2.3 Startup behavior

- `EntryAbility.onWindowStageCreate` loads `pages/Index`, then calls:
  - `window.maximize()` — the window fills the screen (immersive presentation on this device; no floating window);
  - `window.setWindowLayoutFullScreen(true)`;
  - `window.setWindowKeepScreenOn(true)` — re-applied in `onForeground()`.
- On a phone where `maximize()` is unsupported (error `801`), the failure is logged and ignored; layout-full-screen + keep-screen-on still apply. `deviceTypes` supports phone/tablet/2in1.
- `HostRuntime` starts the HTTP server in `onForeground` and stops it in `onBackground`. On this PC multi-window setup, another app's window can cover the host while the ability remains foreground; the server stayed up and the status chip stayed visible. If the ability actually goes to background, the server closes the socket and pending captures fail with `host_background`; bring it back with `aa start`.
- The page is loaded once at startup and reloaded via `/reload` or `/navigate`. The host never auto-navigates away from the official origin.

---

## 3. Runtime model

### 3.1 Page and UA

- Target: `https://sr.mihoyo.com/cloud/` (the SPA then shows `https://sr.mihoyo.com/cloud/#/`).
- `onControllerAttached`: reads ArkWeb's default UA, extracts the Chrome major, and sets
  `Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/<major>.0.0.0 Safari/537.36`
  (on this device `Chrome/144.0.0.0`). The probe page's desktop UA path is unchanged.
- `Web` attributes: `javaScriptAccess(true)`, `domStorageAccess(true)`, `databaseAccess(true)`, `onlineImageAccess(true)`, `mediaPlayGestureAccess(false)`. No `.metaViewport()` (unavailable on 2in1; the probe did not need it). The page is not forced to a 1920×1080 CSS viewport; on this device the full-screen CSS viewport is ~1419×946 at dpr 2.2. Capture coordinates are normalized and the bridge maps logical 1920×1080 input coordinates itself.

### 3.2 Bridge injection

- `.runJavaScriptOnDocumentStart([...])` with two scripts, in order:
  1. `host-listener.js` (listener + `m7frameChannel` + `__m7aHost` helpers);
  2. `bridge.js` (unmodified project bridge).
- **Script rule quirk:** `scriptRules: ['https://sr.mihoyo.com/*']` did **not** match on this device (the host fell back to page-end injection). `scriptRules: ['https://sr.mihoyo.com']` (exact origin) works and is what the host uses. `['*']` also worked but would inject into the cross-origin login iframe, so it is not used. The login iframe (`user.mihoyo.com`) is therefore untouched; the bridge's own login-page handling runs in the main frame.
- At `onPageEnd` the host verifies `window.m7cloud` + `window.m7frameChannel` + `window.__m7aHost` via `runJavaScript`:
  - if all are present → `bridgeMode: "document-start"`;
  - if missing → injects the missing helper/bridge via `runJavaScript` (page-end fallback) and retries up to 6 times → `bridgeMode: "page-end"`;
  - if still missing → `bridgeReady: false`, logged.
  - The page-end fallback was exercised and worked before the exact-origin rule was found (see the early log in `evidence/host.log` history and the host log messages).
- `/status.bridgeMode` is one of `document-start`, `page-end`, `none`.
- `runJavaScriptOnDocumentStart` also runs on reload; a reload keeps `bridgeMode: "document-start"` (verified).

### 3.2.1 Pointer/keyboard lock permission shim (added 2026-12-20, no protocol change)

The cloud page's `lock-permission-store` (in `web.59822cd2.js`) queries
`navigator.permissions.query({name:'pointer-lock'})` and `{name:'keyboard-lock'}`. It accepts `granted` or `undefined`; `denied` triggers the blocking "浏览器没有键盘鼠标权限" ack dialog (and calls the page's `lockPointer()`/`lockKeybord()`), while `prompt` triggers the "权限提示" confirm dialog. The lead's live ArkWeb game test hit these dialogs and the synthetic `点击进入` clicks were blocked.

Findings on this device (2026-12-20, ArkWeb 7.0.0.117):

- Without the manifest permission: both queries returned `denied` (`/eval`, 10:54Z).
- After adding `ohos.permission.LOCK_WINDOW_CURSOR` to `module.json5` (system_grant, normal, API 22+; installed app shows it in `bm dump`): **both still returned `denied`** (10:56Z). The permission is requested for actual pointer-lock capability, but ArkWeb's `navigator.permissions.query` does not reflect it.
- The native prototype query still returns `denied` today; the page-visible result is changed only by the shim.

The shim lives at the top of `host-listener.js` (document-start, before `bridge.js`, official origin only). It wraps `navigator.permissions.query` on the `Permissions` instance:

- for `pointer-lock` and `keyboard-lock`: call the native query; if the native state is `granted` or `undefined`, pass the native `PermissionStatus` through; if it is `denied` or `prompt` (or the query throws/rejects), resolve to a `PermissionStatus`-like object `{state:'granted', onchange:null, addEventListener, removeEventListener, dispatchEvent}`;
- for every other permission name: pass straight through to the native query unchanged (e.g. `geolocation` still reports `denied`).

Verification (while logged in at `signed_in_lobby`, no game entry; `evidence/permission-fix.txt`, `check-permissions.sh`):

- page-visible query: `{pointerLock:'granted', keyboardLock:'granted', patched:true}`;
- native prototype query (bypassing the shim): `{nativePointerLock:'denied', nativeKeyboardLock:'denied'}`;
- page's own `lock-permission-store.checkLockPermission()`: returns `true` (proceed) with `isTargetClient: true`, and **no** `.lock-explain-ack-dialog` / `.lock-explain-confirm-dialog` elements and no "权限" text appear in the DOM;
- API presence: `typeof navigator.keyboard === 'object'`, `typeof navigator.keyboard.lock === 'function'`, `typeof document.body.requestPointerLock === 'function'`, `document.hasFocus() === true`.

Actual pointer lock / keyboard lock was **not** exercised (it is unnecessary for synthetic DOM input; the permission query is the gate). If the page later relies on real pointer lock, test it explicitly with a user gesture. Title-screen synthetic click acceptance after the fix is for the lead's post-login retest; this host change did not enter the game or consume cloud time.

### 3.3 WebMessagePort handshake and frame channel

- Host: `createWebMessagePorts()` → keeps `ports[1]`, sets `onMessageEvent`, posts `'__m7a_init_port__'` with `[ports[0]]` to `'*'`. Ports are created on controller attach, on main-frame page begin, and retried at page end/500/1500/3000 ms while `portReady` is false. The page listener accepts the newest port and closes the previous one, so retries are safe.
- Page listener (`host-listener.js`, idempotent):
  - receives `__m7a_init_port__`, sets `window.__m7aPort`, `window.__m7probePort` (probe compatibility), posts `'port-ready'` back;
  - sets `window.m7frameChannel = { postMessage(message) { … } }`:
    - if `message` is a JSON string with `reqId`, stores it in `window.__m7aHost.frames[reqId]` (pruned to 8) for the polling fallback;
    - forwards the message to `window.__m7aPort` if a port exists.
- Because `bridge.captureFrame` only requires `window.m7frameChannel.postMessage`, **capture still works if the port is absent/closed**: the host polls `window.__m7aHost.takeFrame(reqId)` via `runJavaScript` starting 800 ms after dispatch. Tested by closing the page port: capture returned a valid 640×360 JPEG in ~0.81 s (`evidence/capture-fallback.jpg`).
- Port receives `'port-ready'` and capture JSON; the host matches `reqId` to the pending capture. RGBA/ArrayBuffer messages are not used by `/capture`; the host logs binary message sizes and ignores them.
- Host logs capture resolution source (`port: frame result …` or `poll: frame result …`) in `host.log`.

### 3.4 Status fields (`GET /status`)

All fields are top-level; `ok` is always `true` for a successful status read (even if the page/bridge is not ready — check `attached`, `renderAlive`, `bridgeReady`).

| Field | Type | Meaning |
|---|---|---|
| `ok` | bool | `true` |
| `hostVersion` | string | `0.1.0` |
| `port` | number | `17891` |
| `attached` | bool | controller attached to the Web component |
| `visible` | bool | `attached && foreground` (ability foreground; not a guarantee of being the top window) |
| `foreground` | bool | ability foreground per `onForeground`/`onBackground` |
| `renderAlive` | bool | `false` only after `onRenderExited`; reset to `true` on page begin/attach. `true` before attach. |
| `renderResponding` | bool | `false` between `onRenderProcessNotResponding` and `onRenderProcessResponding` |
| `paused` | bool | always `false` (compatibility field) |
| `networkType` | string | always `"unknown"` for now (never `"cellular"`) |
| `viewportMode` | string | always `"game_1080"` (compatibility field; not a claim about the CSS viewport) |
| `url` | string | current page URL (live `location.href` if available) |
| `title` | string | document title (e.g. `云·星穹铁道`) |
| `isLoading` | bool | page-loading flag from `onPageBegin`/`onPageEnd` |
| `bridgeReady` | bool | `window.m7cloud` present and `window.m7cloud.probe` callable (live query) |
| `bridgeVersion` | string | `window.m7cloud.version` (e.g. `2026.12.1`), `""` if not yet detected |
| `bridgeMode` | string | `document-start` \| `page-end` \| `none` |
| `expectedBridgeVersion` | string | version parsed from the rawfile bridge at init (`2026.12.1`) |
| `portReady` | bool | page posted `port-ready` for the current port |
| `viewport` | object | `{w, h, dpr}` from `window.innerWidth/innerHeight/devicePixelRatio` (cached if the live query fails) |
| `ua` | string | custom desktop UA (or live `navigator.userAgent`) |
| `entryState` | string | from `window.m7cloud.probe()` if the bridge is ready, else `""` |
| `pageLoads` | number | count of main-frame page begins |
| `navError`, `lastNavError` | string | last main-frame load error (`code info`), `""` if none |
| `serverRunning` | bool | HTTP server listening |
| `serverStarting` | bool | server start in progress |
| `serverError` | string | last listen/server error, `""` if none |
| `requestCount` | number | completed HTTP requests since server start |
| `connections` | number | currently tracked TCP connections |
| `serverStartedAt` | number | epoch ms of server listen, `0` if not started |
| `startedAt` | number | epoch ms of host runtime init |
| `uptimeMs` | number | `Date.now() - startedAt` |

Example (login page, full-screen, this device):

```json
{
  "ok": true, "hostVersion": "0.1.0", "port": 17891,
  "attached": true, "visible": true, "foreground": true,
  "renderAlive": true, "renderResponding": true, "paused": false,
  "networkType": "unknown", "viewportMode": "game_1080",
  "url": "https://sr.mihoyo.com/cloud/#/", "title": "云·星穹铁道", "isLoading": false,
  "bridgeReady": true, "bridgeVersion": "2026.12.1", "bridgeMode": "document-start",
  "expectedBridgeVersion": "2026.12.1", "portReady": true,
  "viewport": {"w": 1419, "h": 946, "dpr": 2.200000047683716},
  "ua": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36",
  "entryState": "login", "pageLoads": 1, "navError": "", "lastNavError": "",
  "serverRunning": true, "serverStarting": false, "serverError": "",
  "requestCount": 1, "connections": 1, "serverStartedAt": 1797761987649,
  "startedAt": 1797761987458, "uptimeMs": 4242
}
```

`GET /status` performs one `runJavaScript` round-trip (2.5 s timeout) that calls `probe()` for `entryState`; if it fails the cached values are returned. `bridgeReady` can briefly be `false` during navigation.

---

## 4. HTTP transport and authentication

### 4.1 Basics

- Bind: `127.0.0.1:17891` only (no external interface).
- Auth: header `X-M7A-Token: m7a-hostlab-dev-token-20261220` on **every** endpoint, including `/ping` and `/logs`. Missing or wrong → `403 {"ok":false,"code":"unauthorized","error":"unauthorized","message":"unauthorized"}`. Token comparison is length-checked/constant-time. The token is never logged.
- Request bodies: JSON object, UTF-8, max **4 MiB** (`4,194,304` bytes). `Content-Length` is required for bodies; `Transfer-Encoding: chunked` is **not** supported (`400 unsupported_transfer_encoding`). Empty body is treated as `{}` for POST. `Expect: 100-continue` is answered with `HTTP/1.1 100 Continue`.
- Headers max **64 KiB** (`431 header_too_large`); malformed request line/header → `400` (`bad_request` / `malformed_header` / `malformed_request_line` / `unsupported_http_version`). Unknown HTTP versions are rejected.
- HTTP/1.1 keep-alive is the default; `Connection: close` is honored and the response carries `Connection: close`. HTTP/1.0 defaults to close unless `Connection: keep-alive`. Idle keep-alive connections are closed after **30 s**; an incomplete request is closed after **20 s**. Pipelined requests are processed sequentially on a connection. Concurrent connections are supported (each has independent state); no explicit connection cap.
- Methods: only `GET` and `POST`. Wrong method → `405` with `Allow: GET` or `Allow: POST`, body `{"ok":false,"code":"method_not_allowed",...}`. Unknown path → `404 {"ok":false,"code":"unknown_path","error":"unknown_path:<path>","message":"unknown_path:<path>"}`.
- Every response includes `Content-Type`, `Content-Length`, `Connection`, `Cache-Control: no-store`, `X-M7A-Host: m7a-host-lab`, `X-M7A-Host-Version: 0.1.0`. JSON responses use `application/json; charset=utf-8`; `/logs` uses `text/plain; charset=utf-8`; capture success uses `image/jpeg` or `image/png`.
- Requests are logged to hilog (`M7AHost`) and to the app file `filesDir/host.log` (`/data/app/el2/100/base/com.hm.hsrguide/haps/entry/files/host.log` on this debug install). Each request logs method, path (+query), status, body bytes, elapsed ms, connection id, keep-alive/close; auth failures are logged without the token. `/logs` serves the in-memory last N lines (ring of 600).

### 4.2 Common error shape

Unless explicitly noted, errors are JSON:

```json
{"ok": false, "code": "webview_no_frame", "error": "Cloud-game video or canvas is not available", "message": "Cloud-game video or canvas is not available"}
```

`code` is the machine-readable error; `error` and `message` are the human-readable message (currently identical). Application-level JS failures in `/eval`, `/probe`, `/bridge` are returned as **HTTP 200** with `ok:false` (so the controller can inspect the result), except page-not-ready/render-gone, which are `503`/`410`, and capture failures, which use 4xx/5xx. See each endpoint.

### 4.3 Status code summary

| Status | When |
|---|---|
| `200` | success; also `/eval`/`/probe`/`/bridge` application errors (`ok:false`), and `/eval` timeouts |
| `400` | malformed JSON/body/header, missing required field, bad capture format/crop, non-official navigate URL, unsupported transfer-encoding |
| `403` | missing/invalid token |
| `404` | unknown path |
| `405` | wrong method for a known path |
| `409` | capture when the page has no `.game-player__video` / canvas (`webview_no_frame`) |
| `410` | render process gone (`webview_render_gone`) |
| `413` | body > 4 MiB (`payload_too_large`) |
| `431` | header > 64 KiB (`header_too_large`) |
| `500` | internal error (`internal_error`), load/reload failure |
| `502` | capture failed inside the page (bad dataURL, bridge eval error, etc.) |
| `503` | WebView not attached/page not ready, bridge unavailable for capture, handler unavailable, too many pending captures, host backgrounded during capture |
| `504` | capture timeout (`capture_timeout`); request timeouts that surface as HTTP (page-not-ready paths are 503/410) |

`/eval` timeouts (initial or polling) are **HTTP 200** with `{"ok":false,"code":"webview_timeout",...}`.

---

## 5. Endpoints

All examples assume:

```bash
BASE=http://127.0.0.1:17891
TOKEN=m7a-hostlab-dev-token-20261220
H=(-H "X-M7A-Token: $TOKEN" -H 'Content-Type: application/json')
```

### 5.1 `GET /ping`

Liveness; no WebView dependency.

```bash
curl -sS "${H[@]}" "$BASE/ping"
```

```json
{"ok":true,"pong":true,"ts":1797761991595,"uptimeMs":4137,"port":17891,"hostVersion":"0.1.0","serverRunning":true}
```

Errors: `403` auth; `405` for POST.

### 5.2 `GET /status`

See §3.4 for all fields. No body.

```bash
curl -sS "${H[@]}" "$BASE/status"
```

### 5.3 `POST /probe`

Runs `window.m7cloud.probe()` in the main frame and returns it **nested under `probe`** (the raw probe object is not flattened).

Request: `{}` (body ignored).

```bash
curl -sS "${H[@]}" -X POST -d '{}' "$BASE/probe"
```

Success (HTTP 200):

```json
{
  "ok": true,
  "probe": {
    "ok": true,
    "bridgeVersion": "2026.12.1",
    "entryState": "login",
    "loggedIn": false,
    "wallet": {"freeMin": null, "paidMin": null, "playCardActive": false, "source": "none"},
    "queue": {"queuing": false, "waitText": null},
    "dialogs": {"insufficientTime": false, "paidTimeConfirm": false, "compatibleModePrompt": false, "disconnected": null, "browserUnsupported": false, "hasGuideClose": false},
    "player": {"sourceTag": null, "width": 0, "height": 0, "readyState": null, "currentTime": null, "frameReady": false, "pcEventLayer": false, "connected": false, "started": false, "ready": false, "gameMenu": false, "pointer": {"outside": false, "synced": true, "localLocked": false, "remoteLocked": false}},
    "passportRect": null,
    "viewport": {"width": 1419, "height": 946, "dpr": 2.200000047683716},
    "desktopUa": true,
    "relativeStats": {"dom": 0, "sdkFallback": 0},
    "frameSeq": 0
  },
  "entryState": "login",
  "bridgeVersion": "2026.12.1"
}
```

Notes:

- `entryState` values: `login`, `lobby`, `signed_in_lobby`, `select_queue`, `in_queue`, `game_loading`, `game_running`.
- `ok` at the top level means the host dispatched the call; **also check `probe.ok`** (bridge `runSafe` can return `{ok:false, code, error}` without throwing; the host then returns `{ok:true, probe:{ok:false,...}}`).
- `probe.viewport` uses keys `width`, `height`, `dpr`; `/status.viewport` uses `w`, `h`, `dpr`.
- `probe.player` is populated once the game stage exists; on the login page `sourceTag` is null and `width/height` are 0.
- Errors: bridge missing → 200 `{"ok":false,"code":"bridge_unavailable","error":"window.m7cloud.probe unavailable","message":...}`; page not attached/ready → 503 `webview_page_not_ready`; render gone → 410 `webview_render_gone`; runJavaScript timeout → 200 `{"ok":false,"code":"webview_timeout",...}`; other JS errors → 200 `webview_eval_error`; serialization failure → 200 `serialize_error`.
- The host updates `bridgeReady`/`bridgeVersion` and its cached viewport from a successful probe.

### 5.4 `POST /eval`

Execute a script in the **main frame** and return its JSON-serializable value.

Request:

```json
{"script": "window.m7cloud.version", "async": false, "timeoutMs": 15000}
```

| Field | Type | Default | Notes |
|---|---|---|---|
| `script` | string | required | expression/statements (sync) or async function body (`async:true`) |
| `async` | bool | `false` | if true, the script is the body of an `async function`; use `return` to produce a value, `await` is allowed |
| `timeoutMs` | number | `15000` | clamped 200–60000; covers initial call + polling; initial sync runJavaScript call is also capped at 8 s |

Response (HTTP 200): `{"ok":true,"value":<JSON value>}` or `{"ok":false,"code":"webview_eval_error"|"webview_timeout"|...,"error":"…","message":"…"}`.

Sync mode details:

- The script is evaluated with indirect `eval` in the page's **global scope**: `var`/function declarations become globals; expressions and statements are both accepted; the completion value is returned. `undefined` → `null`.
- `window.m7cloud.mouse('click', 960, 540)` etc. work and return their JSON result.
- If the completion value is a thenable (Promise), the host awaits it automatically (the wrapper stores it under `window.__m7aResults[reqId]`, the host polls every 50 ms until resolved or timeout).
- If `eval` is blocked by CSP (`code: "eval_blocked"`), the host retries the script as an **expression** in a generated function wrapper. Only expressions work in that fallback. The current page has no CSP, so this is not hit in practice.
- Top-level `await` is a syntax error in sync mode; use `async:true`.
- Unserializable sync values (circular/BigInt) fall back to `String(value)`; async values are serialized at poll time with the same fallback.

Async mode details:

- The script is inserted into `(async function(){ <script> })()`. Use `return <value>`; `await` is allowed. If nothing is returned, `value` is `null`.
- Syntax errors in an async script may surface as `unparseable_js_result: null` (ArkWeb returns `null` for a failed runJavaScript) or `runJavaScript rejected: …`; both are `ok:false, code:"webview_eval_error"`.
- The host polls `window.__m7aResults[reqId]` every 50 ms. On timeout it deletes the pending entry (best effort) and returns `{"ok":false,"code":"webview_timeout",...}`; page JS may still finish later.

Errors:

- Script exceptions (sync or async) → HTTP 200 `{"ok":false,"code":"webview_eval_error","error":"Error: boom\n    at …","message":…}`.
- Missing/non-string `script` → 400 `missing_script`.
- Not attached/page not ready → 503 `{"ok":false,"code":"webview_page_not_ready",...}`.
- Render process gone → 410 `webview_render_gone`.
- Timeout → HTTP 200 `webview_timeout` (see above).
- `async` non-boolean is treated as false; invalid JSON → 400 `invalid_json`.

Examples:

```bash
curl -sS "${H[@]}" -X POST -d '{"script":"window.m7cloud.version"}' "$BASE/eval"
# {"ok":true,"value":"2026.12.1"}

curl -sS "${H[@]}" -X POST -d '{"script":"var x = 1 + 1; x * 21"}' "$BASE/eval"
# {"ok":true,"value":42}

curl -sS "${H[@]}" -X POST -d '{"script":"new Promise(function(r){setTimeout(function(){r({a:1});},300);})"}' "$BASE/eval"
# {"ok":true,"value":{"a":1}}

curl -sS "${H[@]}" -X POST -d '{"script":"await new Promise(function(r){setTimeout(r,250);}); return {ok:true,sum:6*7};","async":true}' "$BASE/eval"
# {"ok":true,"value":{"ok":true,"sum":42}}
```

- `runJavaScript` is executed on the main frame only. Cross-origin iframes (the login iframe) are not touched. The login iframe's QR/SMS UI is driven by the user (or by system-level input in the Python layer if it ever needs to; not by `/eval`).
- Page/bridge compatibility note: the bridge is injected at document start, so it may not have completed any login-state detection at the exact instant of a very early `/eval`; use `/probe` after `bridgeReady` is true.

### 5.5 `POST /capture`

Capture the cloud-game video/canvas via the bridge's `captureFrame` (base64 dataURL transport, `useArrayBuffer=false`) and return raw image bytes.

Request:

```json
{"format": "jpeg", "quality": 0.92, "crop": [0, 0, 1, 1], "timeoutMs": 12000}
```

| Field | Type | Default | Notes |
|---|---|---|---|
| `format` | string | `"jpeg"` | `"jpeg"` or `"png"` (`"jpg"` accepted as alias); anything else → 400 `invalid_format` |
| `quality` | number | `0.92` | `0..1`; values > 1 are treated as percentages (`92` → `0.92`); clamped 0.1–1.0; ignored for PNG by the bridge |
| `crop` | number[4] | `[0,0,1,1]` | normalized `[x, y, w, h]` fractions of the **source video**; values clamped to the frame; wrong length/type → 400 `invalid_crop` |
| `timeoutMs` | number | `12000` | clamped 1000–30000 |

Success (HTTP 200, binary body):

- `Content-Type: image/jpeg` or `image/png`
- `Content-Length: <bytes>`
- `X-M7A-Capture-Ok: 1`
- `X-M7A-Format: jpeg|png`
- `X-M7A-Width`, `X-M7A-Height` — **cropped** output dimensions in source pixels
- `X-M7A-Source-Width`, `X-M7A-Source-Height` — **full source** dimensions (expected `1920`×`1080` in game; on the login page there is no source)
- `X-M7A-Frame-Seq` — bridge frame sequence number
- `X-M7A-Req-Id` — host capture request id (`f_<seq>_<epochMs>`)
- `X-M7A-Bridge-Version` — e.g. `2026.12.1`
- plus the common headers (`Connection`, `Cache-Control`, `X-M7A-Host`, `X-M7A-Host-Version`)

```bash
curl -sS -D headers.txt -o frame.jpg "${H[@]}" -X POST \
  -d '{"format":"jpeg","quality":0.9,"crop":[0,0,1,1]}' "$BASE/capture"
```

Flow:

1. Host generates `reqId`, registers a pending capture, and calls `window.m7cloud.captureFrame(reqId, format, quality, crop, false)` via `runJavaScript`.
2. Bridge draws `.game-player__video` (or canvas) to an offscreen canvas, encodes `toDataURL('image/jpeg'|'image/png', quality)`, and posts a JSON message on `window.m7frameChannel` (which forwards to the port and caches it in `window.__m7aHost.frames[reqId]`).
3. Host resolves the pending capture from the port message, or, if the port is not available, polls `window.__m7aHost.takeFrame(reqId)` starting at 800 ms. It decodes the base64 payload with `Base64Helper` and returns bytes with the headers above.
4. On timeout the pending entry is failed with `capture_timeout`; late port messages are ignored.

Errors are JSON (no `X-M7A-Capture-Ok` header):

| HTTP | `code` | Meaning |
|---|---|---|
| 400 | `invalid_format` / `invalid_crop` | bad request fields |
| 409 | `webview_no_frame` | no `.game-player__video` or canvas in the page — **expected on the login page**; the bridge message is `Cloud-game video or canvas is not available` |
| 503 | `bridge_unavailable` | `window.m7cloud.captureFrame` not available (bridge missing / not ready) |
| 503 | `webview_page_not_ready` | controller not attached |
| 503 | `capture_busy` | 8 pending captures already |
| 503 | `host_background` / `host_reset` / `host_shutdown` | pending capture was aborted by host lifecycle |
| 410 | `webview_render_gone` | render process exited |
| 504 | `capture_timeout` | no frame message within `timeoutMs` |
| 502 | `invalid_data_url` / `webview_eval_error` / bridge codes (`webview_bridge_mismatch`, etc.) | capture failed inside the page |

Notes and limits:

- **Login page:** `/capture` returns `409 webview_no_frame` because there is no video/canvas. The host does not have a PixelCopy/page-snapshot fallback. To validate the capture pipeline on the login page, the tests inject a temporary off-screen synthetic `<video class="game-player__video">` (see `evidence/create-video.json` / `run-tests.sh`), capture it (640×360 JPEG, 320×180 PNG crop), and remove it. Real login-page screenshots were taken with system screenshot (`evidence/01-*.jpg`, `02-*.jpg`).
- **Transport:** base64 dataURL only; RGBA/ArrayBuffer, WebGL `preferSource`, PixelCopy, and `method` parameters are not implemented. JPEG is recommended; 1080p PNG dataURLs can be multi-MB and are not yet validated for size/latency in the real game. The lead's Chromium test measured real 1920×1080 JPEG at ~218–319 KB (encode 73–126 ms), which is safe for the dataURL/port path.
- `sourceWidth/sourceHeight` are the video's intrinsic dimensions, not the CSS viewport. On this device the page CSS viewport is ~1419×946, while the expected in-game video source is 1920×1080.
- The bridge requires `.game-player__video` (or a canvas) and video `readyState >= 2`; it rejects `webview_no_frame` otherwise. It also rejects source dimensions > 4096×2160.
- Crop is applied by the bridge before encoding; output dimensions are `floor(source * w)` / `floor(source * h)` clamped. For example, 1920×1080 with `[0,0,0.5,0.5]` → 960×540.

### 5.6 `POST /navigate`

Load an official URL.

Request: `{"url": "https://sr.mihoyo.com/cloud/"}`.

- Allowlist: only `https://sr.mihoyo.com/` (or exact `https://sr.mihoyo.com`). Anything else → 400 `{"ok":false,"code":"url_not_allowed","error":"only https://sr.mihoyo.com/* is allowed","message":...}`. Missing/empty → 400 `invalid_url`. URLs containing whitespace are rejected.
- Success: `200 {"ok":true,"url":"<url>"}`. `loadUrl` is called; the bridge is re-injected on the new document; the next `onPageEnd` verifies it.
- Errors: 503 `webview_page_not_ready` if not attached; 500 `webview_navigate_failed` if `loadUrl` throws.
- `POST /navigate` does not wait for load completion; poll `/status` (`isLoading`, `bridgeReady`, `url`) or `/probe`.

### 5.7 `POST /reload`

Request: `{}`. Calls `controller.refresh()` (falls back to loading the target URL if refresh throws). Success: `200 {"ok":true}`. The page reloads; the bridge is re-injected at document start; poll `/status` for `bridgeReady`. Errors: 503 if not attached; 500 `webview_reload_failed`.

### 5.8 `GET /logs?tail=N`

Dev-only log tail (text/plain; charset=utf-8), auth required. `tail` defaults to 200 and is clamped to 600; the in-memory ring holds the last 600 log lines. Full log file: `filesDir/host.log` (debug build path `/data/app/el2/100/base/com.hm.hsrguide/haps/entry/files/host.log`, retrievable via `hdc file recv`). Lines look like `[2026-12-20T10:19:51.682Z] I http: GET /status -> 200 820B 19ms conn=2 keep-alive`.

```bash
curl -sS "${H[@]}" "$BASE/logs?tail=80"
```

### 5.9 `POST /bridge` (convenience)

Invoke any function on `window.m7cloud` in the main frame: `window.m7cloud[method](...args)`.

Request: `{"method": "mouse", "args": ["click", 960, 540, {}]}` (`args` must be an array if present; default `[]`).

Response (HTTP 200): `{"ok":true,"value":<bridge return value>}`. **The bridge's return value may itself be `{"ok":false,...}`** (e.g. input before the game stage); the outer `ok:true` only means the call was dispatched. The bridge's `runSafe` methods never throw for domain errors.

```bash
# probe through /bridge
curl -sS "${H[@]}" -X POST -d '{"method":"probe","args":[]}' "$BASE/bridge"
# input (only works once the player layer exists)
curl -sS "${H[@]}" -X POST -d '{"method":"mouse","args":["click",960,540,{}]}' "$BASE/bridge"
```

Errors: 400 `missing_method` / `invalid_args`; 503/410 page not ready/render gone; 200 `{"ok":false,"code":"bridge_unavailable"|"bridge_method_missing"|"webview_eval_error"|"webview_timeout",...}` for bridge-level failures. Do **not** use `/bridge` for `captureFrame`; use `/capture` (the host owns the request/frame correlation).

On the login page, `mouse` returns `{"ok":false,"code":"webview_bridge_mismatch","error":"PC game event layer (.game-player__event-layer) is not visible","detail":"gameEventLayer",...}` inside `value`; this is expected. `key(..., true)` similarly requires the player layer for key-down.

### 5.10 `POST /clipboard` (convenience)

Request: `{"text": "..."}`. Calls `window.m7cloud.setClipboard(text)` and returns `{"ok":true,"value":<bridge result>}` (the bridge result may itself be `{ok:false,...}`; on the login page it returns `{ok:true, dispatched:true, method:"clipboard_read_hook", ...}`). Missing/non-string text → 400 `missing_text`. Errors otherwise follow `/bridge`.

### 5.11 `POST /exit` (convenience)

Request: `{"stopGame": true}` (default `true`). When true, calls `window.m7cloud.stopGame()` and returns `{"ok":true,"stopGame":<bridge result>}`; if `stopGame:false`, returns `{"ok":true,"stopGame":null}`. It does **not** poll for disconnect or reload the page — the Python controller should poll `/probe` for `entryState`/`loggedIn`/`player` and call `/reload` or `/reset` as needed. If the bridge call itself fails (bridge unavailable/page not ready), the error object is returned.

### 5.12 `POST /reset` (convenience)

Request: `{"reload": false}` (default `false`). Fails all pending captures with `host_reset`, clears pending state, and returns `{"ok":true,"reset":true,"reloaded":<bool>,"clearedCaptures":<n>}`. If `reload:true`, it also reloads the current page (`reloaded:true`). With `reload:false` on the login viewport this is effectively a no-op (no navigation, no bridge state reset). `reload:true` resets the login dialog to its default tab and re-establishes the bridge/port; poll `/status` afterward.

---

## 6. `bridge.js` API quick reference (`window.m7cloud`, version `2026.12.1`)

The bridge is the project's Android bridge, injected verbatim. **All signatures are positional.** In particular, the object form `mouse({action:'click', x, y})` mentioned in some early notes does **not** exist in this bridge; use `mouse('click', x, y, {})`.

| Method | Signature | Notes |
|---|---|---|
| `probe()` | `() → object` | full page state; see §5.3 |
| `clickEnter(opts?)` | `({signedInLobbyOnly?}) → object` | **Do not call from the host or before login is confirmed.** On login returns `{ok:false, code:'webview_not_logged_in'}`; on already-entered/in-queue states returns `{ok:true, clicked:false, ...}`. Python-only. |
| `selectQueue(preferPaid)` | `(bool) → object` | queue selection; Python-only |
| `openLogin()` | `() → object` | opens the login dialog if needed |
| `dismissOverlays()` | `() → object` | closes guide/overlays |
| `leaveQueue()` | `() → object` | leaves queue |
| `stopGame()` | `() → object` | stops the cloud game; returns to lobby; Python-only |
| `key(keyName, down)` | `(string, bool) → object` | dispatches DOM `keydown`/`keyup` on `window`; key-down requires the player layer; a safety timer releases held keys after 5 s. Key names: `esc`/`escape`, `enter`/`return`, `space`, `tab`, `backspace`, `delete`, `shift`/`lshift`/`rshift`, `ctrl`/`lctrl`/`rctrl`, `alt`, arrows, `f1`–`f12`, `a`–`z`, `0`–`9`; see `bridge.js` `KEY_TABLE`. |
| `mouse(action, x, y, extra?)` | `(string, number, number, object?) → object` | logical 1920×1080 coordinates. `action`: `move`, `down`, `up`, `click`, `wheel` (`extra.deltaY`, `extra.x/y`), `drag` (`extra.endX/endY/durationMs/steps`). Modifiers via `extra.altKey/shiftKey/ctrlKey`. Requires `.game-player__event-layer`; on the login page returns `webview_bridge_mismatch`. |
| `relative(dx, dy)` | `(number, number) → object` | relative mouse movement for pointer-locked game; DOM first, SDK fallback; returns stats. |
| `releaseAll()` | `() → object` | releases held keys/mouse and cancels drag. |
| `captureFrame(reqId, format, quality, crop, useArrayBuffer)` | `(string, string, number, number[4], bool) → object` | host uses this via `/capture`; do not call directly. |
| `setClipboard(text)` | `(string) → object` | sets the cloud clipboard buffer; used by redemption-code flows. |
| `applyStreamSettings(opts)` | `(object) → object` | stream/settings helpers; Python-side if needed. |
| `version` | string property | `2026.12.1` |
| `relativeStats` | getter | `{dom, sdkFallback}` |

Bridge domain errors are returned as `{ok:false, code, error, message?, detail?, bridgeVersion}`; the host does not throw on them. Python should inspect `value.ok`.

Input caveat: DOM synthetic events are what the bridge has always used (Chromium 132 validation showed Esc opens the in-game menu and mouse clicks advance the "点击进入" screen). Whether the real ArkWeb game stream accepts synthetic mouse/keyboard is still to be validated post-login. The host has no native key injection; `/eval` and `/bridge` are DOM-only.

---

## 7. Notes for the Python adapter (`harmony/python-bridge`)

- The existing `WebKitHostClient.request_binary` compatibility is preserved: capture success carries `X-M7A-Capture-Ok: 1`; errors are JSON (HTTP 4xx/5xx) and include `code`/`error`/`message`. The capture metadata headers are `X-M7A-Format`, `X-M7A-Width`, `X-M7A-Height`, `X-M7A-Source-Width`, `X-M7A-Source-Height`, `X-M7A-Frame-Seq`.
- `/status` provides the fields the Android host state JSON uses: `attached`, `visible`, `url`, `renderAlive`, `bridgeReady`, `bridgeVersion`, `networkType`, `viewportMode`, `paused` (plus extras). `networkType` is `"unknown"` and never `"cellular"`; `viewportMode` is `"game_1080"` (it never switches to `login_portrait`); `paused` is always `false`.
- `/probe` returns the raw probe **nested under `probe`**; unwrap it. Top-level `entryState` and `bridgeVersion` are copied out for convenience.
- `/eval` returns `{"ok":true,"value":...}` (not `result`). JS exceptions are outer `{ok:false, code:'webview_eval_error', message}`; the JS result of a bridge call may itself be `{ok:false,...}`.
- Kotlin-host interface mapping (suggested):
  - `getHostState()` → `GET /status`
  - `probePage()` → `POST /probe` (unwrap `probe`; treat `ok:false` as `{code,message}`)
  - `eval`/input → `POST /eval` or `POST /bridge`
  - `captureFrame` → `POST /capture` (JPEG q≈0.92 recommended; no RGBA/PixelCopy/`preferSource`; `/capture` on login page is 409 and must not be called there)
  - `sendKey` → `POST /bridge {method:"key", args:[name, down]}`; for a tap, call down then up after `holdMs` (or use `/eval` with a script that dispatches both and returns JSON). `target=native` is unsupported — use DOM only.
  - `sendMouse` → `POST /bridge {method:"mouse", args:[action, x, y, extra]}`; `sendRelativeMove` → `relative(dx,dy)`; `releaseAllInputs` → `releaseAll()`.
  - `exitCloudGame` → `POST /exit {stopGame:true}` then poll `/probe` and `/reload` as needed; `resetSessionState` → `POST /reset {reload:false}` (no-op) or `{reload:true}` to reset the page.
  - `setClipboard` → `POST /clipboard {text}` or `/bridge {method:"setClipboard", args:[text]}`.
- The host does **not** auto-click 开始游戏, `clickEnter`, or anything in the login iframe. The Python controller must only call `clickEnter` after login is confirmed via `/probe` (`loggedIn: true`, `entryState` in lobby states) and according to the task flow.
- Page-load timing: after `/reload`, `/navigate`, or app start, wait until `/status` shows `bridgeReady:true` (and optionally `entryState` is `login`/lobby) before calling `/probe` or `/eval`. During navigation `bridgeReady` can be `false`; `/eval` may return 503 `webview_page_not_ready`.
- The pointer/keyboard-lock permission shim is transparent to the Python layer: `/eval`, `/probe`, `/bridge` and `/capture` shapes are unchanged. Nothing in the Python adapter needs to change for the lockfix.
- If the host goes to background, the server stops and requests fail with connection refused; bring it back with `aa start -a EntryAbility -b com.hm.hsrguide`. Pending captures fail with `host_background`.
- `/logs?tail=N` is available for debugging; the app file log is at `filesDir/host.log`.

---

## 8. Known limitations and quirks

1. **No post-login ArkWeb validation yet.** The bridge's real-game capture (1920×1080 JPEG) and synthetic Esc were validated on Chromium 132 by the lead ([`poc/login-session/RESULTS.md`](../poc/login-session/RESULTS.md)); the ArkWeb HAP has only been validated through the login page + synthetic video capture. Real WebRTC/H.264 playback, real 1920×1080 `captureFrame`, and game-layer input acceptance in ArkWeb must be tested once the user logs in.
2. **Login page has no video.** `/capture` returns `409 webview_no_frame` there. The tests inject a temporary off-screen synthetic video to exercise the capture pipeline; the real login QR/dialog is verified via system screenshots. The host has no page-snapshot fallback.
3. **Base64 dataURL only.** No RGBA/ArrayBuffer, WebGL, or PixelCopy capture. PNG 1080p may be large/slow; JPEG is recommended.
4. **Document-start script rule is the exact origin** `https://sr.mihoyo.com`; `https://sr.mihoyo.com/*` did not match. The login iframe is intentionally not injected. If the page ever moves to another origin, update `HostConfig.SCRIPT_RULE` (and `ALLOWED_URL_PREFIX`/`isAllowedUrl`).
5. **No iframe access.** `/eval` and `/probe` run in the main frame only. The cross-origin login iframe is handled by the page/bridge; Python cannot click inside it via `/eval`. (System-level `ui click` can, as used for the QR tab icon; the host window must be active for the click to reach the page.)
6. **`eval` is a page `eval`.** The current page has no CSP, so statements work; if CSP is added, only expressions work via the fallback. Sync mode uses indirect eval (global scope). Top-level `await` requires `async:true`. Async syntax errors may report `unparseable_js_result: null`.
7. **`/bridge` outer `ok:true` ≠ success.** Inspect `value.ok`. Input methods require the game stage; on the login page they return `webview_bridge_mismatch`.
8. **No RGBA/`preferSource`/`method` parameters** on `/capture`; unknown body fields are ignored.
9. **HTTP is minimal by design:** GET/POST only, Content-Length bodies only (no chunked), max 4 MiB body, 64 KiB headers, 30 s keep-alive idle, 20 s incomplete-request timeout, no TLS (loopback only), no CORS. Auth is a fixed dev token in `HostConfig.ets` and this document.
10. **Foreground only.** The server starts in `onForeground` and stops in `onBackground`. On this PC, another window covering the host may not trigger background; do not rely on the host staying alive if the ability is truly backgrounded. `setWindowKeepScreenOn` is only effective while the window is foreground.
11. **`viewportMode` is a compatibility constant.** The actual CSS viewport is full-screen (~1419×946 @2.2 here), not 1920×1080. Capture source dimensions are the video's. The bridge maps input coordinates in logical 1920×1080.
12. **`networkType` is always `"unknown"`.** If mobile-data policy matters later, implement real network-type detection.
13. **Window maximize** is best-effort: unsupported on some phone configurations (error 801 is caught and logged). Full-screen layout + keep-screen-on are still applied.
14. **No app-level login state or task logic.** The host is a page/bridge/HTTP shell. The Python adapter owns task flow, OCR, retries, and safety (including stopping cloud time).
15. **Debug build logging.** The app file log is accessible via hdc on this debug install; a release build may not expose it. `/logs` remains available regardless.
16. **GPL-3.0 project.** `bridge.js` and the Python core are from March7thAssistant (GPL-3.0); distribution must comply. Automating the cloud game may violate miHoYo's terms; personal use only.
17. **Pointer/keyboard lock permission is a page-visible shim.** ArkWeb 7.0.0.117 still reports both as `denied` even with `ohos.permission.LOCK_WINDOW_CURSOR` in the manifest, so `host-listener.js` overrides those two permission queries to `granted` (native prototype query unchanged). This is the page's lock gate only; actual pointer lock / keyboard lock is not exercised by the host. Automation uses synthetic DOM events. The manifest permission is kept for real pointer-lock capability and should stay.

---

## 9. Evidence and reproduction

All artifacts are under [`host-lab/evidence/`](host-lab/evidence/):

- `01-host-fullscreen-login.jpg` — full-screen host with the login dialog (system screenshot, 3120×2080).
- `02-login-qr.jpg` — login QR displayed after tapping the QR tab icon in the login dialog (no credentials entered, no 开始游戏 click; the host window must be active for system clicks).
- `capture-synthetic-640x360.jpg` — `/capture` JPEG of the temporary synthetic 640×360 video (headers in `capture-jpeg.headers`).
- `capture-synthetic-crop-320x180.png` — `/capture` PNG with `crop:[0,0,0.5,0.5]` (headers in `capture-png.headers`).
- `capture-fallback.jpg` — `/capture` after closing the page WebMessagePort, served by the runJavaScript polling fallback (~0.81 s).
- `capture-novideo.json` — 409 `webview_no_frame` on the login page without a video.
- `test-results.txt` — full output of the smoke tests: **57 PASS, 0 FAIL**.
- `permission-fix.txt` — pointer/keyboard lock permission evidence: manifest permission in `bm dump`, shimmed vs native query states, page gate result, dialog DOM counts, API presence.
- `check-permissions.sh` — reproducible permission-gate check (GET /status + POST /eval only; no reload, no game entry).
- `run-tests.sh` — reproducible curl test script (see below).
- `host.log` — app file log from the final run (also served via `/logs`; `logs-tail.txt` is a tail).
- `status.json`, `probe.json`, `eval-*.json`, `bridge-*.json`, `par-*`, `ka*.json`, `keepalive.stderr`, etc. — raw responses from the test run.

Run the tests yourself (on the device host, with the HAP installed and in foreground):

```bash
cd harmony/host-lab/evidence
BASE=http://127.0.0.1:17891 TOKEN=m7a-hostlab-dev-token-20261220 ./run-tests.sh
# or: bash run-tests.sh
```

The script creates the temporary off-screen synthetic video, captures JPEG/PNG, runs 5 concurrent evals + 3 concurrent captures, closes the page port to test the polling fallback, reloads via `/reset {reload:true}`, tests error/auth/limits/keep-alive, and removes the synthetic video. It never logs in and never calls `clickEnter`/`startGame`.

**Timing note:** the 57-check `test-results.txt` run was executed before the lock-permission fix (on the same 0.1.0 host build without the shim). The lockfix HAP adds only the manifest permission and the document-start permission shim; no endpoint or HTTP behavior changed. The permission-specific checks were run separately on the logged-in lobby with `check-permissions.sh` (`permission-fix.txt`); the 57-check suite was not rerun while the user's logged-in lobby was live, to avoid a reload. If you want a fresh full run, run `run-tests.sh` when a reload is acceptable.

Environment facts (2026-12-20): HUAWEI MatePad Edge QXS-W10, HarmonyOS 7.0.0.130 / API 26, ArkWeb 7.0.0.117 / Chromium 144.0.0.0, hdc target `127.0.0.1:45037`. Build/install/test performed on the device itself.

---

## 10. Changelog

- **0.1.0 (2026-12-20)** — initial host-lab: full-screen ArkWeb page, desktop UA, document-start `bridge.js` injection (with page-end fallback), WebMessagePort + `m7frameChannel` shim, loopback HTTP/1.1 server with token auth, `/ping`, `/status`, `/probe`, `/eval`, `/capture`, `/navigate`, `/reload`, `/logs`, and convenience `/bridge`, `/clipboard`, `/exit`, `/reset`. Verified on device (57/57 tests); login QR verified; post-login ArkWeb game stage pending user login.
- **0.1.0+lockfix (2026-12-20)** — added `ohos.permission.LOCK_WINDOW_CURSOR` to `module.json5` and a document-start pointer/keyboard-lock permission shim to `host-listener.js`. ArkWeb still reports both permissions as `denied`; the page now sees `granted` and its lock-permission gate passes without dialogs. **No endpoint, auth, or response-shape changes.** HAP sha256 `d689be3e9b45024afba9ba946faa3cc3cd22048e349393faed2fb32ee6cb183b` (374,716 B). Verified while logged in at `signed_in_lobby`; title-screen click acceptance still to be retested after login.
