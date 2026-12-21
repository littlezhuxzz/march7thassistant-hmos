# HarmonyOS capabilities for cloud-game automation (task-2)

**Device:** HUAWEI MatePad Edge, model QXS-W10, HarmonyOS 7.0.0.130 (OpenHarmony-7.0.0.130), API 26, `tablet`, 3120×2080, UDID `<redacted>`.
**Target page:** <https://sr.mihoyo.com/cloud/> in PC/1920×1080 mode.
**Date:** 2026-12-20. **Scope:** platform APIs, permissions, build/signing facts and known limits. Detailed Android-code analysis, device POC numbers, and Python dependency tests live in sibling deliverables (`analysis/android-webcloud-architecture.md`, `analysis/device-poc.md`, `analysis/python-runtime.md`); this file cross-references them.

**Status labels used below:** `[DEVICE-PROVEN]` tested on this device (by the lead's ArkWeb probe or `task-4`), `[DOCUMENTED]` official HarmonyOS/OpenHarmony documentation or SDK declaration, `[INFERRED]` reasoned from those, `[UNTESTED]` must be prototyped.

---

## 0. TL;DR

1. **A native ArkWeb HAP is the only viable product host.** ArkWeb on this device is **ArkWeb 7.0.0.117 / Chromium 144.0.0.0** (HarmonyOS 7 default kernel M144; M132 legacy kernel selectable). The lead's probe already `[DEVICE-PROVEN]` loaded the desktop cloud page, injected the unmodified 92 KB Android `bridge.js`, got `probe() → entryState=login`, transported a **1920×1080 RGBA frame (8,294,400 B) through `WebMessagePort` in ~100 ms**, ran the bridge's `captureFrame` shim (320×180), and confirmed `canvas.drawImage(video)` works. The remaining unknown is the **post-login game stage**.
2. **Page compatibility gate is a UA/API check we can satisfy.** The page's own `CompatibilityChecker.check()` requires `RTCPeerConnection`, `RTCDataChannel`, `WebSocket`, `MediaStreamTrack`, and **`H264/90000` in an `RTCPeerConnection` offer SDP**. A separate lock-permission gate requires a desktop **Chrome > 131** UA (with a webview exclusion list). HarmonyOS 7's ArkWeb is Chromium M144 and Huawei's FAQ states ArkWeb supports WebRTC P2P + audio/video streams. **`[DEVICE-PROVEN]` only to login; H264-in-SDP and the real WebRTC stream are `[UNTESTED]`.**
3. **JS bridge:** use `runJavaScriptOnDocumentStart` to inject `bridge.js`, `runJavaScript`/`runJavaScriptExt` for control, and **`WebMessagePort` with `ArrayBuffer`** for frames (string + ArrayBuffer both directions; 8.29 MB proven). No public numeric size limit is documented; community reports say **~2 MB string messages over `postMessage`/WebMessage become slow or drop**, and Huawei's FAQ recommends ports for large data. Prefer binary + chunking/ACK above ~1 MB.
4. **Input:** the project's approach (**synthetic `MouseEvent`/`KeyboardEvent` dispatched in-page**) needs no permission and was observed by the page's real listeners; it is the right path. There is **no usable system-level input injection for a third-party app**: `inputEventClient` (API 26) needs restricted `ohos.permission.CONTROL_DEVICE`; `uitest`/`uinput` are hdc/developer-mode tools (measured ~0.39–0.41 s/click), not app APIs; `@ohos.UiTest` is test-framework only. ArkWeb **keyboard requires the Web component to be focused**; a focused Web consumes key events (no bubbling to ArkUI) and an open IME consumes most keys — synthetic DOM `KeyboardEvent`s bypass this.
5. **OCR:** **Core Vision Kit `textRecognition`** is available on tablet/2in1 (API 10+, `init()`/`release()` API 12+), supports zh-Hans/en/ja/ko/zh-Hant, returns text + boxes from an RGBA_8888 `PixelMap`. It is a system on-device service (init loads the model; docs never mention network or an INTERNET permission); **no explicit "offline" sentence** and no latency figure — mark offline/latency `[UNTESTED]` and verify with the network off. It is present in the **full HarmonyOS SDK 26.0.1.130 (`hms` kits)** installed at `/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default`, not in the OpenHarmony SDK under `~/.harmonybrew`.
6. **Background:** a plain HAP is **suspended a few seconds after leaving the foreground**; the only long-running options are typed continuous tasks (AUDIO_PLAYBACK needs real audio + AVSession; generic TASK_KEEPING on a *tablet* needs a restricted ACL permission). `setWindowKeepScreenOn(true)` applies **only while the window is foreground** and is auto-released in background. So the app must stay **foreground, awake, visible**; cannot be a 24/7 unattended service.
7. **Python/native:** no official Python runtime for apps, no Chaquopy/PySide equivalent. CPython can be embedded as `libpython.so` cross-built with the OHOS NDK (community practice; `tpc_c_cplusplus`/lycium has CPython adapters), but every C extension (NumPy/OpenCV/ONNX/ncnn) must be cross-built for OHOS; mobile/tablet apps **cannot `exec` bundled ELFs** (PC/HNP test scenario is the exception). OpenCV/ncnn/ONNX Runtime have no official OHOS distributions; they are source-buildable (community evidence), and MindSpore Lite is the official alternative. Detailed dep tests: `analysis/python-runtime.md`.
8. **Recommendation (build-vs-buy):** **Build a native ArkWeb HAP** (`Web` + ArkTS) and **buy/use system OCR (Core Vision Kit)**; reuse `bridge.js` for the page side; reimplement the host command protocol in ArkTS; add a small native C++ (OpenCV/ncnn) or MindSpore Lite component only if template matching/OCR accuracy forces it. Keep the "thin bridge + external Python" as a **fast validation path** (requires a companion host), not the product. Full embedded CPython is the highest-risk path and should be deferred.

---

## 1. Baseline facts (tested / read from device)

| Item | Value | Evidence |
|---|---|---|
| OS / API | HarmonyOS 7.0.0.130 (`OpenHarmony-7.0.0.130`), API 26 | `hdc shell param get const.product.software.version` / `const.ohos.apiversion` |
| Device type | `tablet`; display 3120×2080 | `const.product.devicetype`, `devecocli ui display list` |
| ArkWeb | **ArkWeb 7.0.0.117, Chromium 144.0.0.0**; both `com.huawei.hmos.arkwebcore` (M144) and `…arkwebcorelegacy` (M132) installed | Lead's ArkWeb probe; `bm dump -a`; `[DOCUMENTED]` HarmonyOS 7.0 → M144 default, M132 optional ([web-component-overview](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-component-overview); `setActiveWebEngineVersion` API 20/26, `getActiveWebEngineVersion`) |
| hdc / tools | hdc works (wireless debugging); `/bin/uitest` 7.0.0.1, `/bin/uinput`, `/bin/snapshot_display` present | `task-4`; local `hdc` JSON reveals hdc requires **Developer options → debugging enabled** (`[DOCUMENTED]` hdc guide) |
| Local SDKs | OpenHarmony SDK 26.0.0.38 at `~/.harmonybrew/opt/ohos-sdk`; **full HarmonyOS SDK 26.0.1.130 with `hms` kits** at `/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default` (includes `@kit.CoreVisionKit`) | directory inspection |
| Sign-in state | `devecocli auth status` → **Not logged in**; existing debug profiles/certs in `~/.ohos/config`; the device UDID is in existing profiles (e.g. `agy-remote`) | `devecocli auth status`; `.p7b` inspection |

ArkWeb kernel-switch API: `webview.WebviewController.setActiveWebEngineVersion(ArkWebEngineVersion)` (API 20, static, before `initializeWebEngine`); `getActiveWebEngineVersion()`; `M144 = 3` (API 26), `M132 = 2` (legacy in 7.0), `ARKWEB_EVERGREEN = 99999` (API 23). For this project, **stick with system default M144**; M132 is a debugging fallback. The device's ArkWeb version can be logged at runtime via `getActiveWebEngineVersion()`.

---

## 2. Loading the cloud page in ArkWeb

### 2.1 Web component essentials

- `Web({ src: 'https://sr.mihoyo.com/cloud/', controller })` + `ohos.permission.INTERNET` in `module.json5` (`[DOCUMENTED]` ArkWeb overview). Load-once automation page should also set:
  - `.javaScriptAccess(true)` (default true; keep explicit),
  - `.domStorageAccess(true)` — **DOM Storage is disabled unless set true** (SDK jsdoc: `undefined` → false); the page uses localStorage for settings/agreement/AB state (`task-4` observed many keys),
  - `.databaseAccess(true)` (default true; needed for IndexedDB/web SQL if the SDK uses it),
  - `.mixedMode(MixedMode.All)` only if the site loads any HTTP subresource (it is HTTPS; prefer default),
  - `.onPageBegin` / `.onPageEnd` / `.onControllerAttached` for lifecycle; the global bridge object must be registered before load (`registerJavaScriptProxy` takes effect on next page load; `onControllerAttached` is the documented place),
  - `.mediaPlayGestureAccess(false)` to allow video/audio to start without a user click (default requires a gesture for audible video; muted video is exempt). `[DOCUMENTED]` SDK jsdoc; important for an unattended start after login.
- **Cookies**: ArkWeb has `webview.WebCookieManager` (`configCookieSync`, `saveCookieAsync`, …); cookies are flushed every 30 s. **Caveat:** on PC/2in1 and Tablet devices, **session cookies are not persisted to disk even with `saveCookieAsync`** and are lost when the app process dies. Persistent cookies (with expiry) are kept. Login state must therefore be re-established if the site relies on session cookies and the app is restarted; `[UNTESTED]` for this site. Consider not killing the process, or checking `document.cookie` persistence after restart.
- **Network**: app-sandbox networking works over HTTPS with INTERNET permission; no extra entitlement. The page loads cross-origin login iframe (`user.mihoyo.com`) and API hosts; cookies/third-party cookies are needed for that iframe — ArkWeb supports it by default (no "block third-party cookies" switch documented for the normal path). If login needs the page's iframe session, keep the Login iframe alive.

### 2.2 User-Agent / PC mode / 1920×1080

- Default UA format (`[DOCUMENTED]` [User-Agent guide](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-default-useragent)):
  `Mozilla/5.0 (Tablet; OpenHarmony 7.0) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36 ArkWeb/<version> ...`.
  Without the word `Mobile`, the HTML **meta viewport is ignored by default**; set `.metaViewport(true)` if you want the page's viewport respected, or rely on its fixed-width meta.
- **Override the UA to a desktop Chrome UA** before load, via `onControllerAttached` + `controller.setCustomUserAgent(...)`. The Android app uses exactly this pattern (`uaForViewportMode()` in `repo/Android/.../WebCloudHost.kt:258`: desktop `Mozilla/5.0 (Windows NT 10.0; Win64; x64) ... Chrome/<major>.0.0.0 Safari/537.36`, mobile variant for login portrait). Keep Chrome major ≥ 131 (HarmonyOS 7 default UA is already 144). From API 20, `setAppCustomUserAgent()` / `setUserAgentForHosts()` set it app-wide before creating the Web component.
- **Why it matters (page's own gate, static analysis of `web.59822cd2.js`):**
  - `CompatibilityChecker.check()` (in `cg-sdk.69e7b43b.js`, re-exported) returns `hasWebRtc && hasWebSocket && hasMediaStreamTrack && hasH264Decoder`; `hasH264Decoder` creates `new RTCPeerConnection({sdpSemantics:'unified-plan'})`, adds recvonly audio+video transceivers, `createOffer()`, and checks `offer.sdp.includes("H264/90000")`. On `false`, the app shows `comp_check_fail_msg` (“当前浏览器无法运行…”) and refuses to launch.
  - A second store (`web_check_lock_permission_box_v2_store`) defaults to `{equal:{browserName:"Chrome",client:"desktop"}, greaterThan:{browserVer:"131"}, exclude:[… "HuaweiBrowser", … "Edg", "Firefox" …]}`; this gates mouse/keyboard lock permission prompts in the player (not the whole page). ArkWeb's UA must not contain any excluded token (the default UA has `ArkWeb`, not `HuaweiBrowser`; verify with `UAParser` result). The build we scanned has `client` forced to `desktop`.
  - `hasHevcHardwareDecoder` uses `VideoDecoder.isConfigSupported(...)` and `hasInsertableStreams`; **HEVC/Canvas mode is optional** — the default H.264 path needs none of it. Prefer H.264 to avoid depending on WebCodecs HEVC.
  - `[UNTESTED]` that ArkWeb's SDP really includes `H264/90000`; this is the single most important page-gate test after login.
- **1920×1080 layout:** the page lays out correctly at a 1920×1080 CSS viewport (`task-4` CDP emulation, no horizontal overflow). Options:
  - Let the page fill a Web component sized to the 16:9 content area; its own CSS scales. CSS px size on this 3120×2080 device at density ~2.2 is ~1419×945, not 1920×1080.
  - To force a 1920×1080 *layout* (Android approach): inject a document-start/early script or rewrite the viewport meta to `width=1920,height=1080,initial-scale=<widthPx/density/1920>,minimum-scale=…,maximum-scale=…` (see `gameViewportContent()` in `WebCloudHost.kt:294`). In ArkWeb you can do this with `runJavaScriptOnDocumentStart` (before page JS) or by `runJavaScript` in `onPageBegin` (race-prone). `initialScale` / `zoomAccess` are Web attributes; the viewport meta is the reliable way. The page's own meta is `width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no`; without the `Mobile` UA token meta viewport is off by default, so also set `.metaViewport(true)` if you use the page's meta.
  - `[UNTESTED]` whether the cloud-game stream resolution honors 1920×1080 because of CSS viewport or only because of its own "画质" setting; 1920×1080 video is the expected capture size either way.

### 2.3 JS bridge options (all `[DOCUMENTED]` except where noted)

| Mechanism | API | Direction & return | Best use | Notes |
|---|---|---|---|---|
| `javaScriptProxy` (attribute) / `registerJavaScriptProxy` | API 8/9+; object form API 12+; register after init | JS→ArkTS method calls | control/query commands | Sync methods; `asyncMethodList` (API 12) for long calls; return types: string/number/boolean, Dictionary/Array (≤10 levels, 1e4 items/level), Object (needs `methodNameListForJsProxy`), Promise (callback no return value); `permission` JSON restricts which URLs may call which method; injected into **all frames**; objects appear only after next (re)load; call `deleteJavaScriptRegister` to avoid leaks. |
| `runJavaScript(script)` | API 9 | ArkTS→JS, returns `string` (or null) | evaluation/control | Must be called after load (e.g. `onPageEnd`); Promise/async JS must be awaited inside the snippet; `17100003` if JS returns an empty ArrayBuffer. |
| `runJavaScriptExt(script)` | API 10; ArrayBuffer input API 12 | ArkTS→JS, returns `JsMessageExt` (`getString/getNumber/getBoolean/getArrayBuffer/getArray/Object`) | small binary returns | `script` may be `string \| ArrayBuffer`; supports richer return types; do not use for multi-MB frames; error description truncated to 2048 chars (API 22 `getErrorDescription`). |
| `WebMessagePort` | API 9/10; extended API 10 | bidirectional, async; `string \| ArrayBuffer` | **frames and high-rate data** | `createWebMessagePorts()` → one port to JS with `controller.postMessage('__init_port__', [port0], '*')`; JS uses `window.addEventListener('message', e => { if (e.data==='__init_port__') port=e.ports[0] })`; ArkTS side `port1.onMessageEvent(cb)` / `port1.postMessageEvent(msg)`; **must register `onMessageEvent` before sending**; JS `port.postMessage(arrayBuffer)`; close ports on teardown. `WebMessageExt`/`postMessageEventExt` adds NUMBER/BOOLEAN/ARRAY/ERROR types. |
| Document-start injection | `javaScriptOnDocumentStart` (API 11) / **`runJavaScriptOnDocumentStart` (API 15)** | ArkTS→page before page JS | inject `bridge.js`, UA/feature shims | `ScriptItem[]` + `scriptRules` (URL glob) — runs on matching pages before any page JS; `runJavaScriptOnDocumentStart` runs after document object creation and in **array order**; do not combine with the older API; identical scripts are deduplicated; `javaScriptOnDocumentEnd`/`runJavaScriptOnDocumentEnd` for end-of-parse. Lead's probe injected the unmodified 92 KB bridge at login (`[DEVICE-PROVEN]`). |

**Frame transfer (recommended):** bridge `captureFrame(format='jpeg'|'rgba', crop, quality)` → canvas `drawImage(video)` → either `canvas.toBlob(..., 'image/jpeg', q)` → `await blob.arrayBuffer()` → `port.postMessage(ab)` (no base64), or `getImageData` → `ArrayBuffer` for RGBA; send a small JSON header message (string) then the binary message on the same port, correlate by `reqId`. Device evidence: `[DEVICE-PROVEN]` 1920×1080 RGBA (8,294,400 B) over the port in **~100 ms**; synthetic 1920×1080 JPEG encode was 72–97 ms in the browser (task-4); real WebRTC stream untested.
**Size limits:** no numeric limit is published for `runJavaScript`, `runJavaScriptExt` or WebMessage messages. Community reports (Huawei forum, API 26) of **~2 MB JSON strings via `postMessage` becoming slow or occasionally lost**, and Huawei's JSBridge-vs-port FAQ explicitly recommends **WebMessagePort for large files/images**. `getErrorDescription` truncates at 2048 chars (not a general result limit). Design rule: keep control messages < ~100 KB strings; use ArrayBuffer chunks of **32–64 KB** with ACK/backpressure if a single message ever exceeds ~1–2 MB; the 8.29 MB single ArrayBuffer test shows the transport can handle large binary, but there is no flow control. `[DEVICE-PROVEN]` ≠ guaranteed at every size/frequency.

**Other ArkWeb notes:** `WebviewController.setWebDebuggingAccess(true)` enables DevTools; not needed in production. `webview.WebviewController.postMessage` name must match what JS listens for. If the site navigates (login redirect, game start), re-inject the bridge with `runJavaScriptOnDocumentStart` rules for the whole `sr.mihoyo.com` origin rather than a one-shot `runJavaScript`.

---

## 3. Does the cloud game page work in ArkWeb on this device?

| Capability | Status | Evidence / reasoning |
|---|---|---|
| Load desktop page | `[DEVICE-PROVEN]` | Lead's ArkWeb probe loaded the page; `probe()` → `login`; same in 海泰浏览器 (`task-4`). |
| Page compatibility gate (`CompatibilityChecker`) | `[UNTESTED]` at runtime | Code requires RTCPeerConnection/RTCDataChannel/WebSocket/MediaStreamTrack + H264 in SDP. ArkWeb FAQ says WebView supports WebRTC P2P and audio/video streams. Need a 5-line probe in the HAP: `RTCPeerConnection` offer → check `H264/90000`, plus `hasWebRtc/hasMediaStreamTrack`. |
| WebRTC media receive (H.264) | `[UNTESTED]` with real stream | Static bundle is heavily WebRTC (152 RTCPeerConnection refs; server signaling over WebSocket + DataChannel); no MediaSource/SourceBuffer in the login-stage bundle. The Android bridge's `.game-player__video` capture implies a `<video>` element fed by a WebRTC track. |
| `canvas.drawImage(video)` | `[DEVICE-PROVEN]` for synthetic stream/shim, `[UNTESTED]` for real stream | Lead's probe + task-4 synthetic canvas→captureStream→video test (drawImage 13 ms at 1920×1080). |
| Real WebRTC video → drawImage | `[UNTESTED]` | Key post-login test; check for black frames/DRM/overlay restrictions, `videoWidth≥1920`, taint, and `requestVideoFrameCallback`. |
| WebGL / WebGL2 | `[DOCUMENTED]` supported; WebGPU not supported (as of 2026) | ArkWeb M144; HarmonyOS forum answer: graphics capability is WebGL 1.0/2.0, WebGPU not open; no WebGPU → site has WebGL fallback (task-4 observed WebGL true). |
| WebCodecs `VideoDecoder` / HEVC canvas path | `[UNTESTED]` | Only optional; default H.264 path should avoid it. HEVC mode would need `VideoDecoder.isConfigSupported` + `RTCRtpReceiver.createEncodedStreams`; not required unless H.264 fails. |
| Pointer lock (`requestPointerLock`) | `[DOCUMENTED]` supports complete pointer lock **from API 22**, requires `ohos.permission.LOCK_WINDOW_CURSOR` (normal, system_grant, API 22) | OpenHarmony FAQ “无法使用requestPointerLock鼠标锁定功能” + permission list. The page's own lock gate (Chrome desktop >131) can be satisfied by spoofed UA. `[UNTESTED]` whether the game requires lock and whether the call succeeds in ArkWeb. |
| Keyboard lock (`navigator.keyboard.lock()`) | `[UNTESTED]` | Chromium API; HarmonyOS 7 is M144 (upstream support), but ArkWeb may not expose it; requires fullscreen. The Android bridge never relied on it. |
| Hardware keyboard / focus | `[DOCUMENTED]` Web must be focused; focused Web **consumes** key events and does not bubble to ArkUI; IME consumes most keys when a web input is focused | [Web focus management](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-focus), [physical keyboard FAQ](https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-input-2). Use `controller.requestFocus()` / `.focusable(true)`; for game keys, avoid focusing web inputs and send synthetic `KeyboardEvent`s; optionally intercept `onInterceptKeyboardAttach` (API 13+) to suppress the soft keyboard. |
| User activation | `[DOCUMENTED]` WebRTC receive does not need getUserMedia permission; autoplay of audible video needs a gesture unless `mediaPlayGestureAccess(false)`. Pointer lock requires a trusted user gesture (per browser spec). | Since automation never produces a trusted activation, the page's pointer/keyboard lock may need a one-time real click, or the page may not require lock for mouse events. `[UNTESTED]` post-login. |
| Fullscreen | `[DOCUMENTED]` page's `requestFullscreen()` exists; browser fullscreen may be needed for keyboard lock; ArkWeb supports fullscreen video overlay API 26 (H264/H265, not on PC/2in1) | Not required for the automation path. |
| App sandbox network | works (INTERNET); cross-origin login iframe loads; two log-upload requests failed with `ERR_CONNECTION_CLOSED` and a transient "网络异常" toast in the browser POC | `task-4`; verify streaming network quality separately. |
| Anti-bot / ToS | Page records input actions (`actionRecoder`, `keyRecoder`; bridge already drives synthetic events) | Product/legal risk; see `task-1` and `task-4` §8.4. Not a technical blocker. |

**Verdict on page compatibility:** likely yes (Chromium 144, WebRTC, WebGL), with two hard checks still open: (a) H.264 in SDP, (b) the real game stage/stream. The page's compatibility code is the exact check to replicate in the HAP before/after login.

---

## 4. Input injection

### 4.1 DOM synthetic events (recommended)

- Mechanism: `runJavaScript` / bridge method dispatches `MouseEvent`/`PointerEvent`/`KeyboardEvent` on `window`, the `.game-player__event-layer`, or specific elements; this is exactly what `repo/Android/app/src/main/assets/webcloud/bridge.js` does (e.g. `dispatchMouse` ~:1198, `createKeyboardEvent` ~:1247, key dispatch ~:2070).
- `[DEVICE-PROVEN]` at login stage on this device (海泰浏览器): synthetic `mousemove`/`mousedown`/`mouseup`/`click`/`pointerdown`/`pointerup`/`keydown`/`keyup` were observed by page listeners, `isTrusted=false`, no `defaultPrevented`, no errors; sub-ms per event. Static scan of login-stage bundles found **no `isTrusted` checks**; the game-player chunk is loaded later and is `[UNTESTED]`.
- No permission required. Works even when the page/tab isn't focused (DOM dispatch bypasses hit testing) and while another window covers the app, as long as JS still runs (but see background freeze).
- The bridge's trust model: the injected bridge is reachable from the page and only the host drives it. For a production HAP, restrict `javaScriptProxy`/port origins and only load `https://sr.mihoyo.com`.

### 4.2 System-level / native input

| Option | Availability | Verdict |
|---|---|---|
| `inputEventClient.create{Keyboard,Mouse,Touch}Controller()` / `injectEvent` | API 26; **ohos.permission.CONTROL_DEVICE** (restricted, `system_basic`, `manual_settings`, AGC review, only "remote-login controlled end" scenario, PC/2in1); older `ohos.permission.INJECT_INPUT_EVENT` is system API | **Not usable** for this app. |
| `@ohos.UiTest` (`Driver`, click/key injection) | TestKit: usable **only in UITest/automation-test scripts**, not in a normal HAP (SDK `@file` note); needs test runner/ability delegator | Not a product path. |
| `uitest uiInput ...` / `uinput` via `hdc shell` | Present on device; dev/test tooling; `hdc` requires Developer options/debugging enabled; `uitest` 7.0.0.1; measured **~0.39–0.41 s per click** (host→JS event) in task-4; `uinput` for mouse/keyboard/touch stress injection | Useful only as a test harness/debug fallback; cannot be called by the app; requires dev mode; not for product. |
| Accessibility service injection | Public `AccessibilityExtensionAbility`/`@ohos.accessibility` exposes event observation/window info; no cross-app gesture injection API found in the SDK | Not viable for injecting into another app / own page (own page use DOM instead). |
| Own page native touch/key dispatch | ArkUI `Web` consumes user input; there is no public API to inject trusted DOM input into ArkWeb from ArkTS | Use synthetic DOM events. |

**Own app vs other apps:** a third-party app can inject into **its own ArkWeb page** via JS (DOM events; untrusted) and receive user input. Injecting **into other apps** (Huawei Browser, another game) is not available to normal apps; it needs system/ACL-granted input simulation (devices/services) or the hdc test tools in developer mode.

**Background:** no injection path works from a suspended app. With the HAP backgrounded the page's JS/rAF stops; see §6.

**Keyboard limitation (answer to the specific ask):**
- ArkWeb delivers physical keyboard events to the **focused Web component**; a focused Web **consumes and does not bubble** them to ArkUI parents, and when a web input + IME are active most keys are consumed by the IME. If the Web isn't focused, keys go to another ArkUI component/system.
- Therefore, **do not rely on hardware/OS keyboard for automation**; dispatch synthetic `KeyboardEvent`s via JS (this bypasses focus/IME and works without user activation). If a real keyboard is needed for login, ensure focus and avoid `onInterceptKeyboardAttach` blocking; the page's login iframe/IME must be allowed to type.
- Full-screen pointer lock from API 22 requires `LOCK_WINDOW_CURSOR`; keyboard lock/pointer lock need trusted activation/fullscreen; these might be triggered by the real page when the user first clicks "start". `[UNTESTED]` whether their absence breaks synthetic input (Android bridge never used them).

---

## 5. Frame capture and OCR

### 5.1 Frame capture options

| Method | Latency / limits | Verdict |
|---|---|---|
| **In-page JS** (`<video>`/`<canvas>` → `drawImage` → `getImageData`/`toBlob`/`toDataURL` → WebMessagePort) | `[DEVICE-PROVEN]` drawImage + ArrayBuffer transport; synthetic 1080p JPEG encode 72–97 ms, RGBA 8.29 MB 1920×1080 in ~100 ms; real WebRTC stream `[UNTESTED]`; `requestVideoFrameCallback` exists in browser | **Primary** — works without screen-capture permissions, captures exactly the game surface, can crop (OCR regions), avoids Chrome/browser chrome. |
| `componentSnapshot.get(webId)` → `PixelMap` | API 12+; official Web long-screenshot guide uses it on a Web component. Caveat: Web ASYNC_RENDER is a surface node; whether the hardware video layer appears in the component snapshot is `[UNTESTED]`. | **Best alternative to JS capture** if it captures video: avoids JS/port overhead; test on real stream. Can be fed directly to Core Vision Kit OCR. |
| `window.snapshot()` / `window.getLastWindow().snapshot()` | API 9+; captures window; surface/video inclusion `[UNTESTED]`; whole window only | Test fallback. |
| `webPageSnapshot()` | API 12; needs `enableWholeWebPageDrawing()` / `prepareForPageLoad()`; intended for **static/long** pages, not dynamic video | Not for frames. |
| `screenshot.capture()` (ArkTS) | Requires **`ohos.permission.CUSTOM_SCREEN_CAPTURE`** (`normal`, **user_grant**, tablet/PC/phone, API 14; user must authorize; whole display) | Possible fallback with user consent; adds a permission prompt and capture of system UI; rate/permission behavior `[UNTESTED]`. |
| `AVScreenCapture` (C API) | Screen *recording* with per-session privacy dialog unless `CUSTOM_SCREEN_RECORDING` (restricted, API 22); designed for recording streams, not per-frame OCR | Not recommended for frames. |
| `hdc snapshot_display` (dev tool) | 3120×2080 JPEG ~543 ms (1.8 fps); `uitest screenCap` ~857 ms; includes browser chrome | Debug only; not an app API; too slow for 5 fps. |

**Recommendation:** implement JS canvas capture + WebMessagePort, at **1–5 fps** for the vision loop (1–2 fps is comfortable, 5 fps marginal with JPEG encode). Use crop rectangles to reduce bytes and OCR time. Test `componentSnapshot` of the Web (with real video) as a lower-complexity alternative; if it works, the OCR loop can stay entirely in ArkTS and skip the bridge for frames.

### 5.2 Core Vision Kit OCR (official system OCR)

- Import: `import { textRecognition } from '@kit.CoreVisionKit'` (HMS kit; present in the HarmonyOS SDK, **not** in the OpenHarmony SDK).
- API: `textRecognition.init(): Promise<boolean>` (API 12+; “加载模型”), `recognizeText(visionInfo, config?): Promise<TextRecognitionResult>` (API 10+; callback and Promise overloads), `release()`; config `{ isDirectionDetectionSupported?: boolean }` default true (set false for known-upright game frames for speed). Device support: phone 12+, tablet 12+, 2in1 13+; only Stage model. `[DOCUMENTED]`
- Input: `VisionInfo.pixelMap` — **only RGBA_8888 `PixelMap`**; text result includes `value`, `blocks/lines/words` with corner points/boxes. Image limits: JPEG/JPG/PNG sources; 100 px < height < 15210 px, 100 px < width < 10000 px (for OCR), aspect ≤ 10:1, 720p+ recommended, tilt < 30°; languages **zh-Hans, en, ja, ko, zh-Hant**; max 10,000 chars. `[DOCUMENTED]`
- Region: **China mainland only** (excl. HK/Macau/Taiwan); availability on this CN device expected. `[DOCUMENTED]`
- Offline/network: docs say “初始化文字识别服务（加载模型）” and the personal-data statement says images are used for recognition and **not retained / no cloud storage**, but there is **no explicit “offline” statement** and no network permission is required. Manufacturer behavior is consistent with an on-device model. **`[UNTESTED]` — verify offline with airplane mode, and measure latency/accuracy on real game frames.**
- Error codes: 200 timeout, 401 bad parameter, 1001400001 run failed, 1001400002 service abnormal; same feature cannot be called concurrently by the same process (queue/“system busy”). `[DOCUMENTED]`
- No OCR-specific permission in the docs (no `INTERNET` or media permission needed once you have a PixelMap).
- **Latency** is not documented and not measured here; `init` loads the model (keep the service initialized, avoid re-init per frame).

### 5.3 Template matching / CV building blocks

- HarmonyOS system SDK has no template-matching API. The mandatory ArkTS image APIs (`@ohos.multimedia.image`: PixelMap, crop/scale/encode) are enough to prepare crops but not to match. Core Vision Kit’s object detection is generic, not template matching.
- Native C++ via OHOS NDK: toolchain **cmake + ninja + clang 15 + `aarch64-unknown-linux-ohos` sysroot** is present in the SDK; third-party libs must be compiled for `arm64-v8a` OHOS and bundled in the HAP (`libs/arm64-v8a`). `[DOCUMENTED]` toolchain files. OpenCV/ncnn/ONNX runtime are source builds (community evidence: OpenCV+ncnn used in HarmonyOS apps; ONNX Runtime has no official HarmonyOS target but community minimal builds exist; MindSpore Lite is the official on-device inference kit). `[DOCUMENTED + community]` The detailed tests are task-3 (`analysis/python-runtime.md`).
- **Pragmatic split:** use Core Vision Kit for text; implement template matching either (a) in native C++ with a small OpenCV core/imgproc build, (b) with a tiny custom normalized-cross-correlation over `PixelMap`/ArrayBuffer (cheap for small UI templates, but slower in JS), or (c) with MindSpore Lite if the existing matching can be expressed as a model. Reusing the project's OpenCV templates directly needs an OpenCV OHOS build, not a Python wheel.

---

## 6. Packaging, signing, foreground/background rules

### 6.1 Build, signing, run

- **SDK/toolchain:** full HarmonyOS SDK 26.0.1.130 (OpenHarmony + HMS) at `/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default`; existing HAPs target `compileSdkVersion`/`targetSdkVersion` 26.0.x, `runtimeOS: HarmonyOS`. `devecocli build` / `devecocli run --device 127.0.0.1:45037` is the path; it uses that SDK.
- **Signing:** `devecocli auth status` is **Not logged in**, so `devecocli signature generate` cannot run now (it needs a Huawei developer account). Existing debug signing materials in `~/.ohos/config/` include profiles (e.g., `default_agy-remote_…p7b` for bundle `com.littlezhu.hmagyremote`) whose `debug-info.device-ids` **include this device's UDID**. Options: (1) reuse an existing project's bundle name + signing config for the PoC (e.g., clone `com.littlezhu.hmagyremote`/`hmhsrguide` style); (2) ask the user to `devecocli auth login` and generate a fresh debug profile for the target bundle name. New bundle names require a new provision. Release distribution requires AGC/app gallery signing and review. `[DOCUMENTED]` + config inspection.
- **Device mode:** developer mode/wireless debugging is currently enabled (hdc works). That is required for `hdc`/`devecocli run`/`uitest`, not for an installed production app.

### 6.2 Keep screen on & background (critical for a cloud-game automation HAP)

- **Keep screen on:** `window.getLastWindow(context)` → `setWindowKeepScreenOn(true)` (API 9+). `[DOCUMENTED]` The lock applies **only while the window is foreground**; it is **automatically released when the window goes to background** (and the system may release it when video/audio stops). There is no app API to keep the screen on while hidden. Use this in `onForeground`; release in `onBackground`.
- **Background suspension:** an app with no background task is **suspended a few seconds after going to background** (`[DOCUMENTED]` Background Tasks best practice: “几秒后应用挂起”). Screen-off is treated as background. `Web` JS/rAF/network will stop; cloud-game streaming will likely stall/disconnect. `task-4` showed a *covered but foreground* browser page kept rendering, and an inactive tab stopped rAF and hung screenshot capture; a HAP that loses foreground follows the app-background rules, not the browser-tab rules. **`[UNTESTED]` for the HAP specifically.**
- **Foreground service equivalent = continuous task:** `backgroundTaskManager.startBackgroundRunning(context, mode, wantAgent)` + `ohos.permission.KEEP_BACKGROUND_RUNNING` + `backgroundModes` in `module.json5`; a notification is shown. Supported modes include DATA_TRANSFER, AUDIO_PLAYBACK, AUDIO_RECORDING, LOCATION, BLUETOOTH_INTERACTION, MULTI_DEVICE_CONNECTION, VOIP, TASK_KEEPING, MODE_AV_PLAYBACK_AND_RECORD, MODE_SPECIAL_SCENARIO_PROCESSING, MODE_NEARLINK. `[DOCUMENTED]`
  - **AUDIO_PLAYBACK** requires actual audio/video playback and (for media/game stream types) AVSession; if no valid playback/AVSession the app is muted/frozen; not a generic keep-alive.
  - **TASK_KEEPING** (计算任务) on **PC/2in1** needs no extra ACL, but **on non-PC devices (this device is `tablet`) it requires `ohos.permission.KEEP_BACKGROUND_RUNNING_SYSTEM`**, a restricted ACL permission — not available to an ordinary app. So no generic “keep computing in background” for this tablet HAP.
  - **MODE_SPECIAL_SCENARIO_PROCESSING** is restricted to specific scenarios (export media, cast, indoor exercise) and needs `KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO`/review.
  - Short task (`requestSuspendDelay`) buys only **3 minutes** after screen-off/background; not a solution.
- **Conclusion:** design the product around **foreground + keep-screen-on + user-visible app window**. It cannot run unattended with screen off, after locking, or while another full-screen app covers it. For “background” behavior, schedule tasks while the HAP is in foreground; if the OS locks/suspends it, pause and resume on `onForeground`. Consider preventing auto-sleep only via keep-screen-on while foreground (there is no supported lock-screen/always-on mode). This mirrors the Android app's “must stay foreground” note.

---

## 7. Python / native runtime embedding

- **No official Python for apps.** HarmonyOS app development is ArkTS; no Chaquopy/PySide/Qt-for-Python equivalent exists. `[DOCUMENTED/community]`
- **CPython embedding is community-proven in principle, not supported by Huawei:** cross-compile CPython with the OpenHarmony NDK (`aarch64-linux-ohos`), ship `libpython3.x.so` + stdlib (zip or files) + C extensions in the HAP, initialize it from a native worker thread and expose commands via N-API; the standard library/scripts are usually unpacked from rawfile into `context.filesDir`. Runtime must not download `.so` files (system verifies library signatures/namespace); C extensions must link explicitly to `libpython` and be built with the target Python ABI. `[community: Huawei forum answers; tpc_c_cplusplus/lycium has CPython adapters]`
- **Host Python 3.14 musl is not an app runtime.** `~/.venv/bin/python3` (CPython 3.14.10 built with clang 15; `platform.libc_ver()` reports `musl`) is a HarmonyOS-PC userland tool used by DSH; it is not bundled in the app sandbox and a tablet app cannot `exec` ELFs. Huawei forum: mobile apps cannot execute bundled binaries via `exec`; PC apps in **test** scenarios can via HNP. `[community/DOCUMENTED]`
- **Native libraries:** no official OHOS artifacts for ONNX Runtime/ncnn/OpenCV via ohpm/wheels; build from source with the OHOS NDK (CMake) — ncnn + OpenCV are used in community HarmonyOS apps; ONNX Runtime has community minimal builds for `aarch64-unknown-linux-ohos`; MindSpore Lite is the official first-party inference framework (MindIR, conversion needed). NumPy and other C-extension Python packages need an OHOS cross-build. `[community + task-3 tests]`
- **Thin bridge + external Python:** a HAP could talk (HTTP/WebSocket) to an external Python process running on a PC/server (or on this HarmonyOS PC via HNP). This is the fastest way to reuse March7thAssistant's Python core and OCR/CV stack, and it can be validated locally today. It is **not self-contained**, depends on a companion process and network, and HNP/Python is a PC/test capability, not an app-sandbox capability. The app cannot directly spawn a host Python process. If a companion host is acceptable, this is a low-risk product variant; otherwise not.
- **Verdict:** for a tablet HAP, prefer **ArkTS + Core Vision Kit + (if needed) a small native C++ OpenCV/ncnn module**. Embedding CPython + NumPy + OpenCV + OCR models is possible but high effort/size and remains unsupported; do not make it the v1 plan.

---

## 8. Overall recommendation & unknowns

### 8.1 Recommended architecture (v1)

**Native ArkWeb HAP** (Stage model, API 26, signed debug build initially):

1. `EntryAbility` + ArkUI page hosting `Web` (`renderMode` default or SYNC during tests) with:
   - `.javaScriptAccess(true)`, `.domStorageAccess(true)`, `.mediaPlayGestureAccess(false)`, `.metaViewport(...)`, `.focusable(true)`, `.onControllerAttached` → set desktop UA + inject bridge.
   - `runJavaScriptOnDocumentStart` with the ported `bridge.js` (keep the Android bridge; it already ran unmodified; add an ArkWeb transport shim for the missing Android `m7frameChannel`/JS interface — the bridge uses a channel abstraction; the lead's probe used a shim).
   - `WebMessagePort` initialized on page load; frame data as `ArrayBuffer`; commands as JSON strings.
2. Host-side controller in **ArkTS** re-implementing the bridge command protocol (probe/state, captureFrame, input, task steps). Reuse the existing task logic only where it maps to JS/controlled state; long-term task logic can be ported in ArkTS or moved to an external Python service (see 8.2).
3. Vision loop at 1–5 fps: JS capture (crop) → `WebMessagePort` → `PixelMap` → **Core Vision Kit `textRecognition`** for text; template matching via native C++ OpenCV/ncnn if needed.
4. Input: bridge's DOM synthetic mouse/keyboard (no permissions). Confirm post-login game acceptance; if the game demands pointer/keyboard lock, request `ohos.permission.LOCK_WINDOW_CURSOR` in `module.json5` and guide a one-time user gesture/fullscreen.
5. Keep the window foreground + `setWindowKeepScreenOn(true)`; handle `onForeground`/`onBackground` pause/resume; do not promise background operation.
6. Packaging: use the full HarmonyOS SDK 26.0.1.130; sign with an existing debug profile (reuse an existing bundle name for the POC) or `devecocli auth login` + `signature generate` for a new bundle.

### 8.2 Alternatives

- **Thin bridge + external Python core (HAP as controller/UI, Python on PC/server):** fastest to reuse the project's Python tasks and CV/OCR stack; suitable for a proof-of-concept or a desktop-companion product. Not standalone on the tablet; requires a companion process, and cross-process transport/security design. If the requirement is "works on this tablet alone", reject.
- **Fully embedded CPython + NumPy/OpenCV/ONNX:** maximum code reuse but no official support, heavy cross-build, large HAP, performance/GC and threading risks, and OCR model duplication; only if the task logic cannot be ported and no companion is allowed. Defer until v1 proves the page and game-stage viability.
- **No native HAP (system browser + hdc/uitest):** not viable as a product; the browser-relay extension is not installed and `uitest` is a dev tool; keep only as an emergency test harness.

### 8.3 Build-vs-buy calls

| Component | Build or buy/use | Reason |
|---|---|---|
| Cloud page host / bridge | **Build in ArkWeb** | Proven by lead's probe; keep `bridge.js`. |
| Frame transport | **Use WebMessagePort + ArrayBuffer** | 8.29 MB proven at ~100 ms; no permissions. Avoid screen capture. |
| OCR | **Use Core Vision Kit** (system) | First-party, on-device, 5 languages, boxes; avoids porting PaddleOCR/ONNX. Verify accuracy/latency/offline. |
| Template matching | **Build small native C++ (OpenCV/ncnn)** or custom | No system API; only if OCR alone is insufficient. |
| Python task core | **Port to ArkTS v1; optionally external Python** | Embedded CPython is unsupported/high-risk. |
| Input | **Use synthetic DOM events** | No permissions; mirrors Android bridge; system injection is blocked. |
| App shell/signing | **Build native HAP; reuse existing debug signing for PoC** | Real device; no official app-runtime workaround. |

### 8.4 Priority unknowns / prototypes

1. **Post-login game stage (blocker):** selectors `.game-player*`, Pinia stores, `webpackChunkcloudgame_web_app`; whether `probe()`/`captureFrame` work with the real game; synthetic input to `.game-player__event-layer`; real WebRTC video → `drawImage(video)` (non-black/DRM); 1920×1080 frame rate 1–5 fps and CPU cost; whether pointer/keyboard lock is required and works with `LOCK_WINDOW_CURSOR`.
2. **Page gate in ArkWeb:** `RTCPeerConnection` offer contains `H264/90000`; `hasMediaStreamTrack`; `web_check_lock_permission` UA match. (Can be tested now with a small JS probe without logging in.)
3. **OCR:** Core Vision Kit offline confirmation (airplane mode), latency/accuracy on 1080p game frames, whether result boxes are enough for the project's steps; memory/initialization cost.
4. **Capture alternative:** componentSnapshot of Web with video; `screenshot.capture` permission flow; decide JS vs snapshot.
5. **Lifecycle:** HAP minimized/background and screen-off/lock behavior; long-run stability and memory; cookie/session persistence across app restart on tablet (session cookies are documented not persisted).
6. **Browser-relay / 海泰浏览器:** not needed for the native plan; only relevant if the team wants a non-HAP harness.
7. **Anti-bot/ToS and account safety:** page records actions; user consent for login/session; not a technical gate but a product risk.

---

## 9. Sources (primary docs, local IDs, and tests)

Local `devecocli docs read` IDs (HarmonyOS docs snapshot on this host):
- ArkWeb overview/kernel table: `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/ArkWeb简介/web-component-overview`
- JS bridge: `…/在应用中使用前端页面JavaScript/前端页面调用应用侧函数/web-in-page-app-function-invoking`; `…/应用侧调用前端页面函数/web-in-app-frontend-page-function-invoking`; `…/建立应用侧与前端页面数据通道/web-app-page-data-channel`
- JS proxy API: `API参考/harmonyos-references/…/Class_WebviewController/arkts-apis-webview-webviewcontroller`; `…/Class_JsMessageExt/arkts-apis-webview-jsmessageext`; `…/Class_WebMessageExt/arkts-apis-webview-webmessageext`; `…/Interface_WebMessagePort/arkts-apis-webview-webmessageport`
- UA: `…/User/Agent开发指导/web-default-useragent`; Cookies: `…/管理Cookie及数据存储/web-cookie-and-data-storage-mgmt`
- Web long screenshot / snapshots: `…/处理网页内容/Web组件长截图/web-component-long-screenshot`; componentSnapshot (`@ohos.arkui.componentSnapshot`), window snapshot (`@ohos.window`)
- Focus/keyboard: `…/管理网页交互/Web组件焦点管理` (search “Web组件焦点管理”); `…/管理网页交互/Web组件对接软键盘`
- OCR: `开发指南/harmonyos-guides/指南/AI/Core_Vision_Kit_基础视觉服务/通用文字识别/core-vision-text-recognition`; `…/Core_Vision_Kit简介/core-vision-introduction`; API `API参考/…/textRecognition_文字识别/core-vision-text-recognition-api`; privacy `…/个人数据处理说明/corevisionkit-personal-data`
- Keep screen on: `…/窗口管理/其他开发场景/控制亮度与常亮_ArkTS/brightness-control`
- Background: `…/Background_Tasks_Kit_后台任务开发服务/长时任务_ArkTS/continuous-task`; `最佳实践/…/应用后台运行/bpta-back-task-implement`
- Permissions: `…/应用权限列表/受限开放权限/restricted-permissions` (CONTROL_DEVICE; KEEP_BACKGROUND_RUNNING_SPECIAL_SCENARIO); `…/开放权限_用户授权/permissions-for-all-user` (CUSTOM_SCREEN_CAPTURE); `…/开放权限_系统授权/permissions-for-all` (LOCK_WINDOW_CURSOR)
- Input injection: `API参考/…/ohos_multimodalInput_inputEventClient_输入事件注入/js-apis-inputeventclient`; `开发指南/…/调试命令/uinput/uinput`; `…/调试命令/hdc/hdc`; `@ohos.UiTest`
- Screenshot: `API参考/…/ohos_screenshot_屏幕截图/js-apis-screenshot`; AVScreenCapture: `…/AVScreenCapture录屏基础流程/avscreencapture-c-basic-process`

Web/Huawei primary URLs:
- ArkWeb kernel table: <https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-component-overview>
- WebRTC FAQ (WebView supports P2P + audio/video streams): <https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-arkweb-64>
- JSBridge vs port: <https://developer.huawei.com/consumer/cn/doc/harmonyos-faqs/faqs-arkweb-11>
- Web focus: <https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/web-focus>; physical keyboard FAQ: <https://developer.huawei.com/consumer/cn/doc/doccenter-dev-faq/faqs-input-2>
- Pointer-lock FAQ (API 22, LOCK_WINDOW_CURSOR): OpenHarmony FAQ `faqs-arkui-web.md` “无法使用requestPointerLock鼠标锁定功能” (<https://github.com/openharmony/docs/blob/master/zh-cn/application-dev/faqs/faqs-arkui-web.md>)
- WebGPU not supported / WebGL only (Huawei forum, 2026-05): <https://developer.huawei.com/consumer/cn/forum/topic/0208215361061922306>
- 2MB postMessage guidance (Huawei forum, API 26): <https://developer.huawei.com/consumer/cn/forum/topic/0201229340991579030> and <https://developer.huawei.com/consumer/cn/forum/topic/0207230832363104414>
- Python-in-app community practice: <https://developer.huawei.com/consumer/cn/forum/topic/0203226853225778850>; “mobile apps cannot exec ELF, PC test via HNP”: <https://developer.huawei.com/consumer/cn/forum/topic/0209198155794089161>
- OpenCV+ncnn on HarmonyOS: <https://developer.huawei.com/consumer/cn/forum/topic/0201192388807154335>; ONNX Runtime community OHOS build: <https://github.com/metasequoiaime/msime/commit/d0834ffc8b5949eaac1cc315bc33a05e4ae68dea>
- Page bundles analyzed: `https://webstatic.mihoyo.com/common/clgm-web-app/sr/js/{cg-sdk.69e7b43b,web.59822cd2}.js` (static scan; `CompatibilityChecker`, `web_check_lock_permission`, `H264/90000`, `VideoDecoder`, WebRTC counts). Local copies under `/tmp/clgm` (temporary).

Device evidence: `analysis/device-poc.md` (task-4) and lead's ArkWeb probe; `analysis/android-webcloud-architecture.md` for the bridge/port surface.

---

## Appendix A — practical ArkWeb bridge sketch (for the prototype)

```ts
// EntryAbility / page (sketch — see SDK docs for full boilerplate)
import { webview } from '@kit.ArkWeb';

controller: webview.WebviewController = new webview.WebviewController();
private ports: webview.WebMessagePort[] = [];

aboutToAppear() {
  webview.WebviewController.initializeWebEngine(); // optional; set UA before load
}

// Web attribute
Web({ src: 'https://sr.mihoyo.com/cloud/', controller: this.controller })
  .javaScriptAccess(true)
  .domStorageAccess(true)
  .databaseAccess(true)
  .metaViewport(true)
  .focusable(true)
  .mediaPlayGestureAccess(false)
  .onControllerAttached(() => {
    this.controller.setCustomUserAgent(
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/144.0.0.0 Safari/537.36');
  })
  .runJavaScriptOnDocumentStart([{
    script: bridgeScriptSource,            // ported bridge.js with ArkWeb channel shim
    scriptRules: ['https://sr.mihoyo.com/*'] // exact RuleItem format per API docs
  }])
  .onPageEnd(() => {
    // Only once per document: set up port
    this.ports = this.controller.createWebMessagePorts();
    this.ports[1].onMessageEvent((msg: string | ArrayBuffer) => {
      if (typeof msg === 'string') { /* JSON header / command reply */ }
      else if (msg instanceof ArrayBuffer) { /* frame bytes */ }
    });
    // Register listener BEFORE posting so the port is usable.
    this.controller.postMessage('__init_port__', [this.ports[0]], '*');
  });
```

```js
// Page side (bridge.js shim)
window.addEventListener('message', (event) => {
  if (event.data === '__init_port__' && event.ports && event.ports[0]) {
    window.__m7frameChannel = event.ports[0];
  }
});
// header then binary
window.__m7frameChannel.postMessage(JSON.stringify({reqId, ok:true, width, height, format:'jpeg'}));
window.__m7frameChannel.postMessage(jpegArrayBuffer);
```

Notes:
- `ScriptItem`/`scriptRules` exact object fields and behavior are in the local API doc; injected scripts run in lexicographic order for the old API and array order for `runJavaScriptOnDocumentStart`.
- If JS needs a native sync call (e.g., `window.m7cloudHost`), add a `javaScriptProxy` object with `methodList`; prefer the port for frames.
- Chrome UA must be > 131; using the system default UA with M144 would also pass the browser-version part, but the site's UAParser must report `browserName=Chrome` and `client=desktop`; verify with a `UAParser` probe.
- For 1920×1080 layout, rewrite the viewport meta in a document-start script (or set `.metaViewport(true)` and let the page size to a 16:9 Web component); the Android reference is `gameViewportContent()` in `WebCloudHost.kt:294`.

## Appendix B — status matrix

| Question | Answer | Status |
|---|---|---|
| ArkWeb/Chromium on device | ArkWeb 7.0.0.117 / Chromium 144.0.0.0 | `[DEVICE-PROVEN]` |
| Page loads with desktop UA | yes (login stage), bridge probe works | `[DEVICE-PROVEN]` |
| Page compatibility gate passes | H264-in-SDP + lock UA gate | `[UNTESTED]` |
| JS bridge: javaScriptProxy / runJavaScript(Ext) | available, documented | `[DOCUMENTED]` |
| Binary frame transport | WebMessagePort ArrayBuffer 8.29 MB, ~100 ms | `[DEVICE-PROVEN]` |
| JS response size limit | no public numeric limit; ~2 MB strings reported problematic; use binary/chunking | `[DOCUMENTED/community]` + test |
| document-start injection | javaScriptOnDocumentStart API 11 / runJavaScriptOnDocumentStart API 15 | `[DOCUMENTED]`; bridge injection proven at login |
| WebRTC/H.264 receive | WebRTC supported per FAQ; real H264 SDP/stream untested | `[DOCUMENTED]` / `[UNTESTED]` |
| canvas drawImage(video) | synthetic + shim proven | `[DEVICE-PROVEN]` / real stream `[UNTESTED]` |
| pointer lock | ArkWeb API 22+, LOCK_WINDOW_CURSOR | `[DOCUMENTED]`; game need `[UNTESTED]` |
| keyboard events | Web must be focused; synthetic KeyboardEvent works without focus/IME | `[DOCUMENTED]` + `[DEVICE-PROVEN]` synthetic |
| Core Vision Kit OCR | @kit.CoreVisionKit; 5 languages; on-device model, offline not explicitly stated; latency untested | `[DOCUMENTED]` + `[UNTESTED]` |
| Screen capture | componentSnapshot/screenshot.capture (user_grant CUSTOM_SCREEN_CAPTURE); AVScreenCapture privacy dialog | `[DOCUMENTED]`; Web-video snapshot `[UNTESTED]` |
| System input injection | inputEventClient needs restricted CONTROL_DEVICE; uitest/uinput dev-only; UiTest test-only | `[DOCUMENTED]` |
| Background | suspended after background unless persistent task; no generic keep-alive on tablet; keep-screen-on only foreground | `[DOCUMENTED]` |
| Python embedding | possible via NDK CPython; unsupported; no exec; C extensions must be OHOS-built; host Python not app-usable | `[DOCUMENTED/community]`; task-3 tests |
| Signing | auth not logged in; existing profiles include device UDID; reuse or login | `[DEVICE-PROVEN]` |
