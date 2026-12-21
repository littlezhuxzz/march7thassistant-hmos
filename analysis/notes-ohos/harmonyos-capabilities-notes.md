# Supporting notes — HarmonyOS capability research (task-2)

Date: 2026-12-20. Main deliverable: `analysis/harmonyos-capabilities.md`. These notes keep raw evidence/commands/code snippets so claims can be re-checked. Sibling deliverables: `analysis/device-poc.md` (task-4), `analysis/android-webcloud-architecture.md` (task-1), `analysis/python-runtime.md` (task-3).

## 1. Device / environment commands (read-only)

```bash
export PATH="$PATH:/storage/Users/currentUser/.harmonybrew/bin"
H="hdc -t 127.0.0.1:45037 shell"
$H "param get const.product.software.version"   # QXS-W10P 7.0.0.130(SP8C00E130R5P5)
$H "param get const.ohos.apiversion"            # 26
$H "param get const.product.devicetype"         # tablet
$H "param get const.product.model"              # QXS-W10
$H "param get const.ohos.fullname"              # OpenHarmony-7.0.0.130
devecocli ui display list --device 127.0.0.1:45037 --format json   # id 0, 3120x2080
$H "which uitest snapshot_display"; $H "uitest --version"          # /bin/uitest, /bin/snapshot_display; 7.0.0.1
$H "which uinput"                               # /bin/uinput
$H "bm get -u"                                  # <redacted>
$H "bm dump -a | grep -i -E 'webview|arkweb|browser'"  # com.huawei.hmos.arkwebcore, com.huawei.hmos.arkwebcorelegacy, browsers
$H "param get | grep -i -E 'webview|chrom|arkweb' | head"   # only const.SystemCapability.Web.Webview.Core = true
```

`devecocli auth status` → `Not logged in`.

### SDKs

- OpenHarmony SDK (local harmonybrew): `~/.harmonybrew/opt/ohos-sdk` → API 26, version 26.0.0.38; **no `@kit.CoreVisionKit`** (only OpenHarmony kits; e.g. `@kit.ArkWeb`, `@kit.AbilityKit`, …). Used for SDK declaration greps in this research.
- Full HarmonyOS SDK (HNP, actually used by hvigor builds): `/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default` with `hms` and `openharmony`; `sdk-pkg.json`: apiVersion 26, displayName “HarmonyOS 26.0.1”, platformVersion 26.0.1, version 26.0.1.130. Contains `hms/ets/kits/@kit.CoreVisionKit.d.ts` and `hms/ets/api/@hms.ai.ocr.textRecognition.d.ts`.
- Existing projects (`~/agy-remote`, `~/hmhsrguide`) use `runtimeOS: "HarmonyOS"`, compileSdk/targetSdk 26.0.1/26.0.0 and signingConfigs with profiles in `~/.ohos/config`. Their `.hvigor` caches reference the HNP SDK path above.
- Signing profile example (`default_agy-remote_*.p7b`): inside is JSON with `bundle-name: com.littlezhu.hmagyremote`, `type: debug`, `debug-info.device-ids` containing the device UDID above. Cert/profile files are keyed per project/bundle. `devecocli signature generate` requires `devecocli auth login` (Huawei account, AGC).

## 2. ArkWeb version / kernel

Local docs (`web-component-overview`):

| HarmonyOS | Chromium |
|---|---|
| 4.0 and earlier | M99 |
| 4.1–5.1 | M114 |
| 6.0 | M132 default, M114 optional |
| 6.1 | M132 |
| 7.0 | **M144 default**, M132 optional |

Lead's probe on QXS-W10: **ArkWeb 7.0.0.117 / Chromium 144.0.0.0**, page loaded, unmodified Android `bridge.js` injected, `probe()` login, WebMessagePort ArrayBuffer 1920×1080 RGBA 8,294,400 B ~100 ms, captureFrame shim 320×180, `canvas.drawImage(video)` works.

