# M7A Host Lab (ArkWeb host for the cloud controller)

Production-quality "host-lite" HarmonyOS HAP that loads the official 云·星穹铁道 cloud page, injects the project's Android `bridge.js`, and exposes a loopback HTTP API for the embedded/external Python controller.

**Protocol contract:** [`../HOST-PROTOCOL.md`](../HOST-PROTOCOL.md) — read this before integrating. The protocol is stable for milestone 1.

| Item | Value |
|---|---|
| Bundle | `com.hm.hsrguide` (dev-signed with the `hmhsrguide` backup profile) |
| HAP | `dist/m7a-host-lab-0.1.0-signed.hap` (sha256 `d689be3e9b45024afba9ba946faa3cc3cd22048e349393faed2fb32ee6cb183b`) |
| API | `http://127.0.0.1:17891` |
| Dev token | `X-M7A-Token: m7a-hostlab-dev-token-20261220` |
| Page | `https://sr.mihoyo.com/cloud/` (desktop Windows Chrome UA from ArkWeb's Chrome major; `Chrome/144.0.0.0` here) |
| Bridge | `entry/src/main/resources/rawfile/bridge.js` = project `2026.12.1` bridge, injected at document start |

## Build / install / start

The harmonybrew `devecocli` on the default PATH does not find the OpenHarmony CLT in this environment; use the npm wrapper with `COMMAND_LINE_TOOL_PATH` (see `../HOST-PROTOCOL.md` §2):

```bash
cd harmony/host-lab
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
export COMMAND_LINE_TOOL_PATH=/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0
/storage/Users/currentUser/npm/bin/devecocli build

HDC="/storage/Users/currentUser/.harmonybrew/bin/hdc -t 127.0.0.1:45037"
$HDC install -r dist/m7a-host-lab-0.1.0-signed.hap
$HDC shell "aa start -a EntryAbility -b com.hm.hsrguide"
```

`build-profile.json5` omits `compileSdkVersion` on purpose: the installed CLT is 26.0.1 while the copied signing profile had 26.0.0; hvigor rejects the mismatch. Signing material and the bundle name come from the existing `hmhsrguide` debug profile.

## What it does

- Full-screen `Web` (window maximized, layout-full-screen, keep-screen-on), page visible and interactive so the user can log in.
- `runJavaScriptOnDocumentStart` injects `host-listener.js` then `bridge.js` on the exact origin `https://sr.mihoyo.com` (the wildcard-path rule did not match on this device). A page-end fallback injects both if document-start did not take effect; `/status.bridgeMode` reports `document-start` / `page-end` / `none`.
- `host-listener.js` installs the idempotent `window.message` listener for the WebMessagePort, defines `window.m7frameChannel` (forwards to the port and caches capture JSON for a polling fallback), and exposes `window.__m7aHost`.
- `host-listener.js` also shims `navigator.permissions.query` for `pointer-lock` and `keyboard-lock` to `granted` when ArkWeb reports `denied`/`prompt` (ArkWeb still reports `denied` even with `ohos.permission.LOCK_WINDOW_CURSOR` in the manifest, which the module requests). This bypasses the cloud page's "浏览器没有键盘鼠标权限"/"权限提示" blocking dialogs; other permission names pass through unchanged. No protocol/endpoint change.
- In-HAP HTTP/1.1 server (`@ohos.net.socket` `TCPSocketServer`, loopback only): token auth, keep-alive, Content-Length bodies, `Expect: 100-continue`, concurrent connections, request logging to hilog + `filesDir/host.log`.
- Endpoints: `GET /ping`, `GET /status`, `POST /probe`, `POST /eval`, `POST /capture`, `POST /navigate`, `POST /reload`, `GET /logs`; convenience `POST /bridge`, `POST /clipboard`, `POST /exit`, `POST /reset`.
- The host **never** logs in, never clicks 开始游戏/`clickEnter`, and never consumes cloud time. The login iframe is not injected; the page bridge handles it.

## Source map

| Path | Purpose |
|---|---|
| `entry/src/main/ets/entryability/EntryAbility.ets` | Window maximize/full-screen/keep-screen-on, foreground/background server lifecycle |
| `entry/src/main/ets/pages/Index.ets` | Full-screen `Web`, UA, document-start scripts, Web events, minimal status chip |
| `entry/src/main/ets/host/HostConfig.ets` | Port, token, target URL, limits, timeouts |
| `entry/src/main/ets/host/HostRuntime.ets` | WebView controller, port/capture, eval/probe/bridge, page lifecycle, HTTP handler |
| `entry/src/main/ets/host/HostServer.ets` | HTTP parser/dispatcher over `TCPSocketServer` |
| `entry/src/main/ets/host/HostHttp.ets` | HTTP parse/response helpers, JSON helpers |
| `entry/src/main/ets/host/HostLog.ets` | hilog + in-memory ring + app file logging |
| `entry/src/main/resources/rawfile/bridge.js` | Project bridge, verbatim (sha256 `6618d814b31d0fa921a88888c1b05d6caf686c56793fe7c29e67fff54131839c`) |
| `entry/src/main/resources/rawfile/host-listener.js` | Document-start port listener, `m7frameChannel` shim, `__m7aHost`, pointer/keyboard-lock permission shim |
| `evidence/` | Test script, raw responses, screenshots, capture images, app log |
| `dist/` | Staged signed HAP |

## Validation summary (2026-12-20, device QXS-W10 / API 26 / ArkWeb 7.0.0.117)

- `evidence/test-results.txt`: **57 PASS, 0 FAIL** — auth, ping/status, probe (`entryState=login`, `desktopUa=true`), eval (expression/statements/Promise auto-await/async/error/timeout), bridge (probe/mouse JSON), capture (login-page 409, synthetic-video JPEG 640×360, PNG crop 320×180, 3 concurrent captures), polling fallback when the page port is closed (~0.81 s), reset/reload, 404/405/400/413, keep-alive + `Connection: close`.
- `evidence/01-host-fullscreen-login.jpg` — full-screen host with the login dialog.
- `evidence/02-login-qr.jpg` — login QR displayed after tapping the QR tab icon (no credentials entered, no 开始游戏 click; the host window must be active for system clicks).
- `evidence/host.log` — app file log showing window maximize, layout-full-screen, keep-screen-on, document-start bridge ready, and HTTP requests.
- `evidence/permission-fix.txt` + `check-permissions.sh` — lock-permission fix: page-visible `pointer-lock`/`keyboard-lock` are `granted` while the native ArkWeb query is still `denied`; the page's own `lock-permission-store.checkLockPermission()` returns proceed with zero `.lock-explain-*` dialogs and no "权限" text. Verified while logged in at `signed_in_lobby`; no game entry/开始游戏. The 57-check suite was run before the lockfix; the lockfix HAP adds only the manifest permission and the document-start shim (no endpoint changes).

## Known limits

- `/capture` requires `.game-player__video` (or canvas); on the login page it returns `409 webview_no_frame`. There is no PixelCopy/page-snapshot fallback. The capture pipeline was validated with a temporary off-screen synthetic video.
- Base64 dataURL transport only (no RGBA/ArrayBuffer capture); JPEG recommended, PNG can be large at 1080p.
- **Post-login ArkWeb game stage is still unvalidated**: real WebRTC/H.264 stream, real 1920×1080 frames, and synthetic input acceptance in the game. The bridge signatures/capture were validated on Chromium 132 by the lead; the ArkWeb host has been validated through the login page and synthetic capture.
- **Pointer/keyboard lock is a page-visible shim**: ArkWeb 7.0.0.117 still reports both permissions as `denied` even with `ohos.permission.LOCK_WINDOW_CURSOR`; `host-listener.js` returns `granted` for those two queries (native prototype query unchanged). This is the page's lock gate; actual pointer lock / keyboard lock was not exercised (synthetic DOM events are the automation path). Title-screen synthetic click acceptance after the fix is for the post-login retest.
- Foreground only: the server stops when the ability goes to background. `aa start -a EntryAbility -b com.hm.hsrguide` brings it back.
- Dev token is fixed and documented; the server is loopback-only. Not production auth.
- No native key injection; `/eval` and `/bridge` are DOM-only. `mouse`/`key` require the game player layer.
- See `../HOST-PROTOCOL.md` §8 for the complete list.

## Cleanup

```bash
HDC="/storage/Users/currentUser/.harmonybrew/bin/hdc -t 127.0.0.1:45037"
$HDC shell "aa force-stop com.hm.hsrguide"
$HDC uninstall com.hm.hsrguide
```

The HAP remains in `dist/` for reinstall. Do not uninstall or modify `com.dshremote.app` (another teammate's app).
