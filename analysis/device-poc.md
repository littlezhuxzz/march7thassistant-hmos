# HarmonyOS device proof — driving the official cloud-game page from HarmonyOS (task-4)

**Date:** 2026-12-20 (Asia/Shanghai) · **Device:** HarmonyOS 7 / API 26, model QXS-W10, hdc target `127.0.0.1:45037`, display 3120×2080 · **Deliverable root:** `analysis/device-poc.md`, evidence under `poc/device/`.

**Scope actually exercised:** open a new tab in 海泰浏览器 2.0.28, load <https://sr.mihoyo.com/cloud/> with desktop UA, stop at the login/lobby stage, inspect DOM/capabilities via JS, test synthetic DOM input, test OS-level capture/input with `hdc` (`snapshot_display`, `uitest`), measure coarse latencies, test covered/background behaviour. **No credentials were entered, the login was not attempted, “开始游戏” was not clicked, and no cloud-game session/time was started.**

---

## 0. TL;DR

1. **The browser-relay path was not usable in the current environment.** The relay service at `127.0.0.1:18793` was running but had **zero extension sockets and zero attached sessions** for the whole test. `relayctl open` returned `extension is not connected — start the browser, enable the relay extension, click its toolbar icon on a tab (badge ON)`. The expected `OpenClaw Ultron Browser Relay` extension is **not installed** in 海泰浏览器; an enabled `Ultron Browser Agent 1.0.22` is installed but has no connection to the relay server.
2. **The browser showing the DSH GUI was not 海泰浏览器.** It was 华为浏览器 (`com.huawei.hmos.browser`, window `browser0`, PID 13288) with DSH GUI tabs. 海泰浏览器 was not running. I launched 海泰浏览器 2.0.28; its Chromium **CDP endpoint `127.0.0.1:9222` was open** and gave full control (create tab, navigate, evaluate JS, trusted input, screenshots). I used that as the documented fallback for all page work; the new test tab was created in the real 海泰浏览器 and never touched the DSH/Huawei tabs.
3. **The official page loads in 海泰浏览器 2.0.28 with a Windows desktop UA** (no forced mobile layout): title `云·星穹铁道`, URL `https://sr.mihoyo.com/cloud/#/`, Vue 3.3.4 `#app`, Pinia global, `webpackChunkcloudgame_web_app`, and a full-screen cross-origin login iframe from `user.mihoyo.com`. The landing page and then the **QR login modal** loaded; I stopped there.
4. **At the login stage the game-player surface does not exist yet**: no `.game-player`, `.game-player__video`, `.game-player__event-layer`, `video`, or `canvas`; the Pinia store registry is empty. Those bridge selectors and the actual cloud stream therefore **cannot be validated without a legitimate post-login test**.
5. **Input works at the browser level:** synthetic `MouseEvent`/`KeyboardEvent` were dispatched and observed (`isTrusted=false`, no `preventDefault` by the page at the tested points); the page has real window-level mouse/keyboard handlers; OS-level `uitest` clicks delivered `isTrusted=true` events into the login iframe at the mapped coordinates (~0.39–0.41 s end-to-end, dominated by the hdc/uitest invocation); CDP `Input.dispatchMouseEvent` delivered trusted events in ~15–28 ms.
6. **Capture works at the browser level:** JS `drawImage`/`toDataURL`/`toBlob`/`captureStream`/`requestVideoFrameCallback` all exist; a synthetic 1920×1080 frame encodes to JPEG in ~72–97 ms; a synthetic live video stream (canvas → `captureStream` → `<video>` → `drawImage` → JPEG) worked. CDP screenshots: 1920×1080 JPEG ~172 ms median; `hdc snapshot_display` full screen ~543 ms median (≈1.8 fps); `uitest screenCap` ~857 ms. **Real cloud-video frame capture was not testable at login.**
7. **Background behaviour:** covered by another foreground app → page stays `visibilityState=visible`, rAF keeps running (~116 fps), CDP evaluation/screenshots keep working. But when the tab becomes inactive (`visibilityState=hidden`) → rAF stops, timers throttle to ≈1/s, and `Page.captureScreenshot` **hung and timed out after 60 s**. So an automation host must keep the test tab active and visible; a native ArkWeb HAP is the robust way to control that.
8. **Conclusion and updated verdict:** the browser primitives the Android bridge relies on (JS injection, DOM inspection, synthetic input, canvas/video frame extraction, browser-side screenshots) are available on HarmonyOS **through a controllable Chromium page**, but **not through the intended browser-relay path as it stands now**, and **not yet through 海泰浏览器 as a supported application API**. Complementary work by the lead's **native ArkWeb probe** already succeeded at the login/lobby level: ArkWeb 7.0.0.117 / Chrome 144 loaded the desktop cloud page, the original 92 KB Android `bridge.js` was injected and `probe()` returned `entryState=login, loggedIn=false`, WebMessagePort `ArrayBuffer` transport worked (1920×1080 RGBA 8,294,400 bytes in ~100 ms; bridge `captureFrame` via a shim delivered a 320×180 RGBA frame), and `canvas.drawImage(video)` worked. That makes a **native ArkWeb HAP the recommended product host**; the remaining biggest unknowns are the **post-login game stage** (game selectors/Pinia stores, synthetic input to the game event layer, real WebRTC video capture, 1–5 fps end-to-end throughput sourced from the actual game) and the still-unvalidated browser-relay path.

---

## 1. Environment and what was actually on screen