Kernel switch API (`@ohos.web.webview.d.ts`): `static setActiveWebEngineVersion(engineVersion: ArkWebEngineVersion): void` (API 20; call before `initializeWebEngine`; must not set after any Web loaded); `getActiveWebEngineVersion()`. Enum: `SYSTEM_DEFAULT=0`, `M114=1`, `M132=2` (legacy in 7.0), `M144=3` (API 26), `ARKWEB_EVERGREEN=99999` (API 23).

## 3. Cloud page gate — extracted from bundles

Bundles fetched 2026-12-20 from `https://webstatic.mihoyo.com/common/clgm-web-app/sr/js/` (public, no login): `cg-sdk.69e7b43b.js` (1.28 MB), `combo-web.7d4a7ffa.js`, `web.59822cd2.js`, plus `-legacy` builds. Temp copies under `/tmp/clgm` (not part of deliverable).

### CompatibilityChecker (cg-sdk)

```js
// class CompatibilityChecker
static check() {  // async
  const e = await E.getCompatibility();
  return e.hasWebRtc && e.hasWebSocket && e.hasMediaStreamTrack && e.hasH264Decoder;
}
// E.getCompatibility():
// hasWebRtc        = window.RTCPeerConnection !== undefined && window.RTCDataChannel !== undefined
// hasWebSocket     = WebSocket constants 0/1/2/3 present
// hasMediaStreamTrack = window.MediaStreamTrack !== undefined
// hasH264Decoder   = create RTCPeerConnection({sdpSemantics:'unified-plan'}),
//                    addTransceiver('video',{direction:'recvonly'}) + ('audio',...),
//                    offer.sdp.includes("H264/90000")
// optional HEVC:
// hasHevcHardwareDecoder = 'VideoDecoder' in window && (await VideoDecoder.isConfigSupported(L.config)).supported
// hasInsertableStreams   = 'TransformStream' in window && 'RTCRtpReceiver' in window &&
//                          'createEncodedStreams' in RTCRtpReceiver.prototype
```

Failure UI (web.59822cd2.js): `comp_check_fail_msg` = “抱歉，当前浏览器无法运行{%1%}，建议您更换其他浏览器或下载{%1%}客户端体验”; `web_taobao_dispatch_alert` for old-UA check (`E="10.28.5"`; only for `(0,_.Ys)()||(0,_.Uv)()`).

### Lock-permission UA gate (web.59822cd2.js)

```js
const h = ["AliApp","aliapp","QQTheme","Qzone","MicroMessenger","QQLiveBrowser","Kwai",
 "ZhihuHybrid","UCBrowser","Quark","COVC","QBWebViewUA","weibo","BytedanceWebview","qqnews",
 "Douyu","HuaweiBrowser","VivoBrowser","MiuiBrowser","HeyTapBrowser","xhsminiapp","MZBrowser",
 "baiduboxapp","Edg","Firefox"];
const n = [{ equal:{browserName:"Chrome", client:"desktop"},
             greaterThan:{browserVer:"131"}, exclude:h }];
// UAParser result -> {browserName, browserVer, client: p.Fr ? "mobile" : "desktop", ua, ...}
// rule eval: equal fields, greaterThan (numeric version compare), lessThan, exclude (ua.includes), include
```

The web build scanned has `Fr = false` (desktop client) and `q0 = false`. The lock gate defaults to `n` when server `boxConfig.web_check_lock_permission` is empty. This is the **pointer/keyboard lock permission** gate, not the game launch gate. UA spoofed to Windows Chrome/144 has `browserName=Chrome`, `browserVer=144.0.0.0`, `client=desktop`, no excluded tokens → passes.

### Other page facts (bundles + task-4)

- RTCPeerConnection 152 refs in cg-sdk, WebSocket, RTCDataChannel, getUserMedia; no MediaSource/SourceBuffer in login-stage bundle; `requestVideoFrameCallback` 3 refs; HEVC paths present; `VideoDecoder` refs.
- Page HTML meta viewport: `width=device-width,initial-scale=1,minimum-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover`.
- Login iframe: `https://user.mihoyo.com/login-platform/index.html?...`; full-screen overlay; login-stage DOM has no `.game-player*`, `video`, `canvas` (task-4).

## 4. ArkWeb bridge API notes (from local SDK/docs)