- `hdc -t 127.0.0.1:45037 shell "echo alive; param get const.product.model; param get const.ohos.apiversion"` → `alive`, `QXS-W10`, `26`.
- `snapshot_display` captures the display at 3120×2080; `uitest` and `snapshot_display` exist on device (`/bin/uitest`, `/bin/snapshot_display`). `devecocli ui ...` was not usable on this host (`Error: DevEco Studio installation not found in default locations`), so raw `hdc` commands were used.
- **Initial foreground** (`hidumper -s WindowManagerService -a '-a'`): window `browser0`, PID 13288 = `com.huawei.hmos.browser`, full-screen [0,0][3120,2080], focused. Screenshot showed the DSH GUI inside 华为浏览器 (tabs “/deveco-cli https://github.com/” and “GitHub - moesnow/”, address bar `127.0.0.1:3080`). **This contradicts the brief’s expectation that the visible DSH GUI browser is 海泰浏览器.** Note: by the time of later tests a teammate’s native probe app (`M7A ArkWeb Probe`, `com.dshremote.app`) and a windowed Huawei browser were also present; during this POC the foreground application changed several times through other agents’ work.
- 海泰浏览器 was **not running** at session start: no process for it, and `curl http://127.0.0.1:9222/json/version` → connection refused.
- Launched it with:
  ```bash
  ~/.harmonybrew/bin/hdc -t 127.0.0.1:45037 shell "aa start -a EntryAbility -b com.haitai.htbrowser"
  ```
  → `start ability successfully.` Window `htbrowser0` (PID 64756, window id 1591). Version from `bm dump` and CDP: **海泰浏览器 2.0.28**, Chromium **132.0.6834.161** (UA `Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.6834.161 Safari/537.36 htbrowser/2.0.28`).
- Its window restored the tabs **“扩展程序”** (`haitai://extensions/`) and **“百度一下，你就知道”** that were not opened by this POC; together with the new test tab there were 3 page targets. The pre-existing tabs were never navigated, edited, or closed.
- CDP after launch: `http://127.0.0.1:9222/json/version` returned the browser above; `/json/list` showed `page` targets for 扩展程序, 百度, and later our test tab, plus extension service workers. No authentication is required on 9222 (loopback).
- No DevEco Studio / `devecocli` project was built as part of this task; the probe app seen in the screenshots belongs to the lead/other teammate.

**Visible effects and coordination:** I launched 海泰浏览器 (it covers the screen when focused), created one test tab, and switched focus between htbrowser and previously focused apps a few times. Another agent’s probe app was foreground during part of the session. A focus mishap is documented in §5.3. At handoff (see §9) the test tab is closed and Huawei browser is brought back to the foreground per the lead’s instruction.

---

## 2. Browser-relay / extension status (the blocker in detail)

`relayctl status` (all times; after launching 海泰浏览器 it remained identical):

```json
{"service":"dsh-browser-relay","relayPort":18792,"controlPort":18793,"token":"(any)","sockets":[],"sessions":[],"pendingCommands":0}
```

`relayctl open '{"url":"https://sr.mihoyo.com/cloud/","timeoutMs":5000}'`:

```json
{"error":"extension is not connected — start the browser, enable the relay extension, click its toolbar icon on a tab (badge ON)"}
```

Evidence:

- The relay server logs (last entry 2026-12-18) ended with `extension socket closed`; no extension socket opened during this session even after 海泰浏览器 2.0.28 started. The browser-relay skill expects the `OpenClaw Ultron Browser Relay` extension (v0.1.0, ID `jpnjfphggjeblcocmlkmnkngokpicgna`).
- On 海泰浏览器’s `haitai://extensions/` page (screenshot `poc/device/screenshots/03_htbrowser_foreground_check.jpeg`) the installed extensions were:
  - DSHM Browser Bridge 0.13.2 (`eallecnjobhfpimjhcpoigemknoelpdd`, switch off)
  - MiniMax Code 0.8.8 (`dikdibhbmegbieeigjacifcjdockofko`, on; manifest confirmed via CDP)
  - WorkBuddy Browser Bridge 1.0.0 (`loadneflhiacic…`, switch off)
  - Qoder 浏览器连接器 1.7.14 (`gblapfbn...`, switch off)
  - Ruffle - Flash Emulator 0.2.0 (`cedcc...`, on)
  - **Ultron Browser Agent 1.0.22** (`dodpddhfhflopejlakahhecijfpigiff`, on; manifest name/version confirmed via CDP), which is **not** the relay extension ID the relay server documents.
- Read-only inspection of the Ultron Browser Agent service worker via CDP: manifest permissions include `debugger`, `tabs`, `nativeMessaging`, etc.; `chrome.storage.local` held `augmentedBridgeEnabled: true` and no relay port/token configuration; `chrome.debugger.getTargets()` showed only itself and page targets. Nothing was listening on the relay’s documented port for it. **No relay session has ever existed during this POC.**
- The relay server was up at `127.0.0.1:18793` (DSH web plugin) and `/status` was reachable; this is not a server outage. It is an extension-side absence/mismatch.

**Fallback control path found:** 海泰浏览器 exposes its Chromium DevTools protocol on loopback `127.0.0.1:9222` once running. This gave everything the relay would have given (and more): `Target.createTarget`, `Page.navigate`, `Runtime.evaluate`, `Page.captureScreenshot`, `Input.dispatchMouseEvent`, `Emulation.setDeviceMetricsOverride`, etc. All page-side results below use this fallback unless stated. It is **not** the browser-relay skill path and should not be assumed to exist in a production/consumer setup; it looks like a debug feature of this browser build. I did not change any browser settings, extensions, or flags.

Because no relay extension socket existed, “do extension relays survive backgrounding?” could not be tested; CDP behaviour is reported instead (§7).

---

## 3. Cloud page load and inspected capabilities

### 3.1 New tab and load

Created a new tab through browser-level CDP `Target.createTarget({url:'about:blank'})` (not via the relay), attached to it, then `Page.navigate` to `https://sr.mihoyo.com/cloud/`. The pre-existing tabs (扩展程序, 百度) were not touched. Target id of the test tab: `E1E8697F8C4755E721A29D7B8FFD6D38`.

- Final URL: `https://sr.mihoyo.com/cloud/#/`; title `云·星穹铁道`; `document.readyState` complete.
- **UA was the browser’s default desktop Windows UA** (same string as `/json/version`). `navigator.userAgentData.mobile` was false; no forced mobile layout, direct `/cloud/` URL was fine. No desktop-UA override was needed and none was applied.
- **Viewport at normal full-screen browser:** `innerWidth=1419`, `innerHeight=859`, `outerWidth=1419`, `outerHeight=946`, `dpr=2.2` (CSS px; physical viewport ≈ 3122×1890; browser chrome ≈ 87 CSS px ≈ 190 physical px). `screen=1418×945 CSS`, scrollY=0. The device is 3120×2080.
- Page first rendered the home/welcome page (screenshot `05_cloud_page_spa.jpg`): nav 首页/下载/问题反馈/公告, “米哈游官方云游戏”, “无需下载 也可尽享游戏体验”, “开始游戏” button (`.welcome-wrapper__btn`), footer links.
- The SDK then loaded `#mihoyo-login-platform-iframe` (z-index 9999, full viewport) from:
  `https://user.mihoyo.com/login-platform/index.html?client_type=22&app_id=c90mr1bwo2rk&theme=rpg&token_type=4&game_biz=hkrpg_cn&message_origin=https%253A%252F%252Fsr.mihoyo.com&succ_back_type=message%253Alogin-platform%253Alogin-success&fail_back_type=message%253Alogin-platform%253Alogin-fail&ux_mode=popup&iframe_level=1&extra_trace=1#/login`
  It began as an empty transparent full-screen frame, then rendered the **QR login** UI (`#/login/captcha`, text “打开米游社/游戏/云游戏App，扫一扫登录”). The parent page body text remains the welcome content behind it. I stopped at the login stage (screenshot `06_login_page_device.jpeg`, `06_login_page_cdp.jpg`).
- A transient Van toast “网络异常，请检查网络环境后再试” was present in the DOM during/after initial loading; it disappeared. The only failed requests captured during load were two `ERR_CONNECTION_CLOSED` to `https://log-upload.mihoyo.com/cloudgame/dataUpload` (XHR/Other). The landing page, SDK resources, and login iframe still loaded and rendered. (Worth checking on a real network; does not appear to have blocked the login page.)
- Some unrelated browser/extension log noise was present (`[content.js] Sending extension ready signal`).
- No `.game-player*` elements appeared because the game was not started.

### 3.2 DOM / framework / capability table (at login stage)

Raw logs: `poc/device/logs/02_page_state.json`, `03_capabilities.json`, `03_listeners.json`, `04_frames.json`, `04_iframe_info.json`, `04_iframe_dom.json`, `04_overlay_chain.json`.

| Probe | Observation |
|---|---|
| `#app` | present; innerHTML ≈ 9.6 KB; 2 children |
| Vue app | `document.querySelector('#app').__vue_app__` truthy; `window.Vue.version` = **3.3.4** |
| Pinia | `__vue_app__.config.globalProperties.$pinia` exists; **`_s` store registry empty (0 stores)** at login; `window.__PINIA__` undefined |
| Expected bridge stores (`client`, `gameMouse`, `common`, `dispatch`, `login`, `home`, `walletPlaycard`, `settings`, `compatibleModeSwitch`, `fpsSetting`, `showGameMenuSettingGuide`, `gameLang`, `connectV2`) | **none present yet** at login |
| Webpack chunk | `webpackChunkcloudgame_web_app` exists as an Array, length 5 |
| Login iframe | `#mihoyo-login-platform-iframe`; cross-origin (`contentDocument` null/blocked); `display:block; visibility:visible; opacity:1; position:fixed; z-index:9999; pointer-events:auto`; parent `<body>` class `mhy-login-platform__overflow-hidden`; iframe rect 1419×859; parent element chain shows the iframe as a direct child of `<body>` |
| Hit testing | center, top-left, top-left (200,200), bottom-left, bottom-right of viewport all resolve to the login **IFRAME**; the center of `.welcome-wrapper__btn` (“开始游戏”) also resolves to the **IFRAME** while the modal is up |
| Login iframe content | cross-origin but readable by CDP in a separate frame context: title `登录`; QR page body text “打开米游社/游戏/云游戏App，扫一扫登录”; initial blank state body text empty; one earlier observation had the SMS/password login page text (captcha route), showing the login platform renders multiple login modes; no credentials were entered |
| `.welcome-wrapper__btn` | exists, text “开始游戏”; `.welcome-wrapper` (x=885,y=64,w=534,h=795 at 1419×859), `.share-menu__btn` “分享”, `.user-menu__btn` “更多”; `div.wel-card__content--start` (another bridge selector) **not present** at login |
| Game stage selectors (`.game-player`, `.game-player__video`, `.game-player__event-layer`, `.game-loading`, `video`, `canvas`) | **all absent** at login |
| Fullscreen | `document.documentElement.requestFullscreen` exists; `webkitRequestFullscreen` exists (not invoked) |
| Feature detection | `MediaSource` function, `SourceBuffer` function, `RTCPeerConnection` function, `RTCDataChannel` function, `WebSocket`, `HTMLCanvasElement.captureStream` function, `toDataURL`, `toBlob`, `OffscreenCanvas`, `createImageBitmap`, `HTMLVideoElement.requestVideoFrameCallback` function, WebGL true, WebGL2 true, `MediaStream`, `Worker`, `WebAssembly`; `SharedArrayBuffer` undefined, `crossOriginIsolated=false` |
| Page-level listeners | window had 40 listeners before our own instrumentation, including capture `mousedown`, `mousemove`, `mouseup`, `click`, `keydown`, `keyup`, `message`, etc. The welcome button has 1 `click` listener; the login iframe element has load/error listeners; the **login page window** has its own click/key/mouse listeners. Full detail in `03_listeners.json` and `05_iframe_listeners.json` |
| Storage (observed keys only; values not inspected/dumped) | localStorage keys for cloud settings/i18n/h5log/sdkBox config/agreement flags/AB test; sessionStorage empty; document.cookie length 454 |
| Page resources | cloud app `main.4.7.0.js`, `cg-sdk.69e7b43b.js`, `web.59822cd2.js`, `chunk-vendors.6ce74708.js`, `combo-web.7d4a7ffa.js`, `644.d6b380b0.js`; API hosts `sdk-static.mihoyo.com`, `cg-hkrpg-static.mihoyo.com`, `passport-api.mihoyo.com`, `public-data-api.mihoyo.com`, and `rpg-cn-rtcapp-log.cn-shanghai.log.aliyuncs.com/.../rtcweb-log` |

Note: the login iframe is a full-viewport transparent overlay that intercepts **all** pointer hits while it exists. OS clicks at the landing page’s “开始游戏”/nav positions would land on the iframe, not the parent page. Parent-level synthetic DOM events can still be dispatched directly on parent elements (they bypass hit testing), as tested in §4.

### 3.3 Static bundle scan (supporting evidence, login-stage bundles)

Downloaded the pages the page loaded into `poc/device/logs/webapp/` (list + counts in `bundle_keyword_counts.json`). Key counts:

| Pattern | `cg-sdk.69e7b43b.js` | `web.59822cd2.js` | `chunk-vendors...` |
|---|---|---|---|
| `RTCPeerConnection` | 152 (2 × `new RTCPeerConnection`) | 0 | 0 |
| `new WebSocket` | 3 (`WebSocket` 14) | 0 | 0 |
| `RTCDataChannel` / `RTCRtpSender` | 4 / 17 | 0 | 0 |
| `getUserMedia` | 19 | 0 | 0 |
| `requestVideoFrameCallback` | 3 | 0 | 0 |
| `MediaSource` (word) / `SourceBuffer` / `addSourceBuffer` | **0 / 0 / 0** | 0 | 0 |
| `isTrusted` | 0 | 0 | 0 |
| `mouseMove` / `keyboardKeyDown` | 4 / 5 | 0 / 2 | 0 |
| `game-player` | 0 | 0 | 0 |
| `#mihoyo-login-platform` string | 0 | 0 | 1 |
| `pinia` | 0 | 0 | 3 |

Interpretation (static, not runtime): the cloud SDK present at login is heavily **WebRTC**-based (RTCPeerConnection + WebSocket signaling + RTCDataChannel + RTCRtpSender, `getUserMedia`), with **no MSE/SourceBuffer code** in that bundle. The host page adds WebRTC logging (`rtcweb-log` URL). This suggests the eventual game video is a WebRTC video track (consistent with the project bridge capturing `.game-player__video`), but the player DOM and runtime were not reachable at login. No `isTrusted` checks appear in the downloaded login-stage bundles; `web.59822cd2.js` does contain input **action-recording** logic (`actionRecoder`, `keyRecoder`, `addCalcGameRectAction`), which may be telemetry/risk-control related but was not investigated further. The bridge’s `.game-player` selectors were absent from these bundles, so the game-player chunk is presumably loaded only after login/start.

### 3.4 1920×1080 layout test

Via CDP `Emulation.setDeviceMetricsOverride({width:1920,height:1080,deviceScaleFactor:1,mobile:false})` (diagnostic only; normal htbrowser viewport is 1419×859 CSS @2.2):

- After: `innerWidth=1920`, `innerHeight=1080`, `dpr=1`; `scrollWidth=1920` (no horizontal overflow), `scrollHeight=1424`; login iframe 1920×1080 at (0,0); `.welcome` 1920×1000 at y=81; `.welcome-wrapper__btn` at (1354,737) 300×76. Screenshot `poc/device/screenshots/09_login_1920x1080_emulated.jpg` (1920×1080). CDP screenshot latency at that size: ~172 ms median. Cleared override and restored 1419×859 @2.2.
- Conclusion for “fullscreen 1920x1080 layout”: **the page lays out correctly at a 1920×1080 CSS viewport** (desktop, not mobile-forced), but this is not the normal 海泰浏览器 viewport on this 3120×2080@2.2 device. Achieving 1920×1080 in practice requires either viewport emulation/zoom, a browser window sized accordingly, or a native Web component configured to 1920×1080 CSS. Fullscreen API presence doesn’t change CSS viewport size; actual OS fullscreen would still be 1419×859 CSS. Actual game-stage video resolution was not testable.

---

## 4. Synthetic DOM input injection (Android-bridge primitive)

The Android bridge dispatches `MouseEvent`/`KeyboardEvent` at the game event layer and also queries Vue/Pinia/webpack hooks (`repo/Android/app/src/main/assets/webcloud/bridge.js:28-64`, event dispatch around `:715-780`/`:1210-1260`, frame capture around `:2397-2545`; desktop variant in `repo/assets/cloud/webkit_bridge.js`). At login the game layer does not exist, so I tested the primitives on the parent page and in the login iframe.

Script: `poc/device/scripts/05_synthetic_input.mjs`; logs: `05_parent_synthetic.json`, `05_iframe_synthetic.json`, `05_iframe_listeners.json`.

**Parent page** (target: `DIV.home-wrapper`, while the login iframe overlay was up; synthetic events bypass hit testing):

- Injected `mousemove` (200×), `mousedown` (200×), `mouseup`, `click`, `pointerdown`, `pointerup`, `keydown`/`keyup` (Shift) and (separately) `KeyboardEvent` on `window` — all returned `dispatchEvent(...) = true` (no page listener cancelled them), `event.defaultPrevented=false`, `event.isTrusted=false`. Every one was observed by our capture listeners. Own listener fired synchronously.
- Observed counts: 609 events; bulk timings: `mousemove` 0.1175 ms/event, `keydown` 0.055 ms/event, `mousedown` 0.0875 ms/event (200 each; includes page handlers + our listeners).
- The page already registers window-level capture mouse/keyboard listeners; so the synthetic events traverse real page listener code. I deliberately did **not** dispatch a synthetic click on any login/start control (to avoid triggering login/game flows), so no page UI state change was verified.

**Login iframe** (read/write via CDP isolated world; target point CSS (520,629), `DIV.card-body` white padding, no interactive ancestor):

- Synthetic `mousemove`, `mousedown`, `mouseup`, `click`, `keydown`, `keyup` all dispatched; `isTrusted=false`; `defaultPrevented=false`; all 6 observed by a listener installed in the iframe context. The login page has its own window-level listeners too.

**What this proves / doesn't prove:** Chromium in 海泰浏览器 2.0.28 accepts and propagates programmatically dispatched input; synthetic keyboard and mouse event paths are functional in this environment. It does **not** prove that the game’s `.game-player__event-layer`/cg-sdk will act on synthetic events after login; that needs a post-login run. Static scan found no `isTrusted` checks in the login-stage bundles, which is a mildly positive signal, but the player chunk was not loaded. Synthetic events are the same mechanism as the Android bridge, so the porting approach is plausible; the game layer is the gating test.

---

## 5. OS-level capture and input with `hdc` / `uitest`

### 5.1 Tools and exact commands

- Screenshot (JPEG only — `snapshot_display` rejected `.png` with `suffix must be .jpeg`):
  ```bash
  ~/.harmonybrew/bin/hdc -t 127.0.0.1:45037 shell "snapshot_display -f /data/local/tmp/poc_login_page.jpeg"
  ~/.harmonybrew/bin/hdc -t 127.0.0.1:45037 file recv /data/local/tmp/poc_login_page.jpeg poc/device/screenshots/06_login_page_device.jpeg
  ```
  Output: `process: display 0, file type: jpeg, width: 3120, height: 2080 ... success: snapshot display 0`. Captures the **whole screen**, including browser chrome. Downscale on-device: `snapshot_display -w 1920 -h 1080 -f ...` → command reported writing 1920×1080 JPEG (225 KB).
- Layout dump: `uitest dumpLayout -p /data/local/tmp/layout.json` (returned only browser chrome/root for the web area; not useful for DOM).
- `uitest screenCap -p /data/local/tmp/poc_uitest_cap.png` → 3120×2080 PNG, 2.8 MB.
- OS input: `uitest uiInput click <x> <y>` (also `doubleClick`, `longClick`, `swipe`, `drag`, `keyEvent`, `text` available). No keyboard OS test was done.
- For primitives other than screenshot, plain `hdc shell` with `uitest` is available; `devecocli ui` is unavailable on this host (§1).

### 5.2 Verified OS click into the cloud page

The login iframe covers the whole viewport, so the target was a blank **padding area of the white login card** (no buttons/links/inputs): CSS (520,629) → physical screen (1144,1575) with mapping `x = cssX × dpr`, `y = (outerHeight−innerHeight)×dpr + cssY×dpr` (`chrome offset = 87 CSS px = 191.4 physical px`). Browser window was full-screen at [0,0][3120,2080]; the observed event's `clientX/clientY` confirmed the mapping exactly.

Script `poc/device/scripts/07_os_input.mjs` uses a strict foreground guard: `aa start -a EntryAbility -b com.haitai.htbrowser`, then reads `hidumper WindowManagerService` and refuses to click unless the focused window is `htbrowser0` and the page reports `hasFocus=true`. Result for three clicks:

```json
{"round":0,"command":"... uitest uiInput click 1144 1575","cmdMs":385.1,"cmdToEventMs":387.2,
 "event":{"type":"mousedown","isTrusted":true,"clientX":520,"clientY":629,"screenX":520,"screenY":715,"button":0,"buttons":1,"target":"DIV.card-body"}}
```
Rounds 1/2: cmd 394.2/403.3 ms, end-to-end 398.0/406.0 ms; mousedown/mouseup/click all `isTrusted=true`, same target and coordinates. So **OS-level synthetic touch/click via `uitest` does reach the real cloud page (login iframe) at the expected point**, at ~0.39–0.41 s per click from host command to JS event. (Our iframe listener saw `mousedown` immediately; duplicates in the “all” array were due to test listeners not being removed between rounds.)

**CDP trusted input for comparison:** `Input.dispatchMouseEvent` (mousePressed/mouseReleased) at page CSS (520,629) produced `isTrusted=true` mousedown/up/click at the same target; two rounds: dispatch 12.7/11.5 ms, end-to-end 14.9/28.2 ms. In CDP input, `screenY` is viewport-relative (629), not OS screen.

### 5.3 Focus mishap (disclosed)

While preparing this test, htbrowser had lost foreground to the windowed Huawei browser (`browser0`). The first version of the OS test script did not gate on focus and injected **one** `uitest click` at the htbrowser-mapped physical point (1144,697) while Huawei browser was focused. That click landed in the visible DSH GUI content area, not on a tab or control that closed/navigated anything; no credentials or submit controls were involved. The DSH GUI tabs (`/deveco-cli https://github.com/`, `GitHub - moesnow/`) and the DSH session remained present in later screenshots, and the test tab/none of the browser tabs were affected. The script was fixed immediately with the foreground guard above; no OS-level input was issued after the lead asked to avoid it during the probe window. This is the only misdirected input.

No OS-level input was sent to any button, link, login field, “开始游戏”, or game content. No keyboard input was sent via `uitest`; OS-level keyboard was not tested (synthetic keyboard was tested in §4).

---

## 6. Capture methods and measured coarse latency

All values are wall-clock from this host; median unless stated. Raw data: `poc/device/logs/06_latency_capture.json`, `06_commands.log`, `08_background_covered.json`, `08_background_tab.json`, `07_os_input.json`.

| Method | Target / conditions | Latency | Notes |
|---|---|---|---|
| CDP `Runtime.evaluate` round-trip | trivial `1+1`, 30 samples | **median 4.28 ms** (2.23–13.63) | loopback CDP; 4.54 ms median while covered |
| CDP `Page.captureScreenshot` JPEG q80 | viewport 3122×1890, 5 samples | **median 212.22 ms** (198.13–239.47) | browser content only; works while covered; hangs on hidden tab |
| CDP `Page.captureScreenshot` PNG | viewport 3122×1890, 2 samples | 2432–2585 ms | 4.4 MB; too slow for frame capture |
| CDP screenshot at 1920×1080 emulation | JPEG q85, 3 samples | **median 172.04 ms** (169.3, 172.0, 391.9) | content-only; theoretically ~5.8 fps |
| `hdc snapshot_display` + `file recv` | full display 3120×2080 JPEG, 5 runs | **median 542.82 ms** total (524.0–598.1); capture phase 417.03 ms; recv phase 135.28 ms | 478 KB local file; includes browser chrome; ~1.8 fps |
| `hdc snapshot_display -w 1920 -h 1080` + recv | downscaled 1920×1080 JPEG, 1 run | 583.96 ms total (capture 470.0 + recv 113.9) | 225 KB; downscaling did not reduce time materially |
| `uitest screenCap` + recv | full screen PNG, 1 run | 857.36 ms total (capture 723.87 + recv 133.50) | 2.8 MB; slow, large |
| JS canvas 1920×1080: `drawImage` + 1-px `getImageData` | synthetic 1920×1080 canvas → canvas, 10 samples | 65.4–95.6 ms after warm-up (first 183.7) | `getImageData` added a sync readback; pure draw timed at 13.3 ms for the video case |
| JS `canvas.toDataURL('image/jpeg', 0.8)` | 1920×1080, 5 samples | **72.4–96.6 ms** | base64 length 89,019 chars |
| JS `canvas.toDataURL('image/png')` | 1920×1080, 3 samples | 177.1–207.2 ms | 688,142 base64 chars |
| JS `canvas.toBlob('image/jpeg', 0.8)` | 1920×1080, 3 samples | 73.2–175.9 ms | async |
| JS `OffscreenCanvas.convertToBlob('image/jpeg', 0.8)` | 1920×1080, 1 sample | 111.1 ms | offscreen path works |
| Synthetic **video** → canvas | canvas `captureStream()` → `<video>` (1920×1080) → `drawImage` → JPEG q0.8 | drawImage 13.3 ms; encode 32.0 ms | `videoWidth=1920`, `videoHeight=1080`, readyState=4; base64 97,795 chars; `requestVideoFrameCallback` registered but no callback meta captured in the 2 s race (canvas stream) — existence/function confirmed separately |
| Synthetic DOM event dispatch | 200 iterations each in page | mousemove **0.1175 ms**, mousedown **0.0875 ms**, keydown **0.055 ms** per event | includes handlers/listeners |
| OS input via `uitest uiInput click` | 3 clicks into login iframe blank area | **387.2 / 398.0 / 406.0 ms** host command → JS `mousedown` | hdc/uitest startup dominated (~385–403 ms command) |
| CDP `Input.dispatchMouseEvent` | 2 clicks, same page point | dispatch 12.7/11.5 ms; end-to-end 14.9/28.2 ms | trusted events `isTrusted=true` |

**Viability for 1920×1080 at 1–5 fps (screenshots):**

- **5 fps needs ≤200 ms/frame.** CDP 1920×1080 JPEG is around that (~172 ms median) and JS canvas JPEG from a synthetic frame is faster (~72–97 ms) *if* the game video can be drawn. hdc full-screen captures (~543 ms, 1.8 fps) are too slow for 5 fps and include browser chrome; downscaling doesn't help.
- **1–2 fps is comfortably achievable** with browser/CDP/JS methods, and marginal with hdc screenshots.
- None of these measured the **real cloud-game stream**. WebRTC decode + drawImage(video) + encode may be slower than the synthetic tests; this is the key thing to measure post-login. Real 60 fps frame capture through canvas/toDataURL is clearly not realistic (canvas JPEG alone is ~10 fps upper bound at 1920×1080); a low-rate vision loop is the feasible target.
- JS `drawImage(video)` worked for a synthetic 1920×1080 media stream (13.3 ms draw). The real stream's source (WebRTC) and any protected-content/hardware-overlay concerns are untested.
- Eval round-trip of ~4 ms (and sub-ms DOM event dispatch) makes DOM-driven automation responsive once the page is in the right state; OS input at ~0.4 s/event is only viable for coarse taps, not gameplay.

---

## 7. Covered / background / tab-inactive behaviour

Scripts `08_background.mjs`, `08b_background_tab.mjs`; logs `08_background_covered.json`, `08_background_tab.json`. Measurements after installing a `requestAnimationFrame` counter and a 100 ms `setInterval` counter in the page.

- **Covered by another app (and/or browser window not focused):** while a different app (the lead’s M7A ArkWeb Probe) was foreground, the test page reported `visibilityState='visible'`, `document.hasFocus()=false`, `hidden=false`; over ~3.04 s it advanced **352 rAF callbacks (~115.76/s)** and 30 intervals (~9.87/s). No visibilitychange. CDP eval still ~4.54 ms median; `Page.captureScreenshot` succeeded in **235.9 ms** (440 KB JPEG) while covered. So a covered-but-not-minimized desktop browser keeps rendering on HarmonyOS with this browser. (This is not the same as backgrounding the browser app itself.)
- **Tab inactive (same window):** I activated the pre-existing `扩展程序` tab via CDP `Target.activateTarget` for the test (contents untouched), then reactivated our tab. While hidden: `visibilityState='hidden'`, `hidden=true`, rAF delta **0** over 3 s, interval counter ran at **~0.99/s** (throttled), CDP evaluation still worked, and **`Page.captureScreenshot` never returned — it hung until our 60 s timeout**. After reactivating our tab: visibility went back to `visible`, rAF resumed at **~120.33/s**, interval ~10.13/s; the same CDP connection worked again. So only the **active, visible tab** is safe for frame capture; inactive tabs stop rendering and screenshot requests block.
- CDP WebSocket connection survived the covered and hidden periods (the same attached connection was used for eval after restore). 
- **Extension relay survival was not testable** (no relay extension socket ever existed). A native ArkWeb HAP avoids tab-visibility hazards by owning the Web component and foreground lifecycle. The screen must be kept awake / app foreground; this POC did not test screen-off/minimized-app behavior.

---

## 8. Verdict: what is reproducible on HarmonyOS via browser+relay vs needs a native ArkWeb HAP

### 8.1 What this device run actually proved

| Capability needed by the Android web-cloud host | Observed on HarmonyOS device (this POC) | Reproducible via existing browser+relay? |
|---|---|---|
| Load official cloud page, desktop mode | Yes, 海泰浏览器 2.0.28 / Chromium 132, default desktop UA, page title + login QR rendered | Page load yes; **relay control no** (extension socket absent); control only via unsupported CDP fallback |
| New tab without disturbing DSH tab | Yes via CDP `Target.createTarget` (new 海泰 tab); DSH GUI was in a different browser and untouched; pre-existing 海泰 tabs untouched | Relay `open` failed (no socket); CDP worked |
| Arbitrary JS/DOM inspection (Vue/Pinia, selectors, resources) | Yes via CDP `Runtime.evaluate`; Vue app + Pinia + webpack chunk found; stores empty at login | Relay would provide eval if connected; currently **no** |
| Synthetic `MouseEvent`/`KeyboardEvent` | Yes — dispatched/observed in parent and login iframe; `isTrusted=false`; page-level handlers exist; not validated on game layer | Primitive works in this Chromium; relay could call the same `Runtime.evaluate` |
| OS-level click | Yes via `uitest uiInput click` into login iframe; trusted events; ~0.4 s | Not via relay; requires hdc/OS and foreground browser; too slow for gameplay |
| Browser/JS frame capture | Yes for synthetic canvas and synthetic live video → JPEG (~72–97 ms canvas, ~45 ms video path); real game stream untested | `Page.captureScreenshot` (~5.8 fps at 1920×1080) and JS capture work; relay `/shot` would work if connected; **real WebRTC stream capture not yet proven** |
| OS-level screenshot | `snapshot_display` JPEG full screen works (~543 ms, 1.8 fps), downscaled 1920×1080 supported (~584 ms) | Product path doesn't have hdc; useful for POC/validation only |
| 1920×1080 layout | Page lays out correctly under CDP emulation; actual 海泰 viewport is 1419×859 CSS @2.2 | Needs viewport emulation/zoom or native Web component sizing |
| Keep rendering while covered / background | Covered window keeps ~116 fps; inactive tab stops rAF and blocks screenshot | Active-tab requirement is a real constraint; native HAP can keep the WebView active |
| Relay/extension connection + persistence | **Not available** — relay had 0 sockets/sessions; expected extension not installed | Blocker |
| Login iframe handling | Cross-origin; parent JS cannot read/click inside; CDP can inspect via frame contexts; QR login appeared; parent hit test is fully blocked by the iframe while open | Login is a manual user step; the project bridge should not handle credentials |
| Pinia store access / game SDK hooks | Pinia exists but empty at login; no game layer; unverified | Needs post-login test |
| Frame capture of the actual cloud game | No cloud game was started (by design) | Needs a consenting, logged-in post-login test |

The complementary **native ArkWeb probe** result (lead's, login/lobby level) is reported separately in §8.3.

### 8.2 What likely needs a native ArkWeb HAP

- **Reliable product hosting** of the cloud page: owning the Web component lifecycle, keeping it foreground/awake, setting a 1920×1080 CSS viewport (or equivalent), avoiding user-tab/foreground fragility and the unsupported CDP debug port. 海泰浏览器 + relay is a useful POC harness, not a deliverable architecture; the relay extension is not even present here.
- **JS bridge**: `javaScriptProxy`/`runJavaScript`/WebMessagePort (see task-2) instead of CDP. The lead's probe already injected the original 92 KB Android `bridge.js` into ArkWeb and its `probe()` returned the login state; WebMessagePort ArrayBuffer transport worked. So injecting the existing bridge JS is proven at login/lobby level. Still to port/verify: the full host-side bridge command protocol and the production `captureFrame` shim (the probe used a shim that returned a 320×180 frame).
- **Input**: synthetic DOM events may still be sufficient (same as Android), so a native system-input injector may not be needed; verify synthetic input acceptance on the game event layer first. If trusted input is required, a HAP-level input path or DOM/OS bridge must be evaluated; `uitest` is not available to a normal app.
- **Frame capture**: the lead's ArkWeb probe showed `canvas.drawImage(video)` works and WebMessagePort ArrayBuffer frames work; the bridge's `captureFrame` via a shim delivered a 320×180 RGBA frame, and a 1920×1080 RGBA frame (8,294,400 bytes) crossed WebMessagePort in ~100 ms. Still to verify: full 1920×1080 frames from the real cloud-game WebRTC video (non-black/untailed), end-to-end 1–5 fps with the real stream, and production decode/encode CPU cost. If real video cannot be drawn or is too slow, fall back to native WebView/component snapshot or screen capture, and/or an OCR/vision loop at low fps.
- **Login**: the cross-origin login iframe and QR flow require a human to log in once; ArkWeb HAP should persist the login session/cookies (check ArkWeb cookie store) or rely on a logged-in cloud session. This POC did not test login persistence.

### 8.3 Complementary native ArkWeb probe (lead, reported; not measured by this task)

The lead separately ran an ArkWeb probe app (`M7A ArkWeb Probe`, bundle `com.dshremote.app`, since uninstalled) on the same device against the same cloud page. The lead reported:
- ArkWeb **7.0.0.117** (Chromium **144.0.0.0**) loaded the desktop cloud page <https://sr.mihoyo.com/cloud/>.
- The **original 92 KB Android `bridge.js`** was injected and ran; its `probe()` returned **`entryState=login`, `loggedIn=false`** — matching the login state observed in 海泰浏览器 above.
- **WebMessagePort `ArrayBuffer`** frame transport worked: a **1920×1080 RGBA** frame (8,294,400 bytes) took **~100 ms**; the bridge's `captureFrame` via a shim delivered a **320×180 RGBA** frame.
- **`canvas.drawImage(video)`** worked in ArkWeb.

This is actual device evidence (from the lead) that the native ArkWeb route is viable at login/lobby level, including the original bridge script, binary frame transport and `drawImage(video)`. It does not cover the post-login game stage; that remains the main open question. Combine with task-1/task-2 outputs for the architecture recommendation.

### 8.4 Biggest unknowns / recommended next tests (post-login, with user consent)

1. **Authenticate once manually** (user does QR login in a browser/ArkWeb), then start the game only with explicit authorization (cloud-game time cost), and verify:
   - `.game-player`, `.game-player__video`, `.game-player__event-layer` exist and their dimensions/classes at 1419×859 and 1920×1080;
   - Pinia stores are populated after entering the game; `webpackChunkcloudgame_web_app`/`mouseMove` hooks used by the bridge resolve;
   - synthetic mouse/keyboard events on the event layer actually drive the game (and whether `isTrusted` matters);
   - `drawImage(video)` from the real WebRTC video works (non-black frame, no taint/DRM), at what 1920×1080 rate, and whether `requestVideoFrameCallback` fires usefully;
   - whether the 1–5 fps screenshot loop is fast enough with the real stream and what CPU/memory cost it adds;
   - post-login behaviour in ArkWeb specifically: game selectors, Pinia stores, synthetic input on the event layer, the real WebRTC stream → canvas capture, 1920×1080 `captureFrame` output, and the production host-side bridge protocol (instead of the probe's `captureFrame` shim).
2. **Relay path:** install/authorize the expected `OpenClaw Ultron Browser Relay` (or adapt the relay server to the installed `Ultron Browser Agent` if that is intended), click attach, confirm `relayctl status` shows sockets/sessions and `relayctl eval` works; it was never validated here. Even if it works, its production suitability is questionable compared with a native HAP.
3. **Network:** investigate the two `ERR_CONNECTION_CLOSED` log-upload requests and the transient “网络异常” toast; verify streaming quality/latency from this network before building around browser capture.
4. **Durability/lifecycle:** test minimized app, screen off/lock, and long-run rendering; the native HAP must manage keep-awake/foreground (the covered-window result is encouraging, the inactive-tab result is a warning).
5. **Anti-bot/ToS:** `web.59822cd2.js` records input actions; whether automation is detected or permitted is a product/legal risk. This POC made no attempt to evade detection.
6. **Browser expectation:** confirm with the lead whether the “海泰浏览器 showing DSH GUI in `browser0`” assumption is stale; on this device `browser0` was 华为浏览器 and 海泰浏览器 was a separate, not-running app. Do not rely on 海泰 being the DSH GUI browser for future tests.

---

## 9. Cleanup and final state

After the lead reported the probe finished and was uninstalled (`com.dshremote.app` uninstalled, no other window to activate):

- **Closed:** the test tab `E1E8697F8C4755E721A29D7B8FFD6D38` (海泰 tab “云·星穹铁道”) via CDP `Target.closeTarget` at 2026-12-20T17:25:54+08:00. `poc/device/logs/09_cleanup.json`: `success: true`, `testTabStillPresent: false`; the only remaining htbrowser page targets are the pre-existing **“扩展程序”** (`haitai://extensions/`) and **“百度一下，你就知道”**.
- **Left running:** 海泰浏览器 2.0.28 (launched by this POC; it was not running before) in the background with those two pre-existing tabs. I did not close the app, because that could close the restored user tabs.
- **Restored foreground:** 华为浏览器 (`com.huawei.hmos.browser`) via `aa start -a MainAbility -b com.huawei.hmos.browser` → `Focus window: 1476` (`browser0`); `htbrowser0` is background (`ZOrd -1`). Final screenshot `poc/device/screenshots/11_final_state_huawei_browser.jpeg` shows the DSH GUI with its two tabs intact (`/deveco-cli https://github.com/`, `GitHub - moesnow/`, address `127.0.0.1:3080`). The lead's probe app was uninstalled by the lead; no probe window remains.
- **Relay state at end (unchanged):** `sockets: []`, `sessions: []` (`poc/device/logs/relay_status_final.json`). The expected extension relay was never available.
- DSH GUI tabs and other user tabs were not closed, navigated, or edited by this POC. One misdirected OS click is disclosed in §5.3.
- **No login, no credentials, no “开始游戏”, no cloud-game time used.**
- Evidence: `poc/device/logs/09_cleanup.json`, `09_cleanup.out`, `relay_status_final.json`, `10_final_focus.txt`, `screenshots/11_final_state_huawei_browser.jpeg`.

---

## 10. Evidence index

**Scripts** (`poc/device/scripts/`):
- `cdp_lib.mjs` — tiny loopback CDP client helper (browser WS/session attach/evaluate/target create/close).
- `01_open_cloud.mjs` — created the new 海泰 tab via CDP, navigated to the cloud page, saved before/after state and events.
- `02_inspect_cloud.mjs` — waited for the SPA, dumped DOM/Pinia/webpack/resources/capability state and screenshot.
- `03_capabilities.mjs` — detailed Vue/Pinia/iframe/selectors/layout/listener probe.
- `04_frame_inspect.mjs` — cross-origin login iframe inspection via CDP frame contexts and overlay hit tests.
- `05_synthetic_input.mjs` — synthetic mouse/keyboard dispatch and observations in parent and login iframe.
- `06_latency_capture.mjs` — eval RTT, synthetic canvas/video capture, CDP screenshot, hdc `snapshot_display` (+downscale), uitest screenCap, 1920×1080 emulation.
- `07_os_input.mjs` — focus-guarded `uitest` clicks + CDP trusted input into the login iframe.
- `08_background.mjs` — covered-window rAF/timer/CDP/screenshot test.
- `08b_background_tab.mjs` — inactive-tab visibility/rAF/screenshot test (restores the test tab as active).
- `09_cleanup.mjs` — closes only the test tab and records the remaining tabs.

**Key logs** (`poc/device/logs/`):
- `relay_status_after_launch.json`, `relay_tabs_after_launch.json`, `relay_open_error.json` — relay blocker evidence.
- `htbrowser_bm.json` (version 2.0.28), `cdp_targets_initial.json`, `01_targets_before.json`.
- `01_page_state.json`, `02_page_state.json`, `03_capabilities.json`, `03_listeners.json`, `04_frames.json`, `04_iframe_info.json`, `04_iframe_dom.json`, `04_overlay_chain.json`, `05_login_layout*.json`.
- `05_parent_synthetic.json`, `05_iframe_synthetic.json`, `05_iframe_listeners.json`.
- `06_latency_capture.json` (+ `.out`), `06_commands.log`.
- `07_os_input.json` (+ `.out`), `08_background_covered.json`, `08_background_tab.json`.
- `09_cleanup.json` (+ `.out`), `relay_status_final.json`, `10_final_focus.txt`.
- `webapp/` — downloaded login-stage bundles and `bundle_keyword_counts.json` (static scan; URLs listed in §3.3).
- `.out` files preserve the terminal output of each script.

**Key screenshots** (`poc/device/screenshots/`):
- `00_initial_screen.jpeg` — initial state: DSH GUI in 华为浏览器, window `browser0`.
- `03_htbrowser_foreground_check.jpeg` — 海泰浏览器 2.0.28 extensions page (evidence of installed extensions / missing relay extension).
- `04_cloud_page_cdp.jpg`, `05_cloud_page_spa.jpg` — cloud landing page.
- `06_login_page_device.jpeg`, `06_login_page_cdp.jpg` — login QR modal at login stage (device + content-only).
- `07_synthetic_canvas_1920x1080.jpg`, `07_synthetic_video_frame_1920x1080.jpg` — JS frame capture samples.
- `08_hdc_snapshot_lat_*.jpeg` (5 runs), `08_hdc_snapshot_1920.jpeg`, `08_uitest_screencap.png` — OS capture samples.
- `09_login_1920x1080_emulated.jpg` — 1920×1080 viewport test.
- `10_background_cdp_screenshot.jpg` — screenshot while covered.
- `10_after_misfire_state.jpeg` — state after the single misdirected click (shows probe/Huawei windows; DSH GUI still present).
- `11_final_state_huawei_browser.jpeg` — post-cleanup state: Huawei browser (DSH GUI, both tabs) foreground, test tab closed, htbrowser background.

**Environment note:** `devecocli ui` failed with “DevEco Studio installation not found” on this host; all device operations used `/storage/Users/currentUser/.harmonybrew/bin/hdc`. Target serial `127.0.0.1:45037`; device QXS-W10, API 26, display 3120×2080.