- `Web` attribute `.javaScriptProxy({object, name, methodList, controller, asyncMethodList?, permission?})`; or `controller.registerJavaScriptProxy(obj, name, methodList, asyncMethodList?, permission?)` (takes effect next load); `deleteJavaScriptRegister`. Objects injected into all frames.
- Return types per low-level API doc (`registerJavaScriptProxy`): method args/return can be string/number/boolean; Dictionary/Array up to 10 levels and 1e4 items per level; Object requires `methodNameListForJsProxy`; args can be Function/Promise (callback no return); return can be Promise (callback no return). Async methods cannot return values; sync and async list cannot both be empty; same method in both lists → async.
- `runJavaScript(script: string): Promise<string>` (API 9), callback variant; called after load (`onPageEnd`); error 17100003 if JS returns empty ArrayBuffer; non-persistent across navigations.
- `runJavaScriptExt(script: string | ArrayBuffer): Promise<JsMessageExt>` (API 10; ArrayBuffer input API 12); `JsMessageType`: STRING, NUMBER, BOOLEAN, ARRAY_BUFFER, ARRAY, …; `getArrayBuffer()`; `getErrorDescription()` (API 22) truncates >2048 chars. Multiple calls execute in order, callbacks not guaranteed in order.
- `createWebMessagePorts(isExtentionType?)`; `postMessage(name, ports, uri)`; port `.onMessageEvent(cb)`, `.postMessageEvent(msg)`, `.postMessageEventExt`, `.onMessageEventExt`, `.close()`; message base types `string | ArrayBuffer`; docs warn “必须在发送前调用 onMessageEvent” (and register callback before posting). JS: `window.addEventListener('message', e => { if (e.data === '__init_port__') h5Port = e.ports[0]; ... })`; `h5Port.postMessage(data)`.
- Injection at document start: `Web.javaScriptOnDocumentStart(scripts: ScriptItem[])` (API 11; lexicographic order; runs before any page JS); `runJavaScriptOnDocumentStart(scripts)` (API 15; array order; just after document object created; if same script multiple times dedup; don't mix with older API); document-end equivalents. `onPageBegin` is not a reliable injection point for the earliest JS.
- Web component attributes: `domStorageAccess` default false if omitted (`undefined`→false); `databaseAccess`; `javaScriptAccess`; `mediaPlayGestureAccess`: “when not explicitly set, users need to click the video to play by default”; explicit `false` allows autoplay. `metaViewport`; `initialScale`; `zoomAccess`.
- UA default format + `getUserAgent()` / `setCustomUserAgent()` (API 10; set in `onControllerAttached`, before load); `setAppCustomUserAgent()`/`setUserAgentForHosts()` (API 20, before constructing Web). With no `Mobile` in UA, meta viewport is off by default. `setAppCustomUserAgent` needs `getDefaultUserAgent()` (API 14).
- Cookies: `webview.WebCookieManager`; flush every 30 s; `saveCookieAsync`; **“PC/2in1 and Tablet devices do not persist session cookies even if saveCookieAsync is called”** (docs note).
- `webview.WebviewController.setWebDebuggingAccess(true)` (API 9) for DevTools.
- `webPageSnapshot(info, callback)` API 12; long-page guide uses `initializeWebEngine()`, `enableWholeWebPageDrawing()`, `prepareForPageLoad()`, `getComponentSnapshot().get(webId)`.

### Frame/size guidance

- No numeric limit found in docs for `runJavaScript`/`runJavaScriptExt`/WebMessage. `getErrorDescription` 2048-char truncation is the only documented cap.
- Huawei FAQ “JSBridge vs port” recommends WebMessagePort for bidirectional, real-time, large files/images. Local doc id: `开发指南/.../建立应用侧与前端页面数据通道/web-app-page-data-channel`.
- Huawei forum (API 26, Nov 2026): ~2 MB JSON via `postMessage` “明显卡顿，偶现消息丢失”; suggested binary via WebMessagePort, or chunking 32–64 KB with ACK/checksum; another answer suggests registerJavaScriptProxy+callback for large JSON. Treat as guidance, not spec.
- Device test (lead): 8,294,400 B ArrayBuffer through port ~100 ms. So large binary works; still add flow control for sustained frame streams.

## 5. Input permission snippets

- `@ohos.multimodalInput.inputEventClient` (API 26): `createKeyboardController/createMouseController/createTouchController` etc.; required permission **`ohos.permission.CONTROL_DEVICE`**; device difference: only works on PC/2in1 (returns 801 elsewhere); Stage model.
- Restricted permission doc: `ohos.permission.CONTROL_DEVICE` “允许应用注入输入事件以控制本设备”; special scenario: “面向远程登录器的被控端开放…”; AGC review ~3 working days; level `system_basic`; grant `manual_settings`; devices PC/2in1; since 26.0.0.
- `ohos.permission.INJECT_INPUT_EVENT` exists since API 12 in permissions.d.ts (not found in public user-grant list; older inputEventClient used it).
- `ohos.permission.CUSTOM_SCREEN_CAPTURE`: normal, user_grant, tablet/PC/phone, API 14 (phone only from API 21); doc “允许应用获取屏幕图像…可进行截屏等操作”.
- `ohos.permission.LOCK_WINDOW_CURSOR`: normal, system_grant, General, API 22; “允许应用在窗口获焦时锁定鼠标光标”.
- `@ohos.UiTest` header: “The APIs of this module can be used only in UITest”; module has Driver click/swipe/key injection/screenshot; used in automated test scripts (TestKit).
- hdc guide: hdc requires Developer options/debugging enabled in Settings → System → Developer options.
- `uitest` help on device: screenCap, dumpLayout, start-daemon, uiRecord, uiInput (click/doubleClick/longClick/swipe/drag/fling/dircFling/keyEvent/inputText/text), `--version`. `uinput` supports mouse/keyboard/stylus/touch/touchpad (dev stress tool).
- task-4 measured `uitest uiInput click`: host command 385–403 ms, event ~387–406 ms, `isTrusted=true`; CDP trusted input 12–28 ms; synthetic DOM dispatch 0.05–0.12 ms.
- OpenHarmony FAQ for pointer lock: “从 API version 22 开始，ArkWeb 支持完整的鼠标锁定功能，该功能需要应用权限 ohos.permission.LOCK_WINDOW_CURSOR.”
- Web focus guide: focused Web consumes keyboard events and does not bubble to ArkUI parents; Tab/Shift+Tab traverse between and inside Web; `requestFocus()`; clicking Web gives it focus. Physical keyboard FAQ: when a text input is focused and IME is open, most keys are consumed by IME.
- `onInterceptKeyboardAttach` (API 13+, HarmonyOS 6.0+) with `WebKeyboardController` lets app intercept soft keyboard and use `insertText()`; community answer.

## 6. Frame capture notes

- componentSnapshot API header: snapshots only visible area, excludes sibling overlays; Web loading may be incomplete. Official long-screenshot guide calls `this.getUIContext().getComponentSnapshot().get(WEB_ID)` on a Web component (no renderMode change shown) → suggests it works for Web; video-surface inclusion still needs a test.
- `window.snapshot()` Promise<PixelMap> (API 9+), `@ohos.window`.
- `screenshot.capture(options?)` API 14: whole display or `pick()` region; permission `CUSTOM_SCREEN_CAPTURE` (or CUSTOM_SCREEN_RECORDING from 22); user_grant.
- AVScreenCapture: C API; capture code stream; privacy dialog on start; optional no-dialog via restricted `CUSTOM_SCREEN_RECORDING` (API 22) or on PC/2in1 API 22 (`TIMEOUT_SCREENOFF_DISABLE_LOCK`); microphone needs MICROPHONE + continuous task.
- `webPageSnapshot`: for static/long pages, requires `enableWholeWebPageDrawing()`, and `prepareForPageLoad(url, true, 2)` in the guide.
- Device POC numbers (task-4): hdc snapshot_display 3120×2080 JPEG median 542.8 ms (capture 417 + recv 135); uitest screenCap 857 ms; CDP screenshot 1920×1080 JPEG ~172 ms; JS synthetic 1080p `toDataURL` JPEG 72–97 ms; PNG 177–207 ms; OffscreenCanvas.convertToBlob ~111 ms; drawImage(video) 13 ms. `requestVideoFrameCallback` exists.
- `[DEVICE-PROVEN]` from lead: WebMessagePort RGBA 1920×1080 8,294,400 B ~100 ms; `drawImage(video)` works.

## 7. Core Vision Kit declarations / docs

- `@kit.CoreVisionKit` imports `textRecognition from '@hms.ai.ocr.textRecognition'`; `textRecognition` runs Stage model only.
- Docs: supports phone 5.0.0(12)+, 2in1 5.0.1(13)+, tablet 5.0.0(12)+; start version 4.0.0(10); languages zh-Hans/en/ja/ko/zh-Hant; input PixelMap RGBA_8888; image limits 100 px < height < 15210, 100 px < width < 10000 (OCR), aspect ≤10:1, 720p recommended, tilt <30°; ≤10,000 chars; only printed/handwriting weak; only China mainland; feature not supported on simulator.
- `init()`/`release()` since 5.0.0(12); guide says `init` “初始化文字识别服务（加载模型）”; `recognizeText` errors 200/401/1001400001/1001400002; no concurrent same feature per process (system busy / queue).
- Personal data note: images used for recognition; “不留存”; “云端不存储用户数据” — but no explicit offline/network statement.
- SDK file: `/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0/sdk/default/hms/ets/api/@hms.ai.ocr.textRecognition.d.ts` (314 lines); system capability `SystemCapability.AI.OCR.TextRecognition`.
- HAP expected to need `ohos.permission.INTERNET` only for page, not for OCR.

## 8. Background / keep-screen-on notes

- `brightness-control` guide: `setWindowKeepScreenOn()` controls “当前窗口位于前台时” screen-on; when window goes background, system automatically releases keep-screen-on; for video apps, also released when audio/video stops.
- `continuous-task` table: DATA_TRANSFER, AUDIO_PLAYBACK, AUDIO_RECORDING, LOCATION, BLUETOOTH_INTERACTION, MULTI_DEVICE_CONNECTION, VOIP, TASK_KEEPING, MODE_AV_PLAYBACK_AND_RECORD, MODE_SPECIAL_SCENARIO_PROCESSING, MODE_NEARLINK. TASK_KEEPING: API 21+ for non-PC/2in1 requires ACL `ohos.permission.KEEP_BACKGROUND_RUNNING_SYSTEM`; for PC/2in1 no ACL. Requires `ohos.permission.KEEP_BACKGROUND_RUNNING` + `backgroundModes`. AUDIO_PLAYBACK: must integrate AVSession for STREAM_USAGE_MUSIC/MOVIE/AUDIOBOOK/GAME; if not, muted/frozen; if no valid audio playback app may be frozen. `startBackgroundRunning` only from UIAbility; notification shown.
- Background best practice table: “不执行任何任务的后台场景… 几秒后应用挂起”; short task after screen-off/background: remaining max 3 minutes.
- `task-4` browser observations: covered-but-foreground page kept rAF ~116 fps; inactive tab rAF stopped, timers ~1/s, screenshot capture hung 60 s. Native HAP background behavior not tested; expected to follow app suspension.

## 9. Python / native notes

- Host `/storage/Users/currentUser/.venv/bin/python3` → CPython 3.14.10, `platform.machine()` aarch64, `platform.libc_ver()` musl 1.x, `sys.platform` linux; binary lives under `~/.harmonybrew/opt/python@3.14/bin/python3.14`. This is a userland on the HarmonyOS PC; not an app sandbox runtime.
- `@ohos.multimodalInput` + NDK toolchain present: cmake/ninja/clang 15, `aarch64-unknown-linux-ohos` sysroot under SDK.
- Huawei forum “应用里面包含一个第三方的ELF文件。比如stockfish。能调用执行么”: answer “移动端应用无法通过exec的方式执行二进制文件。PC应用在测试场景下可以通过HNP方式执行…可以尝试通过改造成so的方式集成，通过加载so启动服务。”
- Huawei forum “有人真正做过在鸿蒙app里运行python脚本的功能吗”: community approach: cross-compile CPython to .so with NDK, embed via native module, ship stdlib/scripts in rawfile and unpack, init in native thread, NAPI bridge; C extensions must be cross-compiled and bundled; runtime-downloading .so not allowed (signature checks); namespace isolation requires explicit libpython linking; no official Python runtime; background limits apply. A second forum answer (Nov 2026) repeats the same and mentions CPython 3.12/3.13 cross-compiles.
- tpc_c_cplusplus/lycium (OpenHarmony SIG) has CPython adaptation and build scripts (third-party).
- OpenCV/ncnn: Huawei forum “HarmonyOS使用NCNN框架加载推理模型的解决方案” documents building/linking OpenCV+ncnn .so/.a for arm64-v8a in a HarmonyOS NAPI project (uses tpc_c_cplusplus/lycium, AKI). ONNX Runtime: no official HarmonyOS target; community minimal source build for aarch64-unknown-linux-ohos (msime commit), notes about disabling -Wunused-command-line-argument, bf16 target feature, missing pthread_setaffinity_np, cpuinfo; HAP sherpa-onnx ships its own HarmonyOS libonnxruntime.so (per PR text).

## 10. Exact local doc IDs for citations

- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/ArkWeb简介/web-component-overview`
- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/在应用中使用前端页面JavaScript/前端页面调用应用侧函数/web-in-page-app-function-invoking`
- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/在应用中使用前端页面JavaScript/应用侧调用前端页面函数/web-in-app-frontend-page-function-invoking`
- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/在应用中使用前端页面JavaScript/建立应用侧与前端页面数据通道/web-app-page-data-channel`
- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/设置基本属性和事件/User/Agent开发指导/web-default-useragent`
- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/设置基本属性和事件/管理Cookie及数据存储/web-cookie-and-data-storage-mgmt`
- `开发指南/harmonyos-guides/指南/应用框架/ArkWeb_方舟Web/处理网页内容/Web组件长截图/web-component-long-screenshot`
- `开发指南/harmonyos-guides/指南/AI/Core_Vision_Kit_基础视觉服务/通用文字识别/core-vision-text-recognition`
- `API参考/harmonyos-references/API参考/AI/Core_Vision_Kit_基础视觉服务/ArkTS_API/textRecognition_文字识别/core-vision-text-recognition-api`
- `开发指南/harmonyos-guides/指南/应用框架/ArkUI_方舟UI框架/窗口管理/其他开发场景/控制亮度与常亮_ArkTS/brightness-control`
- `开发指南/harmonyos-guides/指南/应用框架/Background_Tasks_Kit_后台任务开发服务/长时任务_ArkTS/continuous-task`
- `最佳实践/best-practices/应用质量/功耗/应用功耗优化/后台任务低功耗/应用后台运行/bpta-back-task-implement`
- `开发指南/harmonyos-guides/指南/系统/安全/程序访问控制/应用权限管控/应用权限列表/受限开放权限/restricted-permissions`
- `开发指南/harmonyos-guides/指南/系统/安全/程序访问控制/应用权限管控/应用权限列表/开放权限_用户授权/permissions-for-all-user`
- `开发指南/harmonyos-guides/指南/系统/安全/程序访问控制/应用权限管控/应用权限列表/开放权限_系统授权/permissions-for-all`
- `API参考/harmonyos-references/API参考/系统/基础功能/Input_Kit_多模输入服务/ArkTS_API/ohos_multimodalInput_inputEventClient_输入事件注入/js-apis-inputeventclient`
- `API参考/harmonyos-references/API参考/系统/调测调优/Test_Kit_应用测试服务/ArkTS_API/ohos_UiTest/js-apis-uitest`
- `开发指南/harmonyos-guides/指南/系统/调测调优/调试命令/hdc/hdc`; `…/调试命令/uinput/uinput`
- `API参考/harmonyos-references/API参考/应用框架/ArkUI_方舟UI框架/ArkTS_API/屏幕管理/ohos_screenshot_屏幕截图/js-apis-screenshot`
- `开发指南/harmonyos-guides/指南/媒体/Media_Kit_媒体服务/媒体开发指导_C_C/录制/使用AVScreenCapture录屏取码流_C_C/AVScreenCapture录屏基础流程/avscreencapture-c-basic-process`
