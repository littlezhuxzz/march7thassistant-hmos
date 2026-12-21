# March7thAssistant 安卓「网页版 / 云游戏」架构分析与 HarmonyOS 移植可行性

- 仓库：`github.com/moesnow/March7thAssistant`，本地克隆 `repo/`，分析基线 `d6dc741f7d7192fde75a6547e813a269893108c6`（2026-12-19 13:42 +0800）。
- 范围：只分析 `Android/`、`assets/cloud/`、`tools/macos/` 以及与云游戏相关的共享 Python 模块；不修改仓库、不运行 App、不登录账号。
- 记号：除非特别说明，所有路径相对于仓库根目录；`:行号` 指该提交的行号。**[事实]** 来自代码/构建文件/测试；**[估计]** 是人周和风险判断；**[工作区证据]** 是同一工作区里并行 POC 产出的日志/文件（不是本分析重新运行的结果），只用于补充环境约束，并单独标注。
- 目标平台背景：HarmonyOS PC，`uname` 显示 HarmonyOS 7.0.0.130 / API 26 / aarch64（本机查询），SDK 为 `ohos-sdk-ets 26.0.0.38`；本机 Python 3.14.10（`cpython-314-aarch64-linux-musl`）。

---

## 0. 结论摘要（TL;DR）

1. **安卓「网页版」不是 API 客户端，而是一个内置 WebView 宿主 + JS 页面适配器 + 完整共享 Python 任务栈。** 关键复用资产是：
   - `bridge.js` 2,908 行：所有官方云游戏页面内部知识（Pinia/Vue、webpack、DOM 选择器、钱包/排队/弹窗、帧抓取、键鼠/相对鼠标、剪贴板、串流设置）都收敛在这个文件里；
   - `android_cloud.py` 1,490 行 + `webcloud_input.py` 533 行：平台无关的“网页云游戏控制器/输入协议”，只依赖 `WebCloudHost` 的 13 个字符串/二进制接口；
   - 共享 Python 核心：安卓打包了 173 个 `.py`、约 **55.4k 行**（总共享核心 94.4k 行），云游戏实际运行的是 `module/automation`、`module/ocr`、`module/screen`、`tasks/{base,daily,power,reward,activity,weekly子集,challenge}` 等；`Routine/完整运行` 的任务逻辑与桌面版同源；
   - 测试：约 38 个 Kotlin 单测（`WebCloudHostTest`、`WebViewCapabilityTest`、`WebCloudUiTest` 等）和约 88 个 Python 云游戏/安卓入口测试（约 8.4k 行 Python 测试）。这些测试是移植时最有价值的“合同回归网”。

2b. **ArkWeb 路线已在登录/大厅阶段得到设备验证（工作区并行探针，非本分析运行）**：ArkWeb 7.0.0.117（Chromium 144）能加载桌面官方页；原版 Android `bridge.js` 可注入，`probe()` 返回 `entryState=login, loggedIn=false`；`WebMessagePort` 的 `ARRAY_BUFFER` 传输可用（1920×1080 RGBA 8,294,400 字节约 100ms）；`canvas.drawImage(video)` 对合成视频流可用。**登录后的游戏阶段**（真实 WebRTC 视频抓取、Pinia game store 注册、合成键鼠是否能驱动游戏）尚未验证，是当前最大未知（详见 `analysis/device-poc.md`）。

2. **宿主契约可以完整重写而不动 Python 任务栈。** `WebCloudHost` 的所有 Python 入口都是同步 JSON 字符串或 `WebFrameResult` 字节；`window.m7cloud` 的 15 个方法、`m7frameChannel` 两段式 RGBA ArrayBuffer 协议、DOM 鼠标/相对鼠标、SDK 键盘兜底、PixelCopy 错误截图回退，均已在代码和测试中固定。ArkWeb 的 `WebMessagePort`（支持 `ARRAY_BUFFER`）、`javaScriptProxy`、`runJavaScriptOnDocumentStart`、`WebCookieManager`、`onRenderExited` 等能覆盖 Android 侧用到的能力；但**键盘注入路径必须改**：安卓侧键盘走 `WebView.dispatchKeyEvent` 的原生 key 事件，而 ArkWeb 没有等价的公开“向 Web 注入原生按键”接口，必须改走页面 bridge 的 DOM/SDK 键盘（macOS 的 `webkit_bridge.js` 已经用官方 SDK `keyboardKeyDown/Up` 做了同类实现，可作蓝本）。

3. **真正的两个硬阻塞不在 UI，而在运行时与 OCR：**
   - 没有 Chaquopy 等价物。要复用 Python 核心，必须在 HarmonyOS 里嵌入 CPython（自备 stdlib + 扩展模块）或在设备上独立运行 Python，或把 Python 放到 PC/服务器（但任务循环、暂停、登录态都在设备侧，链路会变长）。
   - OpenHarmony 的 Python 包索引（工作区 POC 证据）已有 numpy / Pillow / opencv-python / psutil / shapely / requests 的 `cp314-ohos_aarch64` wheel；但该索引的 `onnxruntime`、`ncnn`、`pyclipper` 目前只有 `cp312` wheel（`rapidocr` 自身是纯 Python，但直接依赖这三者）。工作区后续又从上游 PyPI 取到了 `ncnn` 的 musllinux cp314 轮子，但 `onnxruntime`/`pyclipper` 能否用于 HarmonyOS App 仍未确认。**没有 OCR 原生依赖，Routine/Daily/Power 都跑不起来**——所有云游戏任务都高度依赖 OCR，不是“纯模板匹配”任务。必须先解决 cp312 Python 或为 cp314 构建 onnxruntime/ncnn/pyclipper，或改接系统 OCR/自建推理。

4. **官方页面的内部耦合是长期维护风险，不是一次性移植风险。** 页面是 Vue 3 + Pinia + webpack 的官方云游戏 SPA；`bridge.js` 读取 `#app.__vue_app__.config.globalProperties.$pinia._s`、`webpackChunkcloudgame_web_app`、`webclient` 等 store，并依赖大量中文文案/选择器。工作区 POC 已观测到页面脚本 `main.4.7.0.js`、Vue 3.3.4、Pinia 可读、登录 iframe `user.mihoyo.com/login-platform`；页面改版会让所有平台（安卓/macOS/桌面）同时失效。任何 HarmonyOS 端口都必须沿用“单一页面适配层 + 版本号 + 回归测试”的维护方式，而不是把页面知识散落到 ArkTS。

5. **许可证是 GPL-3.0，代码层面允许移植/分发，但有三个非代码约束：**
   - 分发修改版必须按 GPLv3 提供对应源码、保留许可证与版权声明；
   - 项目本身在桌面端要求首次运行确认“免责声明”，其中直接引用了米哈游《公平游戏宣言》的“严禁使用外挂、加速器、脚本……”和封号后果；**Android 端没有这个确认页**（`strings.xml` 无免责声明），HarmonyOS 端口是否补上需要产品/法务决策；
   - 自动化云游戏仍可能违反米哈游用户协议并导致账号处罚；GPL 只解决代码许可，不解决 ToS/账号风险。第三方模型/美术/商标和 3rdparty 子模块需要单独核对许可。不要在对外分发时破坏项目“免费”的定位。

6. **推荐路线（详见 §6/§8）：**
   - **最快验证整套任务逻辑**：ArkWeb 宿主 + 本地/回环 HTTP 桥 + 现有 Python 核心（可先跑在 PC 或 HarmonyOS 终端），即“宿主与控制端分离”，1–2 周即可验证登录→进入→Routine/Daily/Power；这不能作为最终独立 App，但能最早暴露页面/帧/输入/OCR 的真实问题。
   - **要独立 HarmonyOS App 且最大化复用**：选择 A（ArkWeb 宿主 + 嵌入 CPython/外部 Python + 原生 OCR 依赖），并把 `bridge.js` 拆成“页面适配器 + 可替换传输/输入层”；键盘改为 DOM/SDK 路径，帧抓取保留 Canvas RGBA 并准备 WebGL 兜底。投入估计 14–24 人周（不含 cp314 原生 wheel 构建；若需自建 +2–4 人周）。
   - **不推荐 B（ArkTS 重写任务核心）**：要重写约 30–55k 行任务/OCR/模板逻辑和全部测试，估计 30–60 人周，且没有可复用的回归测试；除了规避 Python 依赖外没有优势。
   - **D（在 HarmonyOS 上跑桌面 Python 云游戏模式）目前没有证据成立**：桌面模式依赖 Selenium + 自带 Chrome for Testing + chromedriver，而本机只有 `htbrowser`（Chromium 132，有 CDP 但非 Selenium 驱动目标）；没有 Linux/Chromium 环境证据。若要用浏览器方案，C2（htbrowser/CDP + 设备上 Python）比 D 更现实，但要求 Python 原生 OCR 依赖先解决。

> **对“是否值得做”的判断**：代码复用度非常高（宿主以外几乎都能复用），单看工程量是“中等偏大”；决定性风险是 HarmonyOS 上 CPython + OCR 原生依赖的可持续供应，以及官方页面/ToS 的长期风险。建议先做 1 周的可行性闸门（§8.4），再决定是否投入完整 MVP。

---

## 1. 端到端架构

### 1.1 组件图（安卓事实）

```text
┌──────────────────────── Android 应用进程 top.m7a ─────────────────────────────┐
│  Compose UI (MainActivity + App.kt + ui/*)                                     │
│   Home / Tasks / Plan / TaskPage / Logs / Settings / WebLoginScreen /           │
│   WebLivePanel(运行画面大/小窗/全屏) / Guide / GameChoice / Feedback ...        │
│        │ StateFlow<TaskState>、actions                                         │
│        ▼                                                                        │
│  TaskController（单例；UI 与任务线程的唯一协调者）                              │
│   ├─ TaskRunnerService（foreground service / 通知栏停止）                       │
│   ├─ WakeLockRenewal（PARTIAL_WAKE_LOCK，10 分钟续期）                          │
│   ├─ WebCloudHost（主线程 WebView 宿主；懒创建；单例复用）                      │
│   │    ├─ Android System WebView (Chromium >= 82)                              │
│   │    │    └─ https://sr.mihoyo.com/cloud/（或 /cloud/m/ 登录页）              │
│   │    │         ├─ bridge.js（document start 注入；仅官方 origin）             │
│   │    │         └─ window.m7frameChannel（WebMessageListener）                 │
│   │    │              JSON 元数据 + RGBA ArrayBuffer 二进制帧                    │
│   │    └─ WebFrameResult / 输入 / 剪贴板 / Cookie / 错误码                      │
│   └─ TaskRun（同时作为 Python 的 `bridge` 对象，方法由 Python 调用）            │
│        └─ Chaquopy CPython 3.14（APK 内 project.zip → filesDir/project）        │
│             ├─ android_task.py（入口、日志、OCR 初始化、任务编排）               │
│             ├─ module/game/android_cloud.py（AndroidWebCloudController）        │
│             ├─ module/automation/webcloud_input.py（AndroidWebCloudInput）      │
│             └─ 共享 module/tasks/utils（含 OCR、模板匹配、任务逻辑）             │
└────────────────────────────────────────────────────────────────────────────────┘
```

另一个同时存在的 Android 模式是“ADB / 虚拟屏 / Shizuku / Root”，它与网页版共享 `android_task.py` 和许多任务模块，但需要 `Android/device-service`（14.7k 行 Java）与 `module/game/adb*.py`；**云游戏模式完全不需要 Shizuku/Root/ADB 设备服务**（`TaskController.startWebCloud` 只检查 WebView/锁屏/移动数据，见 `TaskController.kt:1039-1093`）。这简化了 HarmonyOS 的范围。

### 1.2 组件清单（行数与职责）

| 组件 | 路径 | 行数（该文件） | 职责 | 是否可跨平台复用 |
|---|---|---:|---|---|
| Compose 应用 | `Android/app/src/main/kotlin/top/m7a/**` | 26,295（81 文件） | 界面、状态、生命周期、授权、更新 | 否（设计参考） |
| Android 单元/仪器测试 | `Android/app/src/test/**` 等 | 10,042 | WebCloudHost/UI/能力检测/任务模型 | 仅作规格参考 |
| WebView 宿主 | `WebCloudHost.kt` | 3,268 | WebView 全生命周期、桥、帧、输入、Cookie、探测 | 重写（ArkTS/NAPI） |
| 页面桥 | `assets/webcloud/bridge.js` | 2,908 | 官方页面适配器（窗口、钱包、队列、弹窗、输入、帧） | **高**（改传输/输入层） |
| 能力检测页 | `assets/webcloud/capability_check.html` | 310 | 离线检测 Canvas/WebRTC/H264/DataChannel 等 | 高 |
| 任务控制器 | `TaskController.kt` | 2,147 | TaskRun 生命周期、Python 启动、暂停/恢复/停止、日志、诊断 | 重写（ArkTS） |
| 任务模型/步骤 | `TaskModel.kt`、`TaskSteps.kt` | 952 + 209 | TaskId/配置/步骤计划/白名单 | 参考或移植 |
| 前台服务/唤醒锁 | `TaskRunnerService.kt`、`WakeLockRenewal.kt` | 115 + 48 | 前台通知、进程保活、锁屏续期 | 用 HarmonyOS 能力重写 |
| Python 入口 | `Android/app/src/main/python/android_task.py` | 1,723 | `run()`、`_run_webcloud`、固定配置、OCR 初始化、日志桥 | **高**（改桥适配） |
| 网页云控制器 | `module/game/android_cloud.py` | 1,490 | 登录/时长/排队/首帧/断线/暂停/退出/平台契约 | **高**（改宿主导出） |
| 云输入 | `module/automation/webcloud_input.py` | 533 | 鼠标、滚轮、拖动、相对鼠标、键盘、释放 | **高**（键盘模式需改） |
| 能力检测逻辑 | `WebViewCapability.kt` | 528 | WebView 版本/缓存/结果分类 | 参考 |
| 运行画面 UI | `ui/WebLivePanel.kt`、`ui/WebCloudUi.kt`、`ui/WebLoginScreen.kt` | 624 + 440 + 97 | 画面小窗/全屏/调暗、账号/登录页、状态 | 重写 |
| 桌面云游戏 | `module/game/cloud.py` | 2,532 | Selenium/Chromium 的 PC 云游戏 | 否（Selenium 专属） |
| macOS 云游戏 | `module/game/cloud_webkit.py` + `tools/macos/webview_host/main.swift` + `assets/cloud/webkit_bridge.js` + `module/automation/webkit_input.py` | 1,755 + 1,340(Swift) + 1,833 + 518 | WKWebView 宿主（HTTP 控制） | **高**（A/C 的重要蓝本） |
| 桌面 GUI | `app/**` | 44,337 | PySide6 界面 | 否 |
| ADB 设备服务 | `Android/device-service/src/**` | 14,656（Java） | Shizuku/Root 虚拟屏 | 云游戏不需要 |

> LOC 口径：`wc -l`；Kotlin 主源码 26,295 / 81 文件；Kotlin debug+test 10,042；Android 打包进 `project.zip` 的 Python 为 173 文件 / 55,353 行（`build.gradle:125-200` 的 stage 规则，与 `tests/test_tasks/test_android_package.py:35-72` 用同一规则解析）。整个仓库共享 Python（`module` + `tasks` + `utils`）为 94,398 行。

### 1.3 线程/进程模型

- **UI 主线程**：Compose；`WebCloudHost.attachTo`/`detachFrom`、WebView 创建与大部分 API 必须由主线程调用（`WebCloudHost.kt:1196-1280`、`2593-2750`）。
- **任务线程**：`TaskController.worker` 单线程执行 `TaskRun.execute()`；CPython `run()` 在该线程内同步运行（`TaskController.kt:987-1093`、`1674-1701`）。因此 Python 任务线程阻塞期间，Kotlin 仍可用 `controlExecutor`/主线程处理暂停、登录探测、输入释放。
- **控制线程**：`controlExecutor`（`m7a-webcloud-ctl`）处理 `notifyPythonPause/Resume/Stop`、登录轮询、宿主同步调用（`TaskController.kt:263-268`、`310-330`、`852`、`961`、`1107`）。
- **WebView 主线程**：`WebCloudHost` 用 `main Handler` 转发所有 `evaluateJavascript`、`loadUrl`、Cookie 操作；`executeOnMain` 从 Python 线程同步等待（`WebCloudHost.kt:3048-3086`）。帧请求还有单独的编码线程池（`encodeExecutor`，`WebCloudHost.kt:709-714`、`1750-1792`）。
- **暂停控制器**：`pause_ctl.start_in_memory()` 使用进程内事件，不轮询磁盘（`utils/pause.py:243-...`；Android 调用见 `android_cloud.py:142-155`）。暂停时 Python 任务线程停在 `pause_ctl.checkpoint()`；宿主在 `setPaused(true)` 时立即释放所有输入并取消未完成帧（`WebCloudHost.kt:1187-1194`）。
- **Rust/JS/ArkTS 移植含义**：Python 的同步阻塞模型要求宿主 API 也必须能从后台线程调用并等待；ArkTS 侧应把宿主接口设计成“异步 API + 同步等待/回调”的包装，或把 Python 放到独立线程/进程。纯 ArkUI 的异步模型不能直接提供 `host.probePage()` 的阻塞语义，需要一个“控制桥”层（C1 的 HTTP 方案反而天然异步）。

### 1.4 生命周期（登录 → 开始 → 排队 → 取帧 → 任务 → 停止）

以下是按代码顺序的步骤，均可在上表文件中查到。

#### (0) 应用启动与能力检查
- `TaskController` 单例初始化时，如果持久化的 `runMode == WEBVIEW_CLOUD`，自动调用 `recheckWebView(force=false)`（`TaskController.kt:356-373`）。
- `WebViewCapability.kt` 要求系统 WebView 的 Chromium 主版本 ≥ 82 且支持 `WEB_MESSAGE_LISTENER`（`WebViewCapability.kt:160-212`、`WebCloudHost.kt:3174-3190`）。检查分为：
  - 快速检查（读取包名、版本、默认 UA，解析真实 Chromium 主版本；对荣耀/华为等定制包只从 UA 取版本，不拿壳版本号误判，`WebCloudHost.kt:207-256`）；
  - 真实能力检测：单独创建一个临时 WebView + `WebViewAssetLoader` 加载本地 `capability_check.html`，离线检测（不登录、不耗时长）（`WebCloudHost.kt:933-1160`、`capability_check.html:1-310`）；
  - 结果按 provider/version/Android SDK/checkVersion 缓存（`WebViewCapability.kt:1-58`）；
  - 结果分类：`READY / VERSION_TOO_LOW / UNSUPPORTED / INDETERMINATE`（`TaskModel.kt:24`）。
- UI 用这些状态决定“登录/更新 WebView/重试/换游戏”（`WebCloudUi.kt:154-204` 及 `strings.xml` 中相关文案）。

#### (1) 登录（用户手动，一次性）
- `WebLoginScreen` 强制竖屏并挂载同一个 WebView；进入时 `actions.openWebLogin()`，离开且仍是 LOGGING_IN 时 `closeWebLogin()`（`WebLoginScreen.kt:48-75`）。
- `TaskController.openWebLogin()` 切到 `login_portrait` 模式并启动 1 秒轮询（`TaskController.kt:708-731`、`2129`）；`WebCloudHost.setViewportMode("login_portrait")` 使用 `/cloud/m/` + 移动 UA，并显式 `loadUrl`（`WebCloudHost.kt:1462-1487`、`2782-2802`；`uaForViewportMode`/`defaultUrlForViewportMode` 在 `258-272`）。
- 登录在官方 `user.mihoyo.com` iframe 内完成；桥不注入该跨域 iframe（Android 仅对 `https://sr.mihoyo.com` 注入，`WebCloudHost.kt:2640-2653`）。轮询每秒调用 `webHost.probePage(1500)`，用 `isProbeLoggedIn` 判定（`TaskController.kt:310-331`、`WebCloudHost.kt:501-511`）；判定字段来自 `bridge.probe()` 的 `loggedIn` / `entryState`。
- 已登录：`confirmWebLogin()` 刷新并持久化 Cookie，切回 `game_1080` 并显式加载 `/cloud/`（`TaskController.kt:733-750`）。用户关闭登录页：flush Cookie 并切回游戏模式（`TaskController.kt:719-731`）。注销/换号：`clearLoginData()` 清 WebStorage/HttpAuth/全部 Cookie 并销毁 WebView（`WebCloudHost.kt:2399-2515`）。
- UI 侧“曾经登录过”的记忆只在本地 UI 状态中（`MainActivity.kt:112-179`、`WebCloudUi.kt:164-172`），真正登录有效性由每次任务的 `probe` 确认。

#### (2) 点击开始 → 启动任务
- `TaskController.start()` 对 `WEBVIEW_CLOUD` 调用 `startWebCloud()`（`TaskController.kt:987-993`、`1039-1093`）：
  - 校验任务属于 `WEBVIEW_CLOUD_TASKS`（目前是 `TaskId` 全集，`TaskModel.kt:4-42`）；
  - `plannedSteps` 全为 DISABLED 时拒绝启动（`TaskRunnerService` 前的检查，`TaskController.kt:1042-1046`）；
  - 快速 WebView 检查、锁屏检查、移动数据策略检查（未允许流量且当前 cellular 则失败，`1034-1066`）；
  - 创建 `TaskRun`，重置运行状态，启动前台服务 `TaskRunnerService`（`1068-1093`）。
- `TaskRunnerService.onStartCommand` 进入前台通知；`controller.begin(::finish)` 开始执行（`TaskRunnerService.kt:40-90`）。
- `TaskRun.execute()` 获取 `PARTIAL_WAKE_LOCK` 并每 10 分钟续期，创建运行记录、写 active marker，调用 `ensureWebViewCapabilityBeforeRun()`（首次正式连接可能再次能力确认），然后 `runPython()`（`TaskController.kt:1460-1550`）。
- `runPython()` 解压 `project.zip` 到 `filesDir/project`（仅首次 Python 启动，之后升级只刷新 `assets/module/tasks/utils`，保留配置/日志，`TaskController.kt:2089-2112`），`Python.start(AndroidPlatform(context))`，取 `android_task` 模块；对云游戏模式调用带 `run_mode` 和 `webHost` 的 14 参数 `run()`（`TaskController.kt:1674-1701`）。
- 启动前台服务/锁屏/电量模式会在日志里记录；失败时 `stopTimeout` 60 秒后强杀进程（`TaskController.kt:1095-1114`）。

#### (3) Python 初始化与页面就绪
- 入口：`android_task.run(...)` 切到工作目录，设置 `MARCH7TH_NON_INTERACTIVE=1`，按 `run_mode` 进入 `_run_webcloud`（`android_task.py:1415-1424`、`1079-1084`）。
- 校验 `task ∈ WEBCLOUD_TASKS`（13 个，见 `android_task.py:79-95`），校验并合并设置：`build_settings` 要求传入 JSON 恰好包含 108 个键，再覆盖 `WEBCLOUD_FIXED_SETTINGS`（`control_backend=cloud`、`ui_profile=pc_1080`、`notification_enable=False`、`game_optimization_enable=True` 等，`android_task.py:72-108`、`166-181`）。**Android App 的 Kotlin `TaskConfig.toSettings()` 必须与这份键集合完全一致。**
- 加载语言、初始化 OCR（`_init_android_ocr`：NCNN 优先，失败回退 RapidOCR ONNX，`android_task.py:249-273`）；上报 `ocrStarting/ocrReady`。
- `get_game_controller("cloud")` 在 `sys.platform == "android"` 时绑定 `AndroidWebCloudController`（`module/game/__init__.py:13-18`、`53-56`）；`attach_web_host(web_host, bridge)` 绑定 Kotlin 宿主与 bridge，并启动进程内暂停控制器（`android_cloud.py:142-155`）。
- `_remember_screens` 劫持 `controller.capture_frame` 以缓存报错画面；设置错误截图回调（`android_task.py:1125-1150` 附近；`_save_error_frames` 在 403-445）。
- `auto.reload_connection()`、`screen.reload_profile()` 到 `("cloud", "pc_1080")`，初始化模板匹配/OCR 缓存（`android_task.py:1198-1204`）。
- 调 `controller.start_game_process()`：检查移动数据并 `_ensure_page_ready()` → `host.ensurePageReady(GAME_URL, "game_1080", 30000)`（`android_cloud.py:800-858`）。
- `ensurePageReady` 的宿主语义（`WebCloudHost.kt:1312-1460`）：
  - 若模式变了或页面不是 `/cloud/`，切 UA、flush Cookie、显式 `loadUrl`；反复探测到 `document.readyState ∈ {interactive, complete}`、`location.href` 为官方域、`window.m7cloud.probe` 可用；若 bridge 未注入则最多手动 `evaluateJavascript` 注入 2 次；遇到 `chrome-error://` 或主帧失败最多重载 2 次；超时返回 `webview_page_not_ready`。
  - `game_1080` 下注入 `<meta name="viewport" content="width=1920,height=1080,initial-scale=...">`（`WebCloudHost.kt:2805-2813`；`gameViewportContent` 在 294-298）。

#### (4) 进入云游戏（大厅/时长/排队/首帧）
入口 `controller.enter_cloud_game()` → `_startup_entry_impl()`（`android_cloud.py:1094-1320`）：
1. 若页面尚未就绪，再 `_ensure_page_ready`。
2. `_wait_initial_probe`：等待 `probe` 的 `entryState/loggedIn`，最多等 `_entry_ready_timeout_s=15s`，其中 `lobby` 最多等 6s 水合（`android_cloud.py:910-950`、`64-84` 的时序参数）。
3. 处理残留弹窗（关闭/断线/付费确认/时长不足/选队）并最多重载一次官方页；处理断线重连（每轮最多 1 次）。
4. 登录态检查：`entryState == login` 或 `!loggedIn` → `webLoginChanged("LOGGED_OUT")`、抛 `webview_not_logged_in`。
5. 注入初始 localStorage（`assets/config/initial_local_storage.json`；`_inject_initial_local_storage`，`android_cloud.py:654-702`）并应用安卓串流默认：兼容模式开关（`cloud_game_compatible_mode`，默认 True）、帧率 30、关闭首次菜单引导、`gameLang=zh-CN`；若 store 尚未准备好且 storage 变了，重载一次（`704-766`、`applyStreamSettings` in `bridge.js:2676-2825`）。自动战斗开启时再写 `cg_hkrpg_cn_cloudData` 的自动战斗/二倍速开关（`android_cloud.py:768-794`）。
6. `_validate_wallet_and_time`：从 `wallet`（Pinia 优先、DOM 兜底；Pinia 字段映射见 `bridge.js:633-716`）读取免费/付费时长与畅玩卡；`cloud_game_use_paid_time` 关闭时免费时长 ≤0 → `cloud_time_exhausted`；付费开启时检查 free+paid；读不到 → `cloud_time_unreadable`（`android_cloud.py:952-999`）。
7. 大厅：`_eval_bridge("window.m7cloud.clickEnter({signedInLobbyOnly:true})")`（`android_cloud.py:1205-1211`）。
8. 排队：`probe.entryState == in_queue` → 记录 `queue.waitText`，每 2s 轮询；超过 `cloud_game_max_queue_time`（默认 60 分钟，0 表示不限）抛 `cloud_queue_timeout`；暂停时间从计时中扣除（`android_cloud.py:1249-1267`、`_active_now`/`_get_max_queue_minutes`）。选队：`selectQueue(prefer_paid)` 根据是否有畅玩卡/付费设置选择快速或普通队列，必要时弹出/确认“星云币时长”确认框；未开启付费而出现支付确认时点“暂不使用/取消”并抛 `cloud_paid_time_disabled`（`bridge.js:1708-1816`，`android_cloud.py:1220-1248`）。
9. 游戏加载/运行：`_wait_for_first_frame`（最多 45s，等 `player.frameReady` 并抓一帧非黑画面；连续黑帧也会触发断线/顶号探测），首帧就绪后 `cloudState("game")`、`gameReady`（`android_cloud.py:1031-1083`；`android_task.py:1212-1230`）。
10. 失败/断线：`_inspect_probe_dialogs` 将文案映射为 `browserUnsupported / insufficientTime / duplicate_login / kicked_idle / session_ended / network / compatible_mode_prompt / render_failed` 等，按错误码抛出（`android_cloud.py:864-909`、`bridge.js:937-1013`）。

#### (5) 任务执行
- `_run_webcloud` 根据 task 分发（`android_task.py:1232-1330`）：
  - `MAIN`：`_run_webcloud_main`（完整运行：兑换码→遗器清理→培养目标→活动→历战余响→清体力→合成自塑尘脂→余烬兑换→货币战争→差分宇宙→混沌/虚构/末日→领奖→每日实训）；
  - `ROUTINE`：`_run_webcloud_routine`（日常：兑换码→遗器清理→培养目标→活动→历战余响→清体力→领奖→每日实训）；
  - `DAILY`/`POWER`/`REDEEM`：桌面共享 `Daily.run`/`Power.run`/`Redemption.start`；
  - `CURRENCY_WARS(_LOOP)`、`DIVERGENT(_LOOP)`、`FORGOTTEN_HALL`/`PURE_FICTION`/`APOCALYPTIC`、`UNKNOWABLE`。
  - 组合任务由 `_run_webcloud_composite`（`android_task.py:734-840`）按配置和周期（`plan.due`）决定步骤；每步通过 `bridge.reportStep(name, started/succeeded/failed, detail)` 上报；成功摘要 `bridge.reportSummary`。
  - 循环任务最多连续失败 3 次自动止损（`android_task.py:840-865`）。
  - 运行期每 20s 检查移动数据/时长/登录/断线弹窗（`android_cloud.py:1326-1349`）；单次取帧失败会诊断并最多重连 1 次（`461-487`、`489-571`）；连续 3 次取帧超时转 `webview_frame_failed`。
  - 任务执行期间暂停：主线程 `pauseWebTask` 释放全部输入、`setPaused(true)`，Python 卡在检查点；用户点继续时，Kotlin 先调用 Python 的 `verify_or_reconnect_after_resume`（探测页面/首帧/移动数据，`android_cloud.py:1351-1430`），成功后再放行。
  - 离开前台/锁屏超过 3 分钟：`onPauseAutoStopTimeout` 记录 `webview_pause_timeout` 并走停止/清理（`TaskController.kt:879-916`、`965-969`、`2128`）。

#### (6) 收尾 / 停止
- 用户停止：`TaskController.stop()` 设置 `cancelled`，释放输入并 `notifyPythonStop()`，进入 STOPPING（`TaskController.kt:1095-1114`）；Python 在下一个检查点抛 `RunStopRequested`。
- Python `finally`（`android_task.py:1344-1412`）：
  - 恢复配置回调、上报进度；
  - `bridge.cleaning()`；
  - `controller.finish_run(graceful=not bridge.isCancelled())`；`finish_run` 调 `stop_game`（`android_cloud.py:1482-1489` 附近）→ 宿主 `exitCloudGame(8000)`；
  - `exitCloudGame`：先 `releaseAllInputs`，若在排队则 `leaveQueue` 并轮询确认；若未连接则直接重置；否则 `stopGame()` 并轮询 `probe` 直到 `!connected && !started`；超时强制 `about:blank` 断开串流，返回 `cleanup_pending`（`WebCloudHost.kt:2187-2320`）；
  - 确认后 `bridge.webExitConfirmed()`；
  - 保存遮挡 UID 的出错画面、输出 OCR/模板/取帧统计、关闭 OCR/推理会话；
  - 结果码返回 Kotlin（`success`/`stopped`/`task_failed`/`webview_*`/`cloud_*`）。
- Kotlin 结束阶段：`resolveFinalWebCloudResult` 处理取消/清理未确认（`TaskController.kt:200-206`），刷新记录、上报统计；停止超时 60 秒时强杀进程。
- **登录态 Cookie 在退出云游戏时不清理**，只清当前页面/内存；用户显式注销才清全部（`WebCloudHost.kt:2320-2334`、`2399-2515`）。这是“重启不用重新登录”的基础。

### 1.5 两个视口模式（`m/` 与 `/cloud/`）

| 模式 | URL | UA | 布局 | 用途 |
|---|---|---|---|---|
| `login_portrait` | `https://sr.mihoyo.com/cloud/m/` | Android Mobile UA（Chrome/系统内核版本） | 竖屏；不注入 1920 viewport | 内置登录页，iframe 登录 |
| `game_1080` | `https://sr.mihoyo.com/cloud/` | Windows 桌面 UA | 强制 `width=1920,height=1080`，按 WebView 宽度设 initial/min/max scale；容器按 16:9 适配 | 任务运行 |

- 常数与 UA 生成：`WebCloudHost.kt:258-272`、`3174-3180`。
- 模式切换必须**显式 loadUrl**，不能对 `/cloud/m/` 直接 reload；`applyViewportModeOnMain` 会递增 generation、释放输入、flush Cookie、改 UA、加载对应 URL（`WebCloudHost.kt:2782-2802`）。
- 页面元素坐标用逻辑 1920×1080，再映射到实际 WebView 元素的 `getBoundingClientRect`（`bridge.js:1182-1196`）；所以**布局必须稳定为 1920×1080 CSS 像素**，否则点击/相对鼠标坐标漂移。HarmonyOS 实现必须保留这一点，并处理窗口缩放/小窗/全屏时重新写入 viewport（`AspectFrameLayout`/`injectGameViewportOnMain`）。

### 1.6 画面显示与“调暗”
- 运行时画面是**同一个 WebView**在 Compose 布局中移动/缩放（`AndroidView` 工厂创建 `FrameLayout` 并 `attach` 到 `WebCloudHost`，`WebCloudUi.kt:434-440`）。`WebLivePanel` 明确避免在切页签/缩小时换容器，因为换容器会让网页认为切到后台、打断串流（`WebLivePanel.kt:131-186`）。
- 三种形态：首页大画面、其他页签小窗、横屏全屏；调暗仅把窗口亮度降到 0.01 并覆盖半透明层，**取帧读的是页面 Canvas，不受窗口亮度影响**（`WebLivePanel.kt:118-120`、`558-576`）。
- 全屏时强制横屏并隐藏系统栏；离开前台/锁屏触发暂停，回来需用户点继续（`TaskController.kt:799-873`；`WebLivePanel.kt:508-555`）。
- HarmonyOS 移植要点：Web 组件既要能嵌入不同页面/尺寸，又不能被销毁重建；ArkUI 中可以用同一个 `Web` 组件 + 状态控制尺寸/层级，但“切页签”若导致组件卸载会中断串流。需参考 `WebLivePanel` 的做法，在根节点保留 Web 组件并用可见性/布局尺寸切换。

---

## 2. WebView 宿主契约（Android 事实）

### 2.1 页面注入、origin 限制与通道

- **注入时机**：`WebViewCompat.addDocumentStartJavaScript(view, bridgeScript, setOf("https://sr.mihoyo.com"))`（`WebCloudHost.kt:2640-2653`；`OFFICIAL_ORIGIN` 在 `3177`）。若系统不支持 document-start，则在 `onPageFinished` 手动 `evaluateJavascript` 注入（`2702-2720`）；`ensurePageReady` 还会再检查 `window.m7cloud` 并手工补注入最多 2 次（`1312-1460`）。
- **桥版本**：`bridge.js` 内 `BRIDGE_VERSION = '2026.12.1'`（`bridge.js:13`）；Python/宿主通过 `probe`/`ensurePageReady` 读取版本，桥不匹配会返回 `webview_bridge_mismatch`。桥本身有幂等保护（重复注入直接返回，`bridge.js:16-18`）。
- **仅官方 origin**：`isOfficialCloudHost` 要求 `https://sr.mihoyo.com`（`WebCloudHost.kt:173-184`）；桥只注入该 origin，`probePage`/`evalScript` 也拒绝非官方页面（`1489-1561`）。登录 iframe（`user.mihoyo.com`）拿不到桥，登录必须由用户手工完成。
- **JS → 宿主的帧通道**：AndroidX `WebMessageListener`，通道名 `m7frameChannel`，只接受 `https://sr.mihoyo.com` 且仅主帧（`WebCloudHost.kt:2640-2646`、`3181`）。页面侧通过 `window.m7frameChannel.postMessage()` 发消息（`bridge.js:2394-2408`）。
- **能力/诊断通道**：`m7capChannel` 仅用于离线 `capability_check.html`（`WebViewCapability.kt:13-27`）。
- **键盘/鼠标**：见 §2.4。鼠标和大多数动作通过桥的 `window.m7cloud.*` 方法；键盘在 Android 上走**原生 WebView key dispatch**，不是桥方法。
- **页面状态读取**全部在 `window.m7cloud.probe()` 中聚合（`bridge.js:1590-1611`），包括：
  - `entryState`（见 §2.7）、`loggedIn`、`wallet`、`queue`、`dialogs`、`player`、`passportRect`、`viewport`、`desktopUa`、`relativeStats`、`frameSeq`。
- **对官方页面内部的全部依赖集中在 `OFFICIAL_ADAPTER`**（`bridge.js:27-181`）：Pinia 根路径 `#app.__vue_app__.config.globalProperties.$pinia`、store 名（client/gameMouse/common/dispatch/login/home/walletPlaycard/settings/…）、webpack chunk 名 `webpackChunkcloudgame_web_app`、SDK 方法名 `mouseMove`、25 组选择器和 12 组中文弹窗关键词。移植时可以整体保留，只需替换 `m7frameChannel` 传输和键盘路径。

#### 起点：页面可用的判据
1. `location.href` 必须真实位于 `https://sr.mihoyo.com/cloud...`（`probePage` 里额外检查 `chrome-error://` 和非官方前缀，`WebCloudHost.kt:1489-1528`）；
2. `window.m7cloud.probe` 存在且返回对象；
3. `document.readyState` 为 `interactive`/`complete`（`ensurePageReady`，`1352-1460`）；
4. 对 `game_1080`，再检查/注入 1920 viewport。

### 2.2 `window.m7cloud` JS API（共 15 个成员）

所有方法都经过 `runSafe` 包装：异常转为 `{ok:false, code, error, detail, bridgeVersion}`；成功返回值都带 `bridgeVersion`，并有 `ok`（`bridge.js:313-363`）。

| 方法（行） | 语义 | 关键返回/错误 |
|---|---|---|
| `version`（1588） | 桥版本字符串 | `'2026.12.1'` |
| `probe()`（1590-1611） | 聚合页面状态；不点击、不改页面 | 字段见 §1.4/§2.7 |
| `clickEnter({signedInLobbyOnly})`（1613-1706） | 关闭引导层，点击 `.wel-card__content--start` 进入大厅；已在游戏/加载/排队则直接返回 | `webview_not_logged_in`、`webview_bridge_mismatch`（找不到 `enterStartBtn`） |
| `selectQueue(preferPaid)`（1708-1816） | 处理星云币确认/选队；`playCardActive` 或 `preferPaid` 选快速队列（index 0），否则普通（index 1）；未开启付费时拒绝对话框 | `cloud_paid_time_disabled`、`webview_bridge_mismatch` |
| `openLogin()`（1818-1841） | 点击 `.welcome-wrapper__btn` 打开登录 iframe（当前任务流程未使用，保留给调试/未来） | `webview_bridge_mismatch` |
| `dismissOverlays()`（1843-1927） | 关闭可安全关闭的引导/协议/普通弹窗；保护时长、断线、选队、登录等弹窗 | `dismissed`、`actions` |
| `leaveQueue()`（1929-2019） | 点排队退出按钮并确认；不排队返回 `not_queuing` | `webview_bridge_mismatch` |
| `stopGame()`（2021-2042） | 调用 Pinia `client.stopGame(true, false)`，清空剪贴板缓冲、释放全部输入 | `webview_bridge_mismatch`（Pinia 不可用） |
| `key(keyName, down)`（2044-2082） | 向 `window` 派发 `KeyboardEvent`（`keydown`/`keyup`）；需要玩家事件层可见 | `webview_disconnected`、`webview_bridge_mismatch`、`game_menu_open` 等 |
| `mouse(action, x, y, extra)`（2084-2291） | `move/down/up/click/drag/wheel`；在 `.game-player__event-layer` 上派发鼠标事件；支持 `shiftKey/ctrlKey/altKey`、拖拽定时器、滚轮 | `invalid_argument`、`webview_disconnected`、`webview_bridge_mismatch` |
| `relative(dx, dy)`（2293-2377） | 视角相对移动；优先 DOM `mousemove`（需 pointer lock 同步），否则通过 webpack 找到官方 SDK 的 `mouseMove`；缺 SDK 抛 `webview_bridge_mismatch` | `cursor_not_locked`、`sdk_relative_mouse` 等 |
| `releaseAll()`（2379-2390） | 释放桥内记录的按键/鼠标/拖拽 | `releasedKeys/Mouse/cancelledDrag` |
| `captureFrame(reqId, format, quality, crop, useArrayBuffer)`（2392-2575） | 抓取 `.game-player__video`（video 或 canvas）的一帧；见 §2.3 | `webview_no_frame`、`webview_frame_failed` |
| `setClipboard(text)`（2585-2674） | 同步剪贴板，供游戏内“粘贴”使用；见 §2.5 | `invalid_argument`、`clipboard_not_synced` |
| `applyStreamSettings(opts)`（2676-2825） | 改 Pinia 设置（兼容模式、fps、引导、`gameLang`）并写 localStorage；返回 `storageChanged/appliedViaStore/codeType` | 无异常（缺 store 时降级 DOM/localStorage） |

辅助 API：`window.m7frameChannel.postMessage()`、`window.m7capChannel.postMessage()`。

### 2.3 帧抓取协议（核心）

#### 2.3.1 JS 侧
- 源选择器：`.game-player__video`（`OFFICIAL_ADAPTER.selectors.gameVideo`，`bridge.js:49`，`2433-2440`）；接受 `VIDEO` 或 `CANVAS`。视频必须 `readyState >= 2` 且有正尺寸；canvas 必须是正尺寸且不是 300×150 的默认值（`2442-2457`）。
- 尺寸上限：源 > 4096×2160 直接失败（`2459-2461`）。
- `format`：`auto | rgba | jpeg | png | webp`。`auto` 且 `useArrayBuffer=true` → `rgba`，否则 `jpeg`（`2411-2431`）。`rgba` 必须允许 ArrayBuffer。
- `crop` 是相对源尺寸的 `[c0,c1,c2,c3]`（left/top/width/height 比例），夹紧并换算为整数像素（`2463-2478`）。
- 复用离屏 canvas；`ctx.drawImage(source, left, top, width, height, 0, 0, width, height)`（`2480-2497`）。
- `rgba` 路径：`getImageData` → 把 `Uint8ClampedArray.buffer`（必要时 slice）通过 `channel.postMessage(buf)` 发送（`2501-2533`）。先发一条 JSON 元数据消息（含 reqId/format/width/height/sourceWidth/sourceHeight/frameSeq/drawMs/jsMs），再发 ArrayBuffer（`2513-2526`）。
- 非 rgba 路径：`canvas.toDataURL(mime, q)` 返回 dataURL，放在**同一条 JSON** 里（`2536-2571`）。`quality` 为 0–100，内部换算到 0.1–1.0。
- 失败：`postFrameError` 同时 `channel.postMessage(JSON error)`，返回值作为同步回执（`1562-1585`）。
- 错误码：`webview_no_frame`（无视频/无解码帧/尺寸未就绪）、`webview_frame_failed`（不支持格式、源过大、getImageData/toDataURL 失败、无 canvas/context、ArrayBuffer 不支持）。

#### 2.3.2 Kotlin 侧
- Python 调用 `host.captureFrame("auto", 92, c0, c1, c2, c3, preferSource=true, 4000)`（`android_cloud.py:514`）。
- `captureFrame` 拒绝在主线程调用（`WebCloudHost.kt:1575-1578`）；`auto` 且同时支持 `WEB_MESSAGE_LISTENER`/`WEB_MESSAGE_ARRAY_BUFFER` 时选 `rgba`+ArrayBuffer，否则 `jpeg`+dataURL（`1592-1618`）。RGBA 通道单次失败时，`auto` 会降级一次 JPEG（`1620-1634`）。
- 帧请求 ID 递增、注册到 `FrameChannelCoordinator`；主线程执行 `window.m7cloud.captureFrame`，等待 `CompletableFuture` 最多 4s；generation 变化/暂停/取消会返回 `webview_call_cancelled`（`1637-1703`、`3048-3117`）。
- `FrameChannelCoordinator`（`WebCloudHost.kt:513-698`）：
  - 字符串消息先解析 `reqId/ok/errorCode/error`；若带 `dataUrl`，解码 base64 并完成 future；否则记录 `meta` 并把 `reqId` 放入 FIFO `binaryQueue`；
  - 紧随其后的 ArrayBuffer 消息从 FIFO 取 reqId；若对应请求仍在 pending，则校验 RGBA 字节长度 = width*height*4 后完成 future；因此**旧的/超时的 ArrayBuffer 不会错配给新帧**（注释在 610–614、548–549）；
  - 最多保留 64 个待匹配二进制消息（`664-666`）；`failAll` 在暂停/代际变化时清空。
- `WebFrameResult` 通过 Chaquopy 返回给 Python 的是 `bytes`（不用 base64）；字段 `ok/bytes/format/width/height/sourceWidth/sourceHeight/frameSeq/elapsedMs/errorCode/errorMessage`（`WebCloudHost.kt:72-130`）。**这是性能关键：主路径 1920×1080 RGBA 约 8.3MB，从 JS 复制到 Java 再复制到 Python bytes。**
- **PixelCopy 回退**：仅当 `preferSource=false` 时使用（`WebCloudHost.kt:1588-1590`、`1705-1810`）；通过 `PixelCopy.request(window, rect, bitmap, ...)` 抓取窗口可见区域，再在 `encodeExecutor` 编码为 JPEG/PNG/RGBA。Python 只在 `capture_error_frame` 拿不到播放器帧（如大厅报错）时用 `prefer_frame=False`（`android_cloud.py:582-644`）。Android 用 `view.scaleX/scaleY` 处理小窗缩放（`1726-1734`）。
- **帧序号**：JS `frameSeq` 每次抓帧递增；Python 保存 `self._frame_seq` 并用于 `_TaskLog.remember_screen` 判断“同一帧”。`capture_error_frame` 在无法取得整屏时不会把非整屏画面当报错现场。

#### 2.3.3 Python 侧解码与逻辑坐标
- `_decode_frame_result`（`android_cloud.py:398-459`）：
  - `rgba`：校验长度，用 `Image.frombuffer("RGBA", (w,h), raw, "raw", "RGBA", 0, 1).convert("RGB")`；JPEG/PNG/WebP 用 Pillow 解码。
  - 以 `sourceWidth/sourceHeight` 判断是否 1920×1080；裁剪后维护 `screenshot_pos=(left, top, w, h)` 与 `scale_factor`，使 OCR/模板坐标可映射回 1920×1080 逻辑坐标。
  - `prefer_frame` 与 PixelCopy 情况下使用不同映射（`442-459`）。
- `capture_frame` 默认 `retry_frame_errors=True`，单次失败会检查移动数据/探测断线/即将掉线，并按需重连一次（`android_cloud.py:489-571`）。
- 错误处理：`_IMMEDIATE_FRAME_ERROR_CODES`（render_gone/disconnected/compatible_mode_required/render_failed/bridge_mismatch/page_not_ready/not_logged_in/unsupported）直接抛；`_RETRYABLE_FRAME_ERROR_CODES`（no_frame/frame_failed）重试/重连；连续 3 次 `webview_timeout` 也升级为 `webview_frame_failed`（`android_cloud.py:31-62`、`489-571`）。

### 2.4 输入派发

#### 2.4.1 Python 输入层（`webcloud_input.py`）
- 逻辑坐标恒为 1920×1080；超界夹紧（`_clamp_point`，`124-131`）。
- 鼠标全部通过 `host.sendMouse(action, x, y, x, y, duration, wheelDeltaY, "dom", 3000)`（`226-357`）。
  - `move/down/up/click/wheel`；`drag` 若总时长 ≤2s 且无末尾停顿，直接发 `drag`，否则 Python 自己 `down → 多次 move → up`（`310-357`）。
  - 滚轮默认每步 `deltaY = ±10`，可重复（`292-309`）。
- 相对鼠标：每轴限制 2000，超出按 `MAX_RELATIVE_STEP` 自动分片，逐片调用 `host.sendRelativeMove(dx, dy, 3000)`（`361-386`）。
- 键盘：`host.sendKey(norm, "tap"|"down"|"up", holdMs, "native", timeout)`（`403`、`410`、`423`、`430`、`453`、`467`）；
  - 按下 ≤2000ms 用 `tap`；更长的长按走 `down` + 每 2s 续期 `down` + 最终 `up`（`397-435`）；
  - `press_key_down/up` 独立暴露（`443-471`）；`secretly_write` 用 `shiftleft` + 字符 key tap（`476-515`，目前仅桌面 `tasks/game` 使用）；
  - 连续输入失败达到阈值抛 `webview_input_unresponsive`（`150-166`）；致命输入错误码立即抛（`168-225`）。
- `release_all` 调 `host.releaseAllInputs()`，`close` 先释放再把自己从 `pause_ctl` 输入集合移除（`516-533`）。
- 与 `pause_ctl` 集成：`AndroidWebCloudInput` 在 `begin_input_dispatch` 中登记，暂停时自动释放所有已登记的输入（`webcloud_input.py:117-123`、`utils/pause.py:198-213`）。

#### 2.4.2 宿主输入层
- **键盘（Android 原生路径）**：
  - `sendKey("native")` 把键名映射为 Android `KeyEvent` keycode（`WebCloudHost.kt:310-427`），通过 `dispatchNativeKeyOnMain` 注入 WebView（`2829-2844`）；持有中的原生键记录在 `heldNativeKeys`，用于计算 `metaState`（`428-437`）和安全释放；
  - 每个按下都有 5s 安全释放定时器（`SAFETY_KEY_HOLD_MS=5000`，`3189`）；`tap` 的按住时长被夹紧为 30–2000ms；
  - `sendKey("dom")` 则调用 `window.m7cloud.key`（`1889-1946`）；当前 `webcloud_input` 不用 dom 键模式。
  - 暂停/代际变化时 `cancelNativeKeyTimer`、`releaseAllOnMain`；`heldDomKeys` 也会被 release（`2120-2128`、`2897-2916`）。
- **鼠标**：
  - `dom`：`sendMouse` 调 `window.m7cloud.mouse`，将 x/y/endX/endY/duration/wheel 连同已按住的 alt/shift/ctrl 状态传给页面（`1947-2129`）。合法的逻辑坐标范围 0–1920 / 0–1080；`drag` 时长夹紧 100–2000ms；`wheel` 不支持 touch 模式。
  - `touch`：通过 `WebView.dispatchTouchEvent` 发送 `ACTION_DOWN/MOVE/UP`，按 WebView 尺寸缩放（`2006-2064`、`2861-2895`）。当前网页输入不使用 touch 模式；这是给旧/特殊设备的备选路径。
- **相对鼠标**：`sendRelativeMove` 校验 ±2000 与有限值，调 `window.m7cloud.relative(dx,dy)`（`2133-2168`）。
- **安全释放**：桥内 `releaseAllInternal` 释放所有 `heldKeys`、发 mouseup、清掉拖拽/安全定时器（`bridge.js:1331-1361`）；宿主 `releaseAllInputs` 递增 generation 并在主线程调用 `releaseAllOnMain`（同时 dispatch 原生按键 up、触摸 up、调用页面 releaseAll）（`WebCloudHost.kt:2169-2185`、`2897-2916`）。暂停、切模式、detach、退出、进程崩溃后都会走到这里。
- **桥内输入语义**（`bridge.js`）：
  - 鼠标事件直接 `dispatchEvent` 到 `.game-player__event-layer`；`mousemove` 支持 `movementX/Y` 注入；`drag` 用 `setTimeout` 分步，最长 4500ms，并每 5s 安全释放（`2084-2291`、`1318-1329`）；
  - 相对鼠标先检查 `gameMouse.isRemoteCursorLocked`；若已锁定且同步，直接在事件层中心派发带 `movementX/Y` 的 `mousemove`；否则在 `webpackChunkcloudgame_web_app` 中寻找具有 `mouseMove` 的对象并调用 `mouseMove({x:0.5,y:0.5},{x:dx,y:dy})`（`2293-2377`、`1414-1542`）；`installPointerShim` 重写 `Document.pointerLockElement` / `Element.requestPointerLock` / `document.exitPointerLock`，让页面以为指针已锁定（`1363-1412`）；
  - 键盘 `key()` 用 `KeyboardEvent` 设置 `key/code/keyCode/which/location/modifiers`，`keydown` 带 5s 安全释放（`2044-2082`、`1247-1283`、`1293-1297`）；注意它派发在 `window` 上；
  - **重要差异（移植风险）**：安卓实际键鼠输入的关键路径是“原生键盘 + 页面 DOM 鼠标/相对鼠标”；`window.m7cloud.key` 很少被生产使用。而 macOS 的桥（`assets/cloud/webkit_bridge.js`）使用官方 SDK 的 `keyboardKeyDown/Up` 与 `keyboardKeyEvent`，并有 IME 分支（`webkit_bridge.js:1562-1635`、`449-491`）。在 ArkWeb 没有原生 key 注入的情况下，应优先验证 macOS 的 SDK 键盘方案，而不是直接依赖 `window.m7cloud.key` 的 `window` 派发。

#### 2.4.3 键盘/鼠标在当前任务中的实际使用
- 任务大量使用 `auto.press_key/press_key_down/press_key_up` 与 `auto.mouse_click/mouse_move/mouse_drag`；移动/点击为绝对坐标 1920×1080。相对鼠标用于 3D 视角（如差分宇宙/不可知域等），Routine/Daily/Power 的 MVP 主要用绝对点击/键盘。
- 页面顶端菜单/弹窗上的点击是 DOM 事件；如果页面要求 trusted 事件，需检查。安卓现网已证明 DOM 鼠标点击可行（输入层全部用 `dom`），键盘则未在安卓验证 DOM 路径。

### 2.5 剪贴板

- Python：`controller.copy(text)`（`android_cloud.py:176-190`）→ `host.setClipboard(text)`。
- 宿主（`WebCloudHost.kt:2335-2391`）：先把明文写入 Android 系统剪贴板（`ClipboardManager`），然后在官方页执行 `window.m7cloud.setClipboard(quoted)`；若在主线程调用则走同步 fallback（只调 JS）。
- 桥（`bridge.js:2585-2674`）：
  1. 去掉换行、写入内存 `clipboardBuffer`；
  2. `ensureClipboardReadHook` 覆写 `navigator.clipboard.readText`：仅当本次宿主写过缓冲时返回该文本，否则回退原实现（`2833-2906`）；这是为了让页面点击游戏内“粘贴”时通过 `navigator.clipboard.readText()` 拿到兑换码；
  3. 同时在 `document` 上派发一个带伪造 `clipboardData` 的 `paste` 事件，`getData('text/plain')` 返回清理后的文本；如果 `input.value` 等需要粘贴监听器也能收到（`2607-2650` 左右）；
  4. 若页面未读取，则通过 webpack 找官方 SDK 调 `sendClipboardString`（`2618-2635` 附近）；
  5. 最后兜底 `navigator.clipboard.writeText`。
- 返回 `method`（`clipboard_read_hook`/`paste_event`/`sdk`）和 `clipboard_not_synced` 错误。退出云游戏时桥会把 `clipboardBuffer` 清空（`stopGame` 2023-2025；宿主 `releaseAll` 不涉及它）。
- 该机制依赖页面内部 `navigator.clipboard` 的使用方式，**是 GPL 兼容但明显修改页面运行时行为**；只在兑换码输入步骤使用，且桥不回读系统剪贴板内容。

### 2.6 视口、Cookie、导航、登录判定

- **视口**：`game_1080` 用 `loadWithOverviewMode=true`（`WebCloudHost.kt:2629`），并在页面加载/窗口尺寸变化后写入 `<meta name=viewport>`（`2805-2813`，`AspectFrameLayout.onLayout` 调 `injectGameViewportOnMain`，见 `3132-3167`）。`gameViewSize` 保证最小排版宽度 200dp，避免 1920 整页被缩到最小缩放 0.1 以外；实际显示用 `view.scaleX/scaleY`（`282-298`、`3119-3172`）。窗口小于 200dp 时先按 200dp 排版再整体缩小显示。
- **Cookie**：启用 Cookie 和第三方 Cookie（`2620-2622`）；在 `onPageFinished`、切模式、确认登录、退出、销毁前 `CookieManager.flush()`（`2703`、`2793`、`2393-2395`、`2582`、`3013`）。`clearLoginData` 清 `WebStorage`、`WebViewDatabase`、全部 Cookie 并等待删除回调（`2399-2515`）。这就是“登录一次长期有效”的实现。
- **导航策略**（`WebCloudHost.kt:143-171`）：允许在 App 内加载的域名集合：
  `mihoyo.com, miyoushe.com, mihoyogift.com, mihoyocdn.com, bhsr.com, geetest.com, gtimg.com, captcha.qq.com, captcha.qcloud.com`（含子域）；其他 http(s) 链接打开外部浏览器；非 http(s)/空 URL 直接拦截。登录 SDK、验证码、客服/公告可能涉及这些域。
- **弹窗**：`setSupportMultipleWindows(true)` 且 `javaScriptCanOpenWindowsAutomatically=true`（`2635-2636`）；`onCreateWindow` 会创建一个子 WebView，在 App 内显示（`2655-2661`、`2920-3012`），子页面同样限制允许域名并接受 Cookie。移植时必须处理 ArkWeb 的 `onWindowNew`/`onWindowNewExt`，否则某些登录/帮助弹窗会打不开。
- **登录判定**（`bridge.js`）：
  - `getEntryState()` 顺序（`724-752`）：`.game-loading` → `game_loading`；`.game-player` → `game_running`；选队对话框 → `select_queue`；排队节点 → `in_queue`；登录 iframe → `login`；AID DOM + 进入按钮 → `signed_in_lobby`；AID 或进入按钮或欢迎按钮 → `lobby`；否则 `null`。
  - `isLoggedIn()`（`754-772`）：登录 iframe 可见 → false；否则 AID DOM 可见、或 Pinia `login` store 的 `loginComplete && userInfo.aid`、或播放器/加载/排队可见 → true。
  - **不读取/不返回 AID 的值**（注释 `763-765`），只判断存在性；`readPassportRect` 也不读文本，只返回 AID 元素的归一化矩形，用于报错截图遮挡（`1069-1101`）。
  - 登录成功后 Pinia 可能还需要水合；Python `_wait_initial_probe` 对 `lobby` 给 6s 宽限，并周期性复测（`android_cloud.py:910-950`）。
- **登录 UI**：用户在内置竖屏页手动输入短信/密码；登录 iframe 是跨域 iframe，宿主不接触其 DOM；轮询只读主页面。若登录要求 geetest/短信验证码，需要页面自身在 WebView 中能完成；Android 侧通过允许 geetest/captcha 域内嵌解决。

### 2.7 探测状态机、错误码与容错

#### 2.7.1 页面状态机（`entryState`）
`null → lobby → signed_in_lobby → (clickEnter) → select_queue / in_queue → game_loading → game_running`
- `player` 字段提供 `sourceTag/width/height/readyState/currentTime/frameReady/pcEventLayer/connected/started/ready/gameMenu/pointer`（`bridge.js:1014-1068`）。
- `wallet` 返回 `freeMin/paidMin/playCardActive/source`（`633-716`）。
- `queue` 返回 `queuing/waitText`（`774-804`）。
- `dialogs` 返回 `insufficientTime/paidTimeConfirm/compatibleModePrompt/disconnected/browserUnsupported/hasGuideClose`（`937-1013`）。
- `__m7NavPending` 是宿主插入的导航挂起标记，用于避免把即将卸载的旧文档误判为就绪（`WebCloudHost.kt:1312-1460` 多处）；桥的 `probe` 不读它，宿主读 `location.href` 与 `document.readyState`。

#### 2.7.2 Python 侧错误码（`module/game/cloud_errors.py:1-88`）
`WEBCLOUD_ERROR_CODES` 集合（`cloud_errors.py:26-48`）：
- 复用云端错误：`cloud_time_exhausted`、`cloud_paid_time_disabled`、`cloud_time_unreadable`、`cloud_queue_timeout`、`cloud_mobile_data_disabled`；
- WebView 专属：`webview_version_low`、`webview_unsupported`、`webview_not_logged_in`、`webview_page_not_ready`、`webview_no_frame`、`webview_frame_failed`、`webview_input_unresponsive`、`webview_disconnected`、`webview_compatible_mode_required`、`webview_render_failed`、`webview_render_gone`、`webview_bridge_mismatch`、`webview_pause_timeout`。
默认中文用户文案见 `_DEFAULT_WEBCLOUD_MESSAGES`（`50-67`）；Kotlin UI 根据 `errorCode` 映射到 `error_webview_*_advice` 等资源。

#### 2.7.3 宿主/桥内部错误码（非全部对用户暴露）
- 宿主通用：`invalid_argument`、`invalid_thread`、`webview_timeout`、`webview_call_cancelled`、`webview_error`、`webview_render_gone`、`webview_page_not_ready`、`webview_timeout`、`webview_frame_failed`。
- 桥：`invalid_argument`、`game_menu_open`、`cursor_not_locked`、`clipboard_not_synced`、`webview_input_unresponsive`、`webview_bridge_mismatch`、`webview_disconnected`、`webview_no_frame`、`webview_frame_failed`。
- 启动：`keyguard_locked`、`cloud_mobile_data_disabled`、`webview_version_low`、`webview_unsupported`、`foreground_start`、`game_not_installed`（ADB 模式）、`game_client_other`（ADB 模式）。
- 取帧类错误码在 Python 侧有明确分类（`android_cloud.py:29-62`）。

#### 2.7.4 重试/降级策略
- 页面未就绪/超时：`ensurePageReady` 最多 3 次（`_ensure_page_max_retries=2` + 首次），失败抛 `webview_page_not_ready`（`android_cloud.py:800-844`、`64-84`）。
- 断线：开局阶段最多重连 1 次；运行中首帧/取帧失败最多重连 1 次；连续失败由 `_WEBCLOUD_LOOP_MAX_CONSECUTIVE_FAILURES=3` 止损（`android_task.py:114`、`840-865`）。
- 兼容模式：`cloud_game_compatible_mode` 默认开启；页面出现兼容提示/渲染失败时，若未开启抛 `webview_compatible_mode_required`，开启后重载一次再评估（`android_cloud.py:864-909`）。
- 渲染进程崩溃：Android `onRenderProcessGone` → `webview_render_gone`；`TaskController.onWebRenderProcessGone` 中止本轮（`TaskController.kt:971-979`、`2751-2765`）；下一次开始会重建 WebView。
- 页面黑帧：整屏抓帧若全黑且已进入游戏，低频触发一次中断探测，捕捉顶号/断线（`android_cloud.py:540-553`、`1000-1006`）。

### 2.8 能力检测的内容与门槛

- 最低系统 WebView：Chromium 82（`WebCloudHost.DEFAULT_MIN_WEBVIEW_VERSION`，`3180`），且必须支持 `WEB_MESSAGE_LISTENER`（否则 `UNSUPPORTED`，`WebViewCapability.kt:166-212`）。
- 真实能力页（`capability_check.html`）检查：
  - `CanvasRenderingContext2D`、`getImageData` 读回指定像素、JPEG dataURL；
  - `RTCPeerConnection`、`addTransceiver`、SDP 中是否含 `H264/90000`（H265 也记录）、`WebSocket`、`MediaStreamTrack`、WebRTC DataChannel 回环（`33-246`）；
  - `VideoDecoder` / `EncodedStreams`（可选能力字段）；
  - 结果带 UA 供宿主解析真实 Chromium 版本（`236-299`）。
- Android 版本要求来自文档：系统 WebView 或 Chrome ≥82（`assets/docs/Android.md:56`）。
- 注意：**能力页的 H264/DataChannel 检查是云端串流能否工作的关键**；ArkWeb 必须验证同样的能力，而不能只看 Chromium 版本号。当前本机 `ohos-sdk-ets` 只暴露 Web/ArkWeb 通用 API，未包含 Core Vision Kit 等 HMS 能力声明，需在目标设备上实测。

---

## 3. Python ↔ Kotlin 合同

### 3.1 入口函数与参数

**`android_task.run()`**（`android_task.py:1415-1424`）：

```python
def run(workdir, token, sdk, version, model, is_emulator, task, settings,
        panel_off, mute_game, language, bridge,
        frames_dir=None, run_mode="ADB", web_host=None) -> str
```

- Kotlin 云游戏调用点（`TaskController.kt:1688-1693`）：
  `run(workspace.path, token, Build.VERSION.SDK_INT, Build.VERSION.RELEASE, Build.MODEL, "x86_64" in SUPPORTED_ABIS, taskName, settingsJson, panelOff, muteGame, language, this, framesDir.path, "WEBVIEW_CLOUD", webHost)`
  共 14 个位置参数。
- ADB 模式为 13 个参数（无 run_mode/web_host，`1694-1699`）。
- `this` 是 `TaskRun`（`@JvmOverloads`/普通方法均可被 Chaquopy 调用），`web_host` 是 `WebCloudHost` 实例。
- `settings` 是 `TaskConfig.toSettings(catalog)` 的 JSON（`TaskController.kt:1686-1688`）；Python 要求键集合精确匹配（`android_task.py:166-181`）。
- 返回值是 Kotlin 侧的结果字符串（`success`/`stopped`/`task_failed`/`unsupported_task`/错误码/`runtime_error`），Kotlin 再结合 `forcedErrorCode`、`cancelled`、清理确认情况得到最终展示结果（`TaskController.kt:200-206`）。

### 3.2 Python → Kotlin（bridge 回调）

`bridge` 是 `TaskRun` 的 `PyObject`。云游戏路径实际调用的方法（`android_task.py` 中计数；`grep` 结果）：

| 方法 | 签名（Python 调用） | 作用 | Kotlin 实现 |
|---|---|---|---|
| `isCancelled()` | → bool | 用户停止/宿主中止 | `TaskController.kt:1752` |
| `isPaused()` | → bool | 暂停状态（`android_cloud.py` 检查） | `1754` |
| `registerPauseController(controller, verifier)` | PyObject, PyObject? | 注册内存暂停控制器 + 恢复前校验回调 | `1756-1761` |
| `onPauseStateChanged(name)` | str | 暂停状态回执（pausing/paused/running/stopping） | `1763-1766` |
| `ocrStarting()` / `ocrReady(ms)` | — / int | OCR 初始化阶段与耗时（用于进度/统计） | `1807-1812` |
| `webPageReady()` | — | Python 已进入页面准备阶段（从 PREPARING → WAITING_FOR_GAME） | `1768-1782` |
| `webLoginChanged(name)` | `LOGGED_IN`/`LOGGED_OUT` | 页面登录态变化 | `1784-1788` |
| `webExitConfirmed()` | — | 已确认退出串流，避免宿主重复轮询 | `1790-1793` |
| `log(timeMs, level, category, message, heading)` | int,str,str,str,bool | 任务日志（含 UID 脱敏） | `1814-1818` |
| `reportStep(name, state, detail)` | str,str,str? | 步骤 started/succeeded/failed | `1829-1832` |
| `reportSummary(text)` | str | 本轮摘要 | `1825-1827` |
| `reportProgress(json)` | str | 体力计划/时间戳等进度，同步写 SharedPreferences | `1834-1860` |
| `cloudState(stage, progress?)` | "lobby"/"queue"/"game" 等 | 首页云游戏阶段/排队进度 | `1982-1999` |
| `gameReady(elapsedMs)` | int | 首帧就绪 | `2028-2048` |
| `cleaning()` | — | 开始收尾 | `2053-2067` |
| `wasInBackgroundRecently()` | bool | 识别后台冻结（ADB 会话也使用；云模式中 `_AppSession` 会调用） | `1796-1800` |
| `openDevice()`、`deviceDisconnected()`、`audioRecoveryPending`、`previewReady`、`displayReady`、`gameEvent`、`panelChanged`、`startupInputUnresponsive`、`startupDisplayDegraded`、`gameExitDetails` | — | ADB 模式为主；云模式基本不走 | `1862-2051` 等 |

> 说明：`bridge` 的方法通过 Chaquopy `PyObject.callAttr` 反向调用；`notifyPythonPause/Resume/Stop` 由 Kotlin 控制线程调用 Python 的 `pause_ctl.request_pause/resume/stop`（`TaskController.kt:1706-1719`）。`verify_or_reconnect_after_resume` 也是 Python 传给 Kotlin 的 `PyObject`，在 `resumeTask` 中同步调用（`TaskController.kt:1721-1749`、`android_cloud.py:1351`）。

### 3.3 Python → Kotlin 宿主（`WebCloudHost` 的 13+ 接口）

`AndroidWebCloudController` 只直接调用以下方法（`module/game/android_cloud.py`）：

| 宿主方法（Kotlin 行） | Python 调用点 | 语义 |
|---|---|---|
| `getHostState()`（`1285-1311`） | `android_cloud.py:292-294` | 原生侧状态：attached/visible/url/renderAlive/bridgeReady/bridgeVersion/webviewProvider/webviewVersion/networkType/viewportMode/paused；不执行 JS |
| `ensurePageReady(url, mode, timeoutMs)`（`1312-1460`） | `android_cloud.py:800-844` | 按模式和 URL 加载并等 bridge 就绪 |
| `setViewportMode(mode)`（`1462-1487`） | `android_cloud.py:1084-1092`（重连时） | 模式切换 + 显式加载 |
| `probePage(timeoutMs)`（`1489-1528`） | `android_cloud.py:306-348` | 调用 `window.m7cloud.probe()` 并校验官方页 |
| `evalScript(expression, timeoutMs)`（`1529-1561`） | `android_cloud.py:350-382` | 仅官方页执行 JS；包装为 `{ok,value}` |
| `captureFrame(...)`（`1565-1635`） | `android_cloud.py:489-571` | 抓帧（见 §2.3） |
| `sendKey(...)`（`1815-1946`） | `webcloud_input.py:397-515` | 键盘（native/dom） |
| `sendMouse(...)`（`1947-2129`） | `webcloud_input.py:226-357` | 鼠标（dom/touch） |
| `sendRelativeMove(dx,dy,...)`（`2133-2168`） | `webcloud_input.py:361-386` | 相对鼠标 |
| `releaseAllInputs()`（`2169-2185`） | `android_cloud.py:1432`、`webcloud_input.py:516-527` | 立即释放全部输入 |
| `exitCloudGame(timeoutMs)`（`2187-2320`） | `android_cloud.py:1461` | 退出排队/停止游戏/保底 `about:blank` |
| `setClipboard(text)`（`2335-2391`） | `android_cloud.py:176-190` | 同步剪贴板到页面 |
| `flushCookies()`（`2393-2395`） | Kotlin 的 `TaskController` / UI 路径（登录确认、注销、切模式）；Python 不依赖它 | 持久化 Cookie |
| `clearLoginData()`（`2399-2515`） | UI 注销路径（Kotlin 调，不是 Python） | 清全部登录数据并销毁 WebView |

其他宿主能力（`attachTo/detachFrom/detachActivity`、`setPaused`、`getNetworkType`、`checkWebViewCapability`、`setWebViewDebugging` 等）由 `TaskController`/UI 调用，不在 Python 合同内。

### 3.4 线程、暂停、取消、恢复校验

- **Python 线程**：`worker` 单线程；所有 `host.*` 调用是阻塞调用，最长由具体 timeout 决定（probe 4s、capture 4s、ensure 30s、exit 8s、sendKey hold+3s、sendMouse drag+3s 等）。
- **宿主线程**：WebCloudHost 的每个方法把实际操作 `post` 到主线程，然后用 `CompletableFuture` 等；`awaitFuture` 以 150ms 分片轮询，以便及时响应取消/停止（`WebCloudHost.kt:3048-3117`、`3187` `POLL_SLICE_MS`）。`generation` 在切模式/销毁/释放输入时递增；旧 generation 的调用返回 `webview_call_cancelled`。
- **暂停链路**：
  1. UI/生命周期触发 `pauseWebTask(reason)`（`TaskController.kt:927-963`）：`run.paused=true`，`webHost.setPaused(true)`（主线程立即释放原生/DOM 输入并 `failAll` 挂起帧），`run.notifyPythonPause()`。
  2. Python 的 `pause_ctl.checkpoint()` 阻塞（`android_cloud.py:219-236`、`utils/pause.py:304-331`）；输入后端也被登记并在暂停时释放（`utils/pause.py:206-213`）。
  3. 继续：`resumeTask()` 检查锁屏/前台，调 `verify_or_reconnect_after_resume()`（`android_cloud.py:1351-1430`）；成功则 `run.paused=false`、`webHost.setPaused(false)`、`notifyPythonResume()`（`TaskController.kt:799-873`）。
  4. 暂停超过 3 分钟：`pauseAutoStop` 以 `webview_pause_timeout` 中止（`TaskController.kt:965-969`）。
- **停止链路**：`stop()` 设置 `cancelled`，尽快释放输入、通知 Python 停止，60s 强杀保底（`TaskController.kt:1095-1114`）；Python 的 `pause_ctl` 停止会让 `checkpoint` 抛 `RunStopRequested`。`limits` 设计上假设 Python 不能安全地从别的线程强行终止，因此超时只能杀进程。
- **恢复后重连校验**：`verify_or_reconnect_after_resume` 会检查移动数据、宿主 `paused` 状态、页面 `probe`；若仍在游戏中且串流健康，会额外抓一帧并确认非全黑（`android_cloud.py:1351-1430`），失败返回与 Kotlin 对齐的错误码字符串（`webview_disconnected` 等），由 `TaskController.verifyOrReconnectAfterResume` 识别字符串包含关系（`TaskController.kt:1721-1749`）。
- **移植含义**：暂停/恢复是“协作式”的，不允许在宿主侧单方面杀死 Python 线程。ArkTS/Python 嵌入方案必须实现同样的内存暂停控制器（或至少保留 `pause_ctl` 接口），并让宿主能在暂停时同步释放所有输入。若走 C1（Python 在 PC），暂停逻辑必须由 PC 端 Python 控制，设备端输入需可被远程释放；这增加了协调复杂度。

### 3.5 原始帧传输、OCR 引擎与内存

- **帧路径**：WebView renderer `canvas.getImageData` → WebMessage ArrayBuffer（Android）→ Kotlin `ByteArray` → Chaquopy `bytes` → Python `PIL`。`WebFrameResult` 注释明确“零 Base64 往返”（`WebCloudHost.kt:70-72`）；JPEG dataURL 是降级路径。
- **内存**：1920×1080 RGBA = 8,294,400 bytes/帧；JPEG 整屏约 90–100KB（工作区 CDP 证据的 1920×1080 合成画面约 89KB base64；见 §6.5）。Python `Image.frombuffer` 需要一份连续 RGBA；`.convert("RGB")` 再分配一份；模板匹配/OCR 的 numpy 数组再分配；多线程识别时有并发内存峰值（`screen.py` 用 `psutil` 可用内存决定并发度，`screen.py:300-312`）。安卓侧用 NCNN 线程数上限 4，按 CPU 拓扑选择（`ncnn_engine.py:69-120`、`android_task.py:192-196`），就是为了大核利用和避免与游戏争抢。HarmonyOS 上需重新测量内存/CPU，尤其平板/PC 上 OpenCV 和 OCR 的线程数。
- **OCR 引擎**（`module/ocr/ocr.py` 1,121 行 + `ncnn_engine.py` 544 行）：
  - Android 优先用打包的 NCNN PP-OCRv4 模型（`ch_PP-OCRv4_det_infer.ncnn.*`/`rec`，`Android/app/src/main/ocr-models/`，约 15MB），字典来自 RapidOCR 包；
  - NCNN 初始化失败或首启崩溃 → RapidOCR ONNX（`ch_PP-OCRv4_det_infer.onnx`、`rec`、`cls`，约 16MB，随 RapidOCR 包）回退；`force_onnx` 路径 `ocr.instance_ocr`（`ocr.py:686-800`）；
  - 模型 SHA-256 校验（`android_task.py:15-28`、`184-246`）；
  - OCR 初始化由 Python 上报 `ocrStarting/ocrReady`，耗时进入运行统计（`android_task.py:249-273`）。
  - NCNN/ONNX 的推理 worker、内存、线程、初始化异常/首启崩溃探测（`NcnnProbeGuard`，`ncnn_engine.py:170-...`）是安卓稳定性设计，HarmonyOS 需要类似保护。
- **日志**（`android_task.py:276-444`）：
  - `_TaskLog` 捕获 Python logging，经 `utils.privacy.scrub_text` 去除 UID/敏感文本后调用 `bridge.log(time, level, category, message, heading)`；
  - DEBUG 消息先攒批（32 条/2 秒）再发 `bridge.log(..., "DEBUG", ...)`；
  - ERROR 时保留最多 3 张错误帧；收尾时用 OCR 找敏感位置，遮挡 UID/通行证后保存为 PNG，进反馈包（`keep_frame` 与 `save_frames`）；
  - 登录/验证码画面会被识别并跳过，不采集（`_is_login_caption`、`is_sensitive_login_screen`）；
  - Kotlin 侧再把日志写 `last-run.log`/RunRecord，并按同一套 UID 规则再查一遍（`Feedback.kt:27`）。
  - Kotlin 还负责屏幕截图/错误帧存储、反馈包、匿名 telemetry（可关闭）；云游戏端口不需要复刻全部，但“日志脱敏 + 不采集登录页”应保留。

---

## 4. 平台相关 vs 共享代码清单

### 4.1 LOC 与复用判断

| 部分 | 位置 | 规模（事实） | 云游戏模式是否使用 | 移植复用度 |
|---|---|---|---:|---|
| Android UI/状态/宿主 | `Android/app/src/main/kotlin/**` | 26.3k 行 / 81 文件 | 是 | 设计参考，需重写 |
| Android 测试 | `Android/app/src/test/**` 等 | 10.0k 行 | 是（回归网） | 用例/协议可移植 |
| 页面桥 | `Android/app/src/main/assets/webcloud/bridge.js` | 2.9k 行 | 是 | 高（改传输/输入） |
| 能力检测页 | `Android/app/src/main/assets/webcloud/capability_check.html` | 310 行 | 是 | 高 |
| Android Python 入口 | `Android/app/src/main/python/android_task.py` | 1.7k 行 | 是 | 高（改桥） |
| Android 云控制器/输入 | `module/game/android_cloud.py` + `module/automation/webcloud_input.py` + `module/game/cloud_errors.py` | 1.49k + 0.53k + 88 行 | 是 | 高（宿主接口不变即可复用） |
| 打包进 APK 的共享 Python | `project.zip`（`build.gradle:125-200`） | **55,353 行 / 173 个 .py**（含资源共 709 文件） | 是 | 高 |
| 全部共享 Python | `module` + `tasks` + `utils` | 94,398 行 | 否（只打包子集） | — |
| 桌面云（Selenium） | `module/game/cloud.py` | 2.5k 行 | 否 | 不适合直接复用；其 CDP/页面脚本思路可参考 |
| macOS 云（WKWebView 宿主） | `module/game/cloud_webkit.py` + Swift 宿主 + `webkit_bridge.js` + `webkit_input.py` | 1.8k + 1.3k(Swift) + 1.8k + 0.5k | 否（但证明了“原生 WebView 宿主 + 外部 Python”架构） | **高**（A/C 的最佳蓝本） |
| 桌面 GUI | `app/**` + `main.py`/`app.py` | 44.3k + 1.6k | 否 | 否 |
| ADB 设备服务 | `Android/device-service/**` | 14.7k Java | 否 | 不需要 |
| 测试 | `tests/test_tasks/test_webcloud_bridge.py` 等 5 个文件 + Kotlin 3 个测试类 | 约 8.4k Python + 1.2k Kotlin | 是 | 高，作为移植验收基线 |

> 打包子集不是“云游戏专用”：它同时包含 ADB 模式（`tasks/touch` 3.0k 行、`assets/touch_720`）以及云模式不需要的周常（`tasks/weekly` 18.9k 行，其中 `currency_wars.py` 7.4k 行、`currency_wars_strategy.py` 2.8k）。**仅做“登录+开始+Routine/Daily/Power”MVP 时，可裁剪掉 `tasks/touch`、大部分 weekly、`assets/touch_720`、`assets/model/{divergent,skip}.onnx`、ADB 控制器等**；这能显著减小安装包和移植面（裁剪的具体 LOC 需要单独盘，估计可降到约 25–35k 行 Python）。

### 4.2 共享 Python 的桌面依赖审计

**版本事实**：
- 桌面 requirements（`requirements.txt:1-44`）包含 `PySide6`、`PySide6-Fluent-Widgets`、`pyautogui`、`mss`、`pygetwindow`/`pywin32`（win32 条件）、`selenium`、`keyboard`、`playsound3`、`openvino`、`onnxruntime-directml`（win32）等；
- Android requirements（`Android/app/requirements.txt:1-13`）只有 12 个包：`rapidocr`、`ruamel.yaml`、`numpy`、`opencv-python`、`Pillow`、`pyclipper`、`Shapely`、`PyYAML`、`onnxruntime`、`ncnn`、`requests`、`psutil`；
- Android 使用 Chaquopy 3.14，并用自备 `native-wheels.txt` + `prepare_wheels.py` 下载 `cp314-android_24_{arm64_v8a,x86_64}` 的 numpy/opencv/Pillow/pyclipper/psutil/PyYAML/Shapely/onnxruntime/ncnn 及若干 flet 提供的 `.so` 依赖（`Android/app/native-wheels.txt:1-35`、`prepare_wheels.py:1-103`、`build.gradle:69-80`）。

**按模块判断**（`sys.platform == "android"` 与打包排除规则共同决定）：

| 模块/目录 | 云游戏需要的部分 | 桌面专属依赖 | 判断 |
|---|---|---|---|
| `module/automation` | `automation.py`、`input_base.py`、`adb_input.py`、`webcloud_input.py`、`background_input.py`、`scroll_banner.py`、`screenshot.py`（部分） | `windows_input.py`（ctypes + 构造时 win32）、`debug_overlay.py`（函数内 win32）、`scroll_banner.py`（函数内 win32）、`screenshot.py`（函数内 pyautogui/mss/win32）；`local_input.py` 顶层 pyautogui，`launcher_automation.py` cv2，`cdp_input.py`、`playcover_input.py` 被排除 | **云模式可复用**；Windows 依赖都在类/方法内或未走的分支；`screenshot.py` 顶层 import `WindowsInputApi` 是潜在可移植性债务（见下） |
| `module/ocr` | `ocr.py`、`ncnn_engine.py` | 无 PySide/自动化库；依赖 PIL、numpy、cv2、rapidocr、onnxruntime/ncnn、psutil（内存判断）、platform/subprocess（硬件探测） | **可复用**，前提是原生推理依赖可得；`_disable_kleidiai_for_rapidocr` 等桌面补丁可保留但需验证 |
| `module/game` | `base.py`、`android_cloud.py`、`cloud_errors.py`、`adb*.py`、`game_clients.py` | `cloud.py`（selenium）、`cloud_webkit.py`（macOS 宿主）、`local.py`/`playcover.py`（桌面/越狱）、`browser_mirror.py`（下载 Chrome）；`base.py` 顶层 `ctypes` + `utils.dpi`（Windows API，失败时静默） | **云模式可复用**；`android_cloud.py` 和 `cloud_errors.py` 已是平台抽象层；`cloud.py`/`cloud_webkit.py` 不打包 |
| `tasks/base`、`power`、`daily`、`reward`、`activity`、`challenge`、`weekly` 子集 | 见 §1.4 | 打包子集内未发现顶层 PySide6/selenium/pyautogui/mss/win32；Windows 调用均在函数内或未走的工具任务中 | **可复用**；`tasks/touch` 是 ADB 触屏专用，云模式不用；`tasks/game`、`tasks/tool`、`tasks/character_export` 等桌面专属不打包（除部分 `tasks/weekly/*_ui.py` 外） |
| `utils` 子集 | `pause.py`、`paths.py`、`privacy.py`、`logger/*`、`image_utils.py`、`dpi.py` 等 | `dpi.py` 仅 Windows API 探测（失败静默）；`desktop_twin.py`、`windows_toast.py` 等不打包 | **可复用**；`paths.py` 含 Android 布局分支，需要为 HarmonyOS 增加新 layout 或复用现有布局 |
| `module/config`、`localization`、`overview`、`accounts`（非 runtime） | 云模式配置、`pc_1080` profile、进度/计划、i18n | `module/localization` 顶层可能 import `polib`/`opencc`：`polib` 仅编译期、`opencc` 用于转换；Android 打包已带编译后的 `.mo`，需按 HarmonyOS 打包流程确认哪些在运行时未使用（`module/localization/__init__.py` 中 `opencc` 是运行时可选） | **基本可复用**；要确保 `assets/locales/*.mo` 与 `assets/config` 一同打包 |
| `module/notification` | 云模式固定 `notification_enable=False`，基本不走网络通知 | `matrix.py` 延迟 import `nio`；其余仅 requests/PIL | 可复用/可裁剪 |
| `utils/privacy.py` | 日志/帧脱敏 | 无桌面专属 | 可复用 |

**关键测试约束**（证明上述结论不是纸面推断）：
- `tests/test_tasks/test_android_package.py:209-213`：冷启动导入云模式后断言 `module.game.cloud`、`selenium`、`psutil` 未被导入；
- 同文件 417-441：断言 `module.game.cloud`、`module.accounts.runtime`、`utils.desktop_twin`、`selenium`、`win32gui/win32api/win32con`、`pyautogui`、`mss`、`pygetwindow`、`tasks.weekly.universe`、`tasks.daily.fight` 都不在 `sys.modules`；
- 同文件还执行了“打包目录冷启动”的完整导入，覆盖 Routine/DAILY/POWER/REDEEM 的任务初始化；
- `tests/test_tasks/test_android_webcloud_backend.py` 有 38 个测试，覆盖断线/重连、首帧、暂停扣时、队列/付费、钱包、帧解码、输入失败阈值等；
- `tests/test_tasks/test_webcloud_bridge.py` 有 21 个测试，包含 ES2018 语法守卫、`documentStart` 注入、`probe`、点击/队列/弹窗/剪贴板、`captureFrame`、`applyStreamSettings` 等；
- Kotlin 侧 `WebCloudHostTest`（17）、`WebViewCapabilityTest`（6）、`WebCloudUiTest`（15）覆盖帧通道匹配/超时/代际、版本/缓存、登录与模式状态。

**移植时的真实债务**（不要误以为“包一层就能跑”）：
1. `module/automation/screenshot.py:5` 顶层 `from .windows_input import WindowsInputApi`，而 `windows_input.py:3` 顶层 `from ctypes import wintypes`。在本机 HarmonyOS/musl Python 3.14 上 `ctypes.wintypes` 能 import（本分析实际验证），但 OHOS App 内嵌 Python 的构建可能不同；建议把该 import 移到需要的方法内，避免任何平台歧义。
2. `module/ocr` 依赖的 `onnxruntime`、`ncnn`、`pyclipper` 是 C++/原生扩展；Android 版本通过 `native-wheels.txt` 的 flet 轮子获得。HarmonyOS 必须解决等价物（见 §5/§6）。
3. `module/screen/screen.py` 在 `get_current_screen` 里用 `psutil.virtual_memory()` 决定线程并发（`screen.py:300-312`），`psutil` 需可用；本机 OHOS 有 psutil 3.14（工作区 POC），但 App 沙箱内 `/proc` 可见性需验证。
4. `utils/paths.py` 有 Android 布局识别；HarmonyOS 应用沙箱路径不同，需增加 layout 或通过环境变量/参数指定工作目录（Android 通过 `android_task.run(workdir=...)` 传入并 `os.chdir`）。
5. `module/localization` 需要编译后的 `.mo`；Android 在构建期用宿主 Python 跑 `tools.i18n compile`（`build.gradle:97-109`）；HarmonyOS 构建链需复刻，否则汉化/日文/韩文会退化为 key 或英文。
6. 第三方模型/资源打包：Android 通过 stage zip 精确列举；HarmonyOS 若整包复制 `assets/` 会包含不需要的 touch/更新/截图资源，体积增大；若只复制云模式所需，需维护一份文件清单（与 Android 的 stage 规则同步）。

---

## 5. Python 运行时、原生依赖与浏览器/OCR 备选

### 5.1 运行时与依赖（安卓事实）

| 项 | 安卓实现 |
|---|---|
| Python | Chaquopy 17.2.0，Python 3.14（`Android/app/build.gradle:69-80`） |
| 运行时位置 | `project.zip` 解压到 `filesDir/project`；`Python.start(AndroidPlatform(context))`（`TaskController.kt:2089-2112`） |
| 原生轮子 | `native-wheels.txt`：numpy/opencv-python/Pillow/pyclipper/psutil/PyYAML/Shapely/onnxruntime/ncnn 及 flet `libcpp/libgeos/libyaml/libjpeg/libfreetype/libwebp/libtiff` 等；`prepare_wheels.py` 把 `.so` 重排到 Chaquopy 期望路径 |
| 运行时其余 | rapidocr（含 PP-OCRv4 ONNX 模型）、ruamel.yaml、requests、WebSocket 等 |
| OCR 模型 | APK 内置 NCNN det/rec（4.4MB + 10MB）+ RapidOCR 包内 ONNX det/rec/cls（约 4.7MB + 10.9MB + 0.6MB）与字典；SHA-256 校验（`android_task.py:15-28`） |
| 资源 | 图片 8.4MB、配置 2.7MB、YOLO 模型 14MB（divergent/skip）、NCNN OCR 15MB、locales 2.7MB；APK 约 150MB（`assets/docs/Android.md:69` 提到安装包约 150MB） |
| OCR 引擎 | NCNN CPU 优先，异常回退 ORT；线程数按 CPU 拓扑上限 4（`ncnn_engine.py:69-120`） |
| 模板匹配 | OpenCV `matchTemplate`（`utils/image_utils.py`）；`pc_1080` 需要 1920×1080 整屏图；`assets/config/screens.json` 58 个界面定义，`assets/images/**` 模板；运行分辨率固定 1920×1080 |

### 5.2 哪些任务需要 OCR，哪些是纯模板匹配

**结论：所有云游戏任务都需要 OCR；不存在仅靠模板匹配就能完成的云游戏任务。**

- **界面识别**：`pc_1080` 的 58 个 `screens.json` 定义全部用 `image_path` 做模板匹配；`text_fallback` 只在 `touch_720` 的 6 个定义里出现（`assets/config/screens.json`、`assets/touch_720/screens.json`、`module/screen/screen.py:512-535`）。这部分确实“纯模板”。
- **任务逻辑**：`auto.find_element/click_element(..., 'text')` 内部走 OCR；`tasks/power` 的“选择副本/支援角色/编队/开始挑战”、`tasks/daily/buildtarget` 的“培养目标/进入/传送”、`tasks/daily/redemption` 的“兑换成功/失败”、`tasks/reward/*` 的“领取”等全是文本模式。代码中文本模式出现次数（所有阶段文件合计，含未走的函数）：`tasks/power` 59 次、`tasks/daily` 30 次、`tasks/reward` 13 次、`tasks/challenge` 101 次、`tasks/weekly` 72 次、`tasks/activity` 3 次；直接 `ocr.recognize_*` 调用在 power 7、weekly 12、reward/activity 各 1-2 次。**即使只做 Routine/Daily/Power，OCR 也是硬需求。**
- **数值读取**：`tasks/power/readout.py` 用 OCR 读沉浸器库存；`tasks/power/power.py` 读当前开拓力；`tasks/power/supplement.py` 读补充资源库存；`tasks/power/instance.py` 读历战余响奖励次数等。验算失败会按 0 或报错处理（`readout.py:9-31`、`power.py:392`）。
- **OCR 需要保留的信息**：不仅是文字，还有检测框/坐标/置信度，`auto.find_element` 要把 OCR 框映射回 1920×1080 并用于点击（`module/automation/automation.py` 的 text 搜索逻辑）；只返回整段文字的 OCR 替代品不足以支撑这些任务，除非重写点击逻辑。
- **OCR 语言**：任务要求游戏语言强制为 `zh-CN`（`android_cloud.py:704-766` 的 `applyStreamSettings`）；PP-OCRv4 中文模型同时识别英文/数字。若用户游戏语言非中文，当前流程会强制改为中文（会改游戏内语言设置）——移植时需保留该行为或让 OCR 支持多语言。
- **其他模型**：`assets/model/divergent.onnx`（4.7MB）与 `skip.onnx`（9.2MB） 用于差分宇宙/跳过检测，`module/automation/automation.py:723-744` 直接 import onnxruntime；Routine/Daily/Power 不需要 YOLO，但仍需要 OCR 的 onnxruntime/ncnn。
- **模板匹配**：仍然大量使用（`assets/images` 8.4MB；`auto.find_element('image')` 等）；OpenCV 必需。云模式使用 `pc_1080`，固定 1920×1080；因此图像资源/匹配阈值必须与桌面版一致（Android 正是这样做）。

### 5.3 浏览器/CDP 备选

| 方案 | 现状（事实） | 对 HarmonyOS 的可借鉴性 |
|---|---|---|
| Android System WebView + AndroidX WebKit | 最低 82，`WEB_MESSAGE_LISTENER` / ArrayBuffer / document-start 能力检测（`WebCloudHost.kt`、`WebViewCapability.kt`） | 不能直接跑 APK；`bridge.js` 和 Python 控制器可复用 |
| 桌面 Selenium + Chrome/Edge/Chromium | `module/game/cloud.py` 使用 Selenium 启动/连接自带 Chrome for Testing 140.0.7339.207（`cloud.py:92-93`、141-397、484-...）；通过 CDP `Input.dispatch*`、`Page.captureScreenshot` 和 `Runtime.evaluate` 驱动；`assets/cloud/webkit_bridge.js` 不用于此路径？桌面用 `module/automation/cdp_input.py` 直接 CDP | 需要 Chrome 二进制 + chromedriver；HarmonyOS 未见可用；`cdp_input.py` 的“CDP + 页面桥”输入模式可复用 |
| macOS WKWebView 宿主 | 原生 Swift 宿主监听 127.0.0.1 的 HTTP 控制端口，`/eval`、`/capture`、`/probe`、`/navigate`、`/clipboard`、`/cookies` 等；Python `cloud_webkit.py` 通过 HTTP 驱动；`webkit_bridge.js` 提供 SDK 键盘、WebGL 抓帧、可见性伪造等（`tools/macos/webview_host/main.swift:1020-1110`、`cloud_webkit.py:618-...`、`webkit_bridge.js`） | **最直接的架构蓝本**：HarmonyOS 可以做成“ArkWeb 宿主进程/模块 + HTTP 控制”或“宿主 API 直连”；其 SDK 键盘/IME、WebGL 抓帧、可见性伪造都是安卓 bridge 的补充 |
| HarmonyOS `htbrowser`（海泰浏览器） | 工作区设备证据：2.0.28 / Chromium 132，暴露 `127.0.0.1:9222` CDP；能加载官方页、登录 iframe、用 CDP 进行可信点击/截图/eval；但这是浏览器调试特性、不是正式 API；未安装所需 browser-relay 扩展；inactive tab 会停 rAF/定时器，截图挂起（`analysis/device-poc.md`） | 适合做 POC/验证 harness，不适合作为产品宿主；CDP 输入/截图路径证明“Python + 浏览器”可行 |
| HarmonyOS ArkWeb | 本机 API 26 / ArkWeb 7.0.0.117（Chromium 144，工作区证据）；SDK 暴露 `Web`/`WebviewController`、`javaScriptProxy`、`runJavaScriptOnDocumentStart`、`WebMessagePort`（含 ArrayBuffer）、`WebCookieManager`、`onRenderExited`、`onWindowNew`、`onInterceptRequest`、`setWebDebuggingAccess` 等（SDK `component/web.d.ts`、`api/@ohos.web.webview.d.ts`）；工作区探针已注入原版 Android `bridge.js`、`probe()` 返回 login、8.29MB ArrayBuffer 约 100ms、`canvas.drawImage(video)` 可用 | **推荐的产品宿主**（A/C 的“WebView 端”）；仍需补全生产级宿主协议、登录后游戏阶段验证 |
| 系统 OCR（Core Vision Kit / HMS） | 本机 `ohos-sdk-ets` 的 kits 列表只有 47 个，含 `MindSporeLiteKit`，**没有 Core Vision Kit**；是否为 HMS 专有/需额外 SDK 需确认。Core Vision Kit 的文本识别若可用，可作为替代 OCR，但需验证中文游戏字体/坐标/置信度 | 选项 B/E；当前本地 SDK 不能直接依赖，需先确认许可/可用性 |

**CDP 作为输入通道的意义**：安卓 bridge 靠“页面 DOM 事件 + 原生键盘”驱动；`cdp_input.py` 证明用 CDP `Input.dispatchKeyEvent/MouseEvent` 可以产生可信事件，且 `cloud.py` 的 `Page.captureScreenshot`/`Runtime.evaluate` 可完成帧/状态读取。对 HarmonyOS，如果 ArkWeb 内无法产生可信键盘事件，可以考虑通过 ArkWeb 的调试端口/CDP（`setWebDebuggingAccess`）注入，但这属于调试接口，产品化安全性和稳定性需论证。

### 5.4 HarmonyOS 上的 Python/原生依赖现状（工作区证据，非本分析运行）

- **主机环境**：`uname` 为 HarmonyOS 7 / HongMeng Kernel 1.13 / aarch64；本机 Python 3.14.10 的 SOABI 是 `cpython-314-aarch64-linux-musl`（musl，不是 glibc）。因此标准 manylinux 轮子不可直接用，需要 OHOS/musl 轮子。
- **OpenHarmony PC 开发者 PyPI 索引**（`poc/runtime/evidence/ohos-index-install.txt`、`index/`）：有 `cp314-ohos_aarch64` 的 numpy（2.5.5）、Pillow（13.0.0）、opencv-python（4.14.0.94）、psutil、Shapely、PyYAML、ruamel.yaml、requests 等；`ncnn`、`onnxruntime`、`pyclipper` 在索引中只有 **cp312**（`index/ncnn.html`、`onnxruntime.html`、`pyclipper.html`）。`rapidocr` 是纯 Python，可装但依赖这些原生包。**在 Python 3.14 下直接用该索引无法得到完整 OCR 依赖。**
- **上游 PyPI 的 musllinux 轮子**：工作区 POC 又尝试了上游 PyPI，安装了 `ncnn 1.0.20261020` 的 cp314 musllinux 轮子，以及 numpy/Pillow/Shapely/psutil/PyYAML/ruamel.yaml/requests（`pypi-musl-install.txt`）；`ohos-site` 中此前下载的 OHOS 轮子与主机的 musl Python ABI 不匹配，导入失败了（`ohos-import-check.txt`），这提示“轮子标签/ABI 兼容性”本身要严格区分。**截至本分析完成时，onnxruntime 与 pyclipper 的 cp314/musl 可用性尚未有确认结果**；需由 runtime POC 给出结论。
- **对 MVP 的含义**：如果走 A（Python 核心在设备上），必须解决以下三者之一：
  1. 找到/构建 `onnxruntime`（或仅 ncnn + pyclipper）的 cp314 musl/OHOS 轮子；
  2. 使用支持 Python 3.12 的 OHOS Python 运行时（索引里有 cp312 原生轮子），但要有可用的 3.12 解释器/嵌入方案；
  3. 绕开 Python OCR：用 ncnn/其他 C++ 推理或系统 OCR，并通过 NAPI 提供给 Python 或 ArkTS；这会把 `module/ocr` 的接口改成桥接实现，改造量不小。
- **Python 3.14 的纯 Python 部分**：`ruamel.yaml`、`requests`、`rapidocr` 等可运行；`ctypes.wintypes` 在 musl Python 中可 import（本分析验证），`WindowsInputApi` 不实例化即可。
- **嵌入 CPython**：工作区尚未证明“在 HarmonyOS 应用沙箱内启动 CPython 3.14 + 访问本地文件/线程”的完整路径（`poc/runtime` 有在主机 shell 中使用 Python 的探索和 `.so` 扩展 hello 等）。这是选项 A 的关键闸门，不能仅凭有 wheel 就假设可行。

> 代码/构建事实与工作区证据分开看：本仓库的 Android 构建链（Chaquopy）只证明 Python 3.14 + 这些原生扩展在“Android/Chaquopy”下可行；HarmonyOS 需要重新建立等价运行时。

---

## 6. HarmonyOS 移植选项

### 6.0 选项对比（先看这张表）

| 选项 | 形态 | 复用度 | 关键前提 | 独立 App | 粗估工作量（MVP） | 结论 |
|---|---|---|---:|---|---:|---|
| A | ArkWeb 宿主 + 嵌入 CPython/原生 OCR | 最高（~80%） | CPython 可在 HarmonyOS App 内运行；ncnn/onnxruntime/pyclipper 或替代 OCR 可得 | 是 | **14–24 人周** | 推荐（若闸门通过） |
| B | ArkWeb 宿主 + ArkTS 重写任务核心 + 系统 OCR | 低（只复用页面知识） | Core Vision Kit 可用且质量达标；重写 30–55k 行 | 是 | **30–60 人周** | 不推荐 |
| C1 | 设备 ArkWeb 宿主 + PC/服务器 Python（HTTP/CDP） | 高（Python 几乎不变） | 有 PC/服务器；网络可接受；ArkWeb 宿主仍要写 | 否（客户端-服务器） | **7–12 人周** | 最快证明任务可跑；非最终形态 |
| C2 | htbrowser/CDP + 设备上 Python（无 ArkWeb 宿主） | 中（Python 多数可复用；页面桥可复用） | htbrowser 的 CDP 稳定/可自动化；Python + OCR 原生依赖可得 | 是（但依赖第三方浏览器） | **6–12 人周**（前提成立时） | 有产品风险，适合 POC |
| C3 | 设备/终端 Python + 本机 htbrowser/CDP 或类似 | 中 | 用户可启动 helper；系统允许持续运行 | 否 | **5–8 人周** | 只适合开发/极客形态 |
| D | 直接跑桌面 Python 云游戏模式 | 高（桌面代码） | 存在 Linux/Chromium/Chrome+chromedriver 环境 | 否 | 2–4 人周验证，大概率阻塞 | 不推荐 |
| E | A + 系统/C++ OCR 代替 onnxruntime（例如 Core Vision Kit / MindSpore Lite） | 高 | CPython 嵌入 + OCR 桥接质量/性能 | 是 | **10–18 人周** | 原生 OCR 轮子卡住时的备选 |

> 以上是**工程量估计**，不含账号/ToS 法务、账号资源消耗、产品设计、商店上架、发布运营。假设 1–2 名熟悉 ArkTS/ArkWeb 与 Python 视觉栈的工程师，且“登录由用户手动完成一次”。人周范围较宽主要因为 CPython 嵌入与 OCR 原生依赖的不确定性（见 §5.4）。

### 6.1 选项 A：ArkWeb 宿主 + 嵌入 CPython / 原生依赖（推荐主路线）

**要做的事**
1. **ArkTS 宿主（等价 WebCloudHost）**：
   - `Web` 组件 + `WebviewController`：桌面/移动 UA、`/cloud/` 与 `/cloud/m/` 模式切换、1920×1080 viewport、Cookie（`WebCookieManager`）、允许域名/弹窗（`onLoadIntercept`/`onWindowNew`/`onWindowNewExt`）、`onRenderExited`、页面加载失败/错误页恢复。
   - JS 注入：`runJavaScriptOnDocumentStart`（带 origin `scriptRules`）注入桥；`javaScriptProxy`/`registerJavaScriptProxy` + `WebMessagePort` 实现 `m7cloud` 与帧通道。Android 的 `m7frameChannel` 两段式协议（JSON 元数据 + ArrayBuffer）可直接映射到 `WebMessagePort.postMessageEventExt`（`WebMessageType.ARRAY_BUFFER`）或自定义 JS 代理；注意 origin 限制和只接受主帧。
   - 帧：保留 Canvas `getImageData` 主路径；准备 `toDataURL`/WebGL 抓帧兜底；`onRenderExited`/组件快照（`componentSnapshot`）可做错误截图兜底，但需验证是否能抓视频表面。**不要依赖系统截屏作为主路径**（慢、需要权限、会含浏览器/系统 UI）。
   - 输入：鼠标走 `window.m7cloud.mouse` 的 DOM 事件（安卓已验证）；相对鼠标保留 DOM/SDK 兜底；**键盘改为页面内 SDK/DOM 路径**（macOS bridge 的 `keyboardKeyDown/Up` 与 IME 方案，详见 §2.4）；对 `window.m7cloud.key` 的 `window` 派发需实测。
   - 宿主 API 直接映射 Android 的 13 个接口（`getHostState/ensurePageReady/probePage/evalScript/captureFrame/sendKey/sendMouse/sendRelativeMove/releaseAllInputs/exitCloudGame/setClipboard/clearLoginData/setViewportMode`），返回值仍用 JSON 字符串/字节，降低 Python 改动。
2. **CPython 运行时**：
   - 需在 App 沙箱内打包 CPython 3.14（或 3.12）+ stdlib + 全部扩展依赖；`android_task.py` 的逻辑可以保留，改动主要是文件路径、平台判断（`sys.platform`）和 Host 桥接；`Chaquopy` 的 `TaskRun`/`WebCloudHost` PyObject 互调需用 NAPI/ArkTS-Python 桥重做。
   - 若无法嵌入，则退化为 E（系统 OCR）或 C1。
3. **UI/生命周期**：ArkUI 复刻登录页、运行画面（大/小窗/全屏/调暗）、任务配置、日志；用 `window.setWindowKeepScreenOn(true)` 等保持亮屏；`UIAbility` 进入后台/锁屏时暂停并释放输入，超过 3 分钟自动停止；渲染进程退出时重建 Web 组件并回到登录/重开流程。账号/登录状态展示、错误码映射可照搬 Kotlin。
4. **打包/测试**：裁剪任务与资源（保留 Routine/Daily/Power 所需的 Python 和图片）；复用 Python 侧约 88 个云/安卓测试和 Kotlin 合同测试的思想；桥的 ES2018 语法守卫可保留；在设备上建立“设备日志 + 错误帧”的诊断能力。

**优点**：最大化复用页面桥、Python 任务、OCR 逻辑、测试；产品是在设备上独立运行的 App；与 Android/macOS 共享页面适配层，页面改版时修复可同步。
**缺点/风险**：CPython 嵌入和原生 OCR 依赖尚无官方保证；WebView/NAPI 双向桥的线程/超时/取消语义要重做；App 体积大（Python + numpy/cv2/Pillow + OCR 模型）；ArkWeb 平台能力（H264/WebRTC、WebMessagePort、后台渲染）必须先验证。

**主要工作量（估计）**：ArkWeb 宿主 4–6 人周；CPython/原生依赖 4–8（不含自建 cp314 轮子则 +2–4）；Python 适配 2–3；UI 2–3；生命周期/恢复 1–2；设备测试/回归 2–3；分项相加约 14–30 人周（有重叠），按交付口径 **14–24 人周**。

### 6.2 选项 B：ArkWeb + ArkTS 重写核心 + 系统 OCR

**做法**：不嵌入 Python，用 ArkTS 重写任务引擎、模板匹配（可走 NAPI 调 OpenCV 或纯 ArkTS 图像处理）、OCR（Core Vision Kit 或 MindSpore Lite）、配置/进度、所有任务逻辑；只复用 `bridge.js` 的页面知识和测试用例作为规格。

**代价**：Android 打包子集 55k 行（按 MVP 仍约 25–35k 行）需要重写；OCR 的检测框/坐标/置信度和 `auto.find_element('text')` 语义要重新实现；`module/screen` 模板匹配、`module/ocr` 的 NCNN/ONNX 细节、`module/automation` 的重试/恢复逻辑、所有任务脚本都要重写；没有现成的 Python 回归测试可跑。**Core Vision Kit 在本机 OpenHarmony SDK 中未找到**（只有 MindSporeLiteKit），要先验证可用性/许可；其中文游戏 UI 识别准确率、框输出、性能都是未知数。

**判断**：除非“绝不能带 Python”是硬约束，否则不推荐。估计 **30–60 人周**（取决于 MVP 任务面），且维护两套任务实现会让页面改版适配成本翻倍。

### 6.3 选项 C：薄设备桥 + Python 核心在 PC/服务器

#### C1：ArkWeb 宿主 + 远程 Python（HTTP/WebSocket）
- 设备端 ArkWeb 宿主实现与 A 相同的 WebView/帧/输入/探测能力，但**不嵌入 Python**；原生侧暴露一个带认证的本地/远程控制接口（可仿 `tools/macos/webview_host/main.swift` 的 `/status /probe /capture /eval /clipboard /cookies /quit` 及 `WebCloudDebugServerImpl` 的调试端点为蓝本；必须绑定回环或 TLS，加 token，不要暴露到公网）。
- Python 核心在 PC/服务器上运行，需要一个“远程云控制器”实现与 `AndroidWebCloudController` 相同的接口（`probe/capture/input/...` 改为 HTTP/WS）；`android_task.py`、`bridge.js` 和任务栈可基本不动；任务日志/进度通过 RPC 回传设备 UI。
- 人周估计：7–12（宿主 4–6，协议/认证/配对 1–2，Python 适配 1–2，设备 UI 1–2）。
- 优点：绕开 CPython/OCR 原生依赖；最快验证真实任务；可复用桌面 Python 测试。缺点：需要另一台机器；每次取帧/输入都要走网络（需测延迟/带宽）；不是独立 App；账号 Cookie/控制通道的安全与合规；用户体验受限。适合作为“先证明任务能跑”的中间形态。

#### C2：htbrowser + CDP + 设备上 Python
- 用 HarmonyOS 上的海泰浏览器 CDP（`127.0.0.1:9222`）创建专用标签页，注入页面桥（`Page.addScriptToEvaluateOnNewDocument`），用 CDP `Runtime.evaluate`、`Input.dispatch*`、`Page.captureScreenshot` 驱动；Python 在设备上运行（需先解决原生 OCR 依赖）。
- 代码上可以复用桌面 `cloud.py` 的 CDP 思路/`cdp_input.py`，以及 `bridge.js`（改成 `window.m7cloud` 的自定义注入）。工作区 POC 已证明登录页 CDP 可控、可信输入、合成帧、截图。**但**：CDP 端口是浏览器调试特性而非正式 API；标签页隐藏会停 rAF/截图挂起；用户可能关闭/操作浏览器；无“标签前景”保证；没有自动启动/隔离 profile 的正式方式；官方页面对 CDP/自动化可能有检测面。估计 6–12 人周，且产品风险高；适合 POC，不建议作为最终形态。
- 若把 Python 放回 PC（C1，但用 htbrowser 而不是 ArkWeb 宿主），则连设备端 App 都不需要；可用现有桌面 `cloud.py` 改接 htbrowser（需重写 Selenium 控制层为纯 CDP，因为 htbrowser 没有 chromedriver）。这属于 C3/D 的变体。

#### C3：设备/终端 Python + htbrowser/CDP（非 App）
- 在 HarmonyOS 终端（本机有 Python 3.14）或侧载 helper 中运行 Python，驱动本机 htbrowser/CDP；面向开发者/极客，不是应用商店产品。可用于快速验证页面/任务/OCR 链路。5–8 人周（不含运行时/OCR 依赖问题）；若用户必须手动先启动浏览器，则不满足“自动化 App”的预期。

### 6.4 选项 D：直接在 HarmonyOS 上跑桌面 Python 云游戏模式

- 桌面 `module/game/cloud.py` 依赖 Selenium + Chrome/Edge/Chromium 二进制 + 匹配的 chromedriver（`cloud.py:19-32`、`141-166`、`484-...`）；`browser_mirror.py` 可下载 Chrome for Testing 140 与驱动。HarmonyOS 上目前看到的浏览器是 `htbrowser`（Chromium 132，有 CDP）与系统浏览器；**没有证据表明能获得/启动 Chrome for Testing + chromedriver**，也没有 Linux 环境证据。即使拿到 Chromium，`cloud.py` 还需要能在无 PySide6 的情况下运行（`cloud.py` 本身不依赖 Qt，但桌面 Python 环境需要其他桌面包；`cloud-game` 桌面模式整体依赖桌面运行时）。
- 2–4 人周可以验证；若验证失败（很可能），不要在上面投入产品开发。如果验证成功，也只是一个“非 HarmonyOS 原生”的 Python 进程 + 外部浏览器，不是独立 App，且仍受 PySide6/桌面环境限制。**不推荐作为主路线。**

### 6.5 选项 E：A 的变体——用系统/自建 OCR 替代 onnxruntime

- 若 CPython 嵌入可行、但 onnxruntime/ncnn 的 cp314 wheel 无法解决，可以：
  - 用 ncnn（上游有 cp314 musl 轮子，工作区 POC 已装）只跑 PP-OCRv4 det/rec（需要把 ONNX 模型转 ncnn，或用现有 ncnn 模型），仍需要 pyclipper（后处理）可考虑用 Python 替代实现或 shim；
  - 或把 OCR 改为系统 OCR（Core Vision Kit / MindSpore Lite / 自研 C++ 推理），通过 NAPI/HTTP 暴露给 Python/ArkTS。需要适配 `module/ocr` 的返回格式（文本框 + 文本 + 置信度），并重测识别率；游戏文本大量是中文短标签，系统 OCR 的准确率/框精度必须验证。
- 估计 10–18 人周；可作为 A 的降级方案，但复杂度不比 A 低。

### 6.6 每个选项“最可能先卡在哪里”

| 选项 | 第一卡点 | 第二卡点 |
|---|---|---|
| A | 在 HarmonyOS App 内运行 CPython + 原生 OCR 依赖 | 登录后的真实 WebRTC 帧/输入 |
| B | Core Vision Kit/系统 OCR 可用性与质量；重写工作量 | 与页面/安卓版行为对齐（重试、暂停、错误恢复） |
| C1 | ArkWeb 宿主仍需实现；网络认证/延迟 | 用户接受“需要 PC/服务器” |
| C2 | htbrowser CDP 的稳定/合法性；标签页必须活跃 | 设备上 Python/OCR 运行时 |
| D | Chrome/chromedriver/Linux 环境 | 非独立 App、桌面依赖 |
| E | CPython 嵌入 + OCR 桥接精度/性能 | 框架改造量 |

---

## 7. 隐藏约束与风险

### 7.1 对官方页面内部实现的依赖（最高频的维护风险）

- **Vue/Pinia 内部钩子**：`#app.__vue_app__.config.globalProperties.$pinia._s` 读取 `client/gameMouse/common/dispatch/login/home/walletPlaycard/settings/...`（`bridge.js:445-475`、`27-48`）。工作区设备证据：**登录阶段 Pinia 全局存在但 `_s` 里 0 个 store**（`analysis/device-poc.md` §3.2）；也就是登录后 store 才可能可用，`wallet`/`dispatch`/`settings`/`gameMouse` 的 Pinia 读取在游戏前会失败并退回 DOM/默认值。必须验证登录后的 store 注册名、状态结构和时序。
- **webpack chunk**：`webpackChunkcloudgame_web_app`，用于找 `mouseMove`/SDK 相对鼠标（`bridge.js:45-46`、`1506-1542`）。工作区证据：该 chunk 存在（length 5）；`mouseMove`/`keyboardKeyDown` 静态出现在 `cg-sdk`/`web` bundle 中（`analysis/device-poc.md` §3.3），但**未在游戏阶段验证对象导出形态**。页面对 chunk ID/名称/模块导出结构的任何变更都会破坏相对鼠标/键盘 SDK 路径。
- **选择器/文案**：`.game-player__video`、`.game-player__event-layer`、`.wel-card__content--start`、`.welcome-wrapper__btn`、`.user-aid...`、`.game-loading`、队列/钱包/弹窗选择器与中文关键词（`bridge.js:27-181`）。页面改版（类名、文案、弹窗结构、组件库升级）会直接导致 `webview_bridge_mismatch`/`webview_page_not_ready`。项目已有 `BRIDGE_VERSION` 与 `test_webcloud_bridge.py`，但只能检测已知结构，不能防止新结构。
- **登录 iframe**：跨域、全屏、z-index 9999、遮挡父页面所有指针点击；父页面 DOM 点击对登录无意义（`device-poc.md` §3.2）。登录必须由用户在 iframe 里完成；QR/短信/密码/验证码流程需要保持可用。登录成功后 iframe 消失、Pinia/播放器才可能出现。
- **1920×1080 布局**：坐标、模板匹配、viewport 都假定 1920×1080；工作区在 htbrowser 上用 CDP emulation 验证了页面在 1920×1080 CSS 下能正确布局，但真实窗口默认 1419×859 CSS（3120×2080@2.2）。ArkWeb 中间接用 `<meta viewport>`/组件尺寸实现；如果页面响应式/CSS 在非桌面尺寸下有差异，需要重新校准模板。**页面布局/缩放的任何偏差都会让 58 个界面模板和 OCR 裁剪错位。**
- **页面脚本版本**：工作区观测到 `main.4.7.0.js`、Vue 3.3.4；桥版本 `2026.12.1`。需要持续监控并保持回归测试；建议像 Android 一样集中页面适配层，不在 ArkTS 里散落选择器。

### 7.2 ToS / 反作弊 / 伦理

- 项目自己的桌面端免责声明（`app/tools/disclaimer.py`，base64 内容）明确引用米哈游《公平游戏宣言》：“严禁使用外挂、加速器、脚本或其他破坏游戏公平性的第三方工具。”并列出扣除收益、冻结/永久封禁账号等处罚。项目声明“仅供学习交流使用”“使用本软件产生的所有问题与本项目/开发者团队无关”，但这**不是对用户的免责，也不是米哈游的许可**。
- **安卓端没有这个免责确认页**（`Android/app/src/main/res/values/strings.xml` 无相关文案；`app/tools/disclaimer.py` 仅桌面端调用）。HarmonyOS 端口应补上用户确认/风险提示，还是继续沿用安卓做法，需产品与法务明确；从伦理上至少应知情同意。
- 官方页面本身提供云游戏，自动化点击/键鼠是否属于“脚本/外挂”取决于米哈游的解释；云游戏客户端本身也属于游戏服务的一部分。**不能承诺“只是模拟用户操作所以没事”**。可能的风险包括：账号处罚、验证码/风控触发、云游戏时长/计费争议、服务条款终止。
- 工作区静态扫描发现 `web.59822cd2.js` 中有 `actionRecoder`/`keyRecoder`/`addCalcGameRectAction` 等输入记录相关代码（`device-poc.md` §3.3）。这不是“检测已生效”的证据，但说明页面会记录输入动作；自动化/合成事件在游戏阶段是否触发风控**未验证**。不要在 HarmonyOS 版本中加入绕过/伪装检测的手段（那会把项目从“自动化”推向“反检测”，法律/伦理风险显著升级）。
- 当前代码已经对页面做了一些“让页面以为…”的注入（pointer lock shim、visibility spoof in macOS bridge、剪贴板 readText 覆写）；这些是为了在 WebView 中实现正常交互，不涉及破解计费/绕过排队。移植时应保持这个边界，不得绕过付费/排队/时长限制。
- 分发：GPLv3 允许修改和分发；但如果放进应用商店，需评估商店对“游戏自动化/脚本”的接受度；也可能被米哈游投诉下架。项目明确要求免费，不要售卖（项目历史上有反倒卖声明）。GPL 代码许可不授予“March7thAssistant”名称/美术/商标使用权；独立发行建议改名并遵守品牌要求（需向原作者确认）。

### 7.3 账号与登录安全

- 登录是用户手动在官方 iframe 完成；桥不接触账号密码、不读取 iframe、不返回 AID 值（只判断存在性，`bridge.js:763-765`）。这是重要的安全设计，应保留。
- Cookie 是账号会话凭据：Android WebView 的 Cookie 存在应用私有目录，`allowBackup=false`；`clearLoginData` 会清 WebStorage/HttpAuth/Cookies 并销毁 WebView；应用退出时保留 Cookie 以维持登录。HarmonyOS 端口应确保：
  - Cookie/WebStorage 存在应用沙箱，不随备份/云同步外泄；
  - 日志、错误帧、反馈包不包含 Cookie/AID；保留现有的 UID 遮挡与登录页跳过逻辑；
  - `setWebDebuggingAccess(true)`/CDP 调试端口只在调试构建启用，且仅回环；生产禁止开启或至少加不可绕过限制（否则本机任何进程可接管已登录页面）；
  - 远程桥（C1/C2）必须认证、加密并只监听回环（尽量）,绝不能在 LAN/公网裸奔；HTTPS 证书 + token + 配对 + 设备确认；
  - 登录页/验证码界面不截图（项目已有此逻辑）；
  - 剪贴板用于兑换码，不要在日志中输出兑换码明文。
- 项目会修改游戏内 `localStorage`（`gameLang`、自动战斗、30fps、兼容模式）和页面对象（pointer lock）。这些是“正常设置 + 页面适配”，但用户应知道会改游戏设置；移植时保留最小化原则。

### 7.4 云游戏时长/资源消耗

- 云游戏免费/付费时长/畅玩卡/排队都由页面和账号承担；`cloud_game_use_paid_time` 默认关闭，未开启而出现付费确认会拒绝（`bridge.js:1720-1733`、`android_cloud.py:952-999`）；默认最长排队 60 分钟（`cloud_game_max_queue_time`），可在设置中改；默认关闭移动数据，防止误用流量（`cloud_game_use_mobile_data`）。
- 失败路径必须确保退出串流：`exitCloudGame` 会先退队、再 stopGame、轮询确认，最后强制 `about:blank`；若清理未确认，结果标为 `cleanup_pending`（`WebCloudHost.kt:2187-2320`、`TaskController.kt:236-253`）。HarmonyOS 端口若没有可靠的“退出确认”，可能持续消耗时长。
- 暂停/后台：切后台/锁屏立即暂停并在 3 分钟后自动停止（`TaskController.kt:927-969`），避免空耗；但用户可能因为后台时长消耗产生投诉——应保留并清楚提示。若 HarmonyOS 应用进入后台后 Web 组件/网络被挂起，暂停/停止可能不可靠；必须验证。
- 长时间运行：`TaskRunnerService` + wake lock + keep-screen-on；持续 1–2 小时的 Routine 在平板上的发热/耗电/内存压力要评估。`SCREEN_OFF`/锁屏、省电模式、内存回收（WebView renderer）都会中断。
- 计时器的“活跃时间”计算会扣除暂停时长（`_active_now = monotonic - paused_seconds`，`android_cloud.py:238-239`），循环失败最多 3 次；移植时不要漏掉这些保护。

### 7.5 性能（平板/PC 上的 WebView + OCR）

- **帧大小**：1920×1080 RGBA 8.29MB/帧，JPEG 整屏约 90KB（合成/当前证据）。Python 侧 `PIL.frombuffer` + `.convert('RGB')`（2 次内存复制/分配）、模板匹配再转 numpy；高分辨率（设备 3120×2080）不会用于抓帧，因为抓的是 1920×1080 CSS 布局的画面（页面 video 源可能更高，但 bridge 在 1920×1080 逻辑布局/元素尺寸下取帧，JPEG 证据 ~89KB；实际游戏流分辨率需实测）。
- **基准数据（工作区，非云游戏真实流）**：JS canvas `drawImage`（synthetic video）13ms，JPEG encode 32ms，toDataURL ~72–97ms；CDP 截图 1920×1080 ~172ms（5.8fps）；OS 截屏 ~543ms（1.8fps）；WebMessagePort 传输 8.29MB 约 100ms（ArkWeb 探针）。**真实 WebRTC 流 + 硬件解码 + 合成/绘制路径未知**；若真实帧转化/编码更慢，OCR 循环可能只有 1–3fps。对游戏任务通常够用（任务不是实时战斗），但要对“等待界面变化”的超时/重试参数做设备实测。
- **OCR/模板并发**：`screen.get_current_screen` 在可用内存 >2GB 时并行识别所有候选界面（最多 8 线程；`screen.py:300-312`）；每个候选是模板匹配（cv2）+可能的文本回退 OCR。Routine/Daily/Power 的 OCR 密集步骤（副本/编队/文本按钮）会频繁触发。Android 将 NCNN 线程限制在 4；HarmonyOS 的 CPU 拓扑/大核识别与线程策略要重新调优（`ncnn_engine.py:69-120` 依赖 `/sys/devices/system/cpu` 的 `cpu_capacity`/cpufreq；HarmonyOS 设备可能提供也可能不提供，需测试）。
- **WebView 渲染**：页面要求 1920×1080 固定布局；如果 ArkWeb 组件尺寸/缩放处理不当，页面重排、模糊、点击坐标偏移；全屏/小窗切换时不能重建 Web 组件（`WebLivePanel.kt:131-136`）；需要测试平板竖屏小窗 + 横屏全屏的 `scaleX/scaleY` 与 input 坐标映射。
- **架构影响**：Python↔Kotlin 的 `ByteArray` 复制在 HarmonyOS 上会变成 ArkTS/NAPI/进程间复制；若把 Python 放到独立进程/PC，帧传输成本更高（C1）。为了性能，应尽量让帧/输入闭环留在同一进程（A/C2），并且不要每帧进行 base64 编解码（保留 ArrayBuffer）。

### 7.6 前台/后台与系统生命周期

- Android 事实：WebView 必须在前台可见；`TaskController.onActivityBackgrounded`/`onScreenOff` 暂停任务并释放输入，超过 3 分钟自动停止；`MainActivity` 设置 `FLAG_KEEP_SCREEN_ON`；`TaskRunnerService` 前台通知；`PARTIAL_WAKE_LOCK` 以 10 分钟续期。`WebLivePanel` 特别避免换容器导致页面认为后台（`WebLivePanel.kt:131-136`）。工作区设备证据（htbrowser）：被其他窗口覆盖仍可见/渲染；**标签页隐藏则 rAF 停止、定时器 ~1Hz、截图挂起**；说明“必须 active/visible”对浏览器标签成立，对原生 ArkWeb HAP 仍需验证后台/锁屏行为（`analysis/device-poc.md` §7）。
- HarmonyOS 没有 Android 的“任意应用前台服务”直接等价物（长时任务需业务类型和系统约束）；图片中 App 的 `Task`/`UIAbility` 进入后台可能被冻结/挂起。**建议产品假设是“运行期间保持应用在前台亮屏”**，而不是后台运行；ArkWeb 宿主应主动监听 `UIAbility` 前后台、窗口可见性、屏幕状态并暂停/释放输入。若需要后台，必须验证 HarmonyOS 的长时任务/后台模式是否允许、是否稳定，以及 Web 组件在后台是否仍解码/渲染。不要在没有验证的情况下承诺“后台可挂机”。
- 渲染进程崩溃/被杀：Android 有 `onRenderProcessGone` 和完整重开逻辑；ArkWeb 需要 `onRenderExited` 等 + 重建 Web 组件、重新加载、恢复 Cookie/会话。HarmonyOS 内存紧张时 Web 子进程可能被回收；未登录/游戏中都会受影响。
- 系统锁屏/休眠：必须保持亮屏；`window.setWindowKeepScreenOn(true)`/窗口亮度 API 是否可用需在目标 API 26 上验证；用户手动锁屏时应暂停并计时自动停止。

### 7.7 维护/更新负担

- 维护三套（Android/macOS/HarmonyOS）宿主 + 至少一套共享 Python 核心 + `bridge.js`（Android）/`webkit_bridge.js`（macOS）两套页面适配器；Android 与 macOS 的适配器已经出现差异（Android 有 ArrayBuffer/WebMessagePort/Android 原生键；macOS 有 SDK 键盘/IME/WebGL/visibility spoof）。HarmonyOS 应尽早确定**统一的页面适配器接口与测试**，否则会变成第三套分叉。
- 官方页面是持续更新的 SPA（工作区观测 main.4.7.0.js）；页面结构的任何大改都可能同时让三端失效。项目已有版本号/回归测试/反馈收集机制；HarmonyOS 版本应接入相同的错误上报/诊断（但注意隐私/用户同意），并保留“页面改版”的清晰提示。
- 原生依赖（Python/OpenCV/OCR）在 HarmonyOS 上的升级链更长：需要维护 CPython、numpy/cv2/Pillow/OCR 的构建/轮子、模型校验、App 体积、沙箱兼容性。如果选择 C1，则要把 PC Python 的版本/依赖同样纳入产品维护。
- 更新分发：HarmonyOS 应用更新、签名、HAP 包管理；若要发布到应用商店，需面对审核（自动化/云游戏/账号登录等敏感类别）。自签名侧载的分发/安装门槛也应考虑。

### 7.8 许可证与法律/伦理判断

- **代码许可**：`LICENSE` 是 **GNU GPL v3**（`LICENSE:1-4` 等；`LICENSE` 为完整 GPLv3 文本）。允许修改、移植、再分发；分发修改版时须以 GPLv3 提供源码、保留许可证/版权声明、标明修改，不得附加额外限制。**若只做内部可行性验证/不分发，义务不触发；若对外发布 HarmonyOS 构建，必须开源对应代码。**
- **第三方组件**：项目 README 明确致谢 RapidOCR、Auto_Simulated_Universe、Fhoe-Rail、PyQt-Fluent-Widgets、OpenCV、ONNX Runtime 等；`3rdparty/Auto_Simulated_Universe`、`3rdparty/Fhoe-Rail` 是 git submodule（本克隆为空，`.gitmodules:1-6`），其各自许可证/美术/模型授权需单独核对。云模式相关的 PP-OCRv4 模型（来自 RapidOCR/PaddleOCR 生态）、ncnn、ONNX Runtime、OpenCV、numpy、Pillow、PyYAML、ruamel、pyclipper、Shapely 等许可证需随发行版附带；Android 的 `build.gradle` 已把 `LICENSE`/`README.md` 打进包（`build.gradle:129-130` 附近），HarmonyOS 应同样保留。
- **商标/美术**：GPL 不授予项目名称/logo/角色美术（三月七、Evernight 等图片）的使用许可；公开分叉建议改名并确认素材权利。
- **伦理**：这个项目本身是免费、开源、反倒卖；但云游戏自动化使账号处于 ToS 风险中（项目免责声明已明确提示）。HarmonyOS 端口应：保留免费开源、提供免责声明/用户确认、避免规避计费/排队/时长、避免反检测、不收集账号凭据；对“使用自动化会被封号”的风险对用户透明。**移植代码本身在 GPL 下是允许的；使用该软件是否违反米哈游条款是另一层问题，不能由 GPL 或本分析保证。** 本分析不是法律意见。

---

## 8. 工作量估算与先验证事项

### 8.1 “MVP”定义（本估算的范围）

- 云端：官服《云·星穹铁道》网页版；单账号；简体中文游戏界面。
- 流程：**手动登录一次（QR/短信/密码）→ 开始 → 排队/进入 → 完成 Routine/Daily/Power（含 OCR/模板匹配）→ 停止并退出串流**；Cookie 持久化、暂停/恢复/停止、基础错误提示。
- 不含：MAIN 的全部周常（货币战争/差分宇宙/混沌/虚构/末日/不可知域）、循环模式、多账号、后台运行、自动更新、反馈包/遥测、完整设置页、搭配推荐/抽卡记录/锄大地等。
- 假设：登录和首次进入游戏由用户在测试账号上授权；云游戏时长/排队成本可接受；不绕过任何计费/排队限制。

### 8.2 分项估算（人周；范围含设备联调，不含账号/法务）

| 工作项 | 说明 | 估计 |
|---|---|---:|
| W1 WebView/ArkWeb 宿主 | Web 组件、UA/视口、Cookie、导航/弹窗、JS 注入、WebMessagePort 帧、输入、错误恢复 | 3–6 |
| W2 Python 运行时/原生依赖 | CPython 嵌入 + numpy/cv2/Pillow/OCR（ncnn/onnxruntime/pyclipper）打包；或系统 OCR 桥接 | 3–8（+2–4 若需自建 cp314 轮子） |
| W3 Python 核心适配 | `android_cloud.py`/`webcloud_input.py`/`android_task.py` 的 Host 接口 shim、路径/语言/profile、bridge 回调重做 | 1–3 |
| W4 ArkUI 产品界面 | 登录页、任务配置、运行画面（大/小窗/全屏/调暗）、日志/错误、停止/暂停 | 2–4 |
| W5 生命周期/恢复 | 前后台/锁屏自动暂停和 3 分钟停止、keep-awake、渲染进程重建、WebView 重载 | 1–2 |
| W6 打包/构建/测试 | 裁剪资源/Python、模型校验、HAP 签名、设备回归、与 Android 测试对齐 | 2–3 |
| W7 登录后真实链路验证 | 真机登录、真实 WebRTC 帧、输入/键盘、性能、稳定性；可能需要修复页面适配 | 2–4 |

**MVP 总估算（A）**：W1+W2+W3+W4+W5+W6+W7 分项相加约 14–30 人周（W7 与 W1/W6 有重叠）；按交付口径 **14–24 人周**，若 CPython 嵌入/OCR 需要从头构建，取上限甚至更高。  
**C1（设备 ArkWeb 宿主 + PC Python）**：W1（3–6）+ 远程协议/认证/配对（1–2）+ Python 远程控制器（1–2）+ 设备 UI（1–2）+ 测试（1–2）= **7–12 人周**，但不需要 CPython/OCR 原生依赖；产品不是独立 App。  
**C2（htbrowser/CDP + 设备 Python）**：CDP 控制/注入/输入（2–4）+ Python/OCR 适配（1–3）+ UI/生命周期（1–2）+ 验证/风险绕行（2–3）= **6–12 人周**（前提是设备 Python/OCR 可用，且接受浏览器依赖）。  
**B（ArkTS 重写）**：**30–60+ 人周**，不推荐。  
**D**：2–4 人周验证；预期阻塞，不建议。  
**E（A + 系统 OCR）**：**10–18 人周**，但只有在 A 的 CPython 可行、onnxruntime 不可行时才有意义。

> 这些估算基于：安卓端现有实现约 3.3k 行 Kotlin 宿主 + 2.9k 行桥 + 3.8k 行 Python 适配 + 大量共享任务；ArkWeb 探针已证明登录阶段的部分能力（见 §8.4），但没有证明游戏阶段、CPython 嵌入和 OCR 完整链路。若验证发现 ArkWeb 的 WebRTC/H264、后台渲染或 Canvas 抓帧有根本问题，A 的估算会显著上升或变为不可行。

### 8.3 推荐路线（按条件决策）

1. **先做 1 周的“闸门”验证**（§8.4），不要直接投入完整 App。
2. **如果必须交付独立 HarmonyOS App**：
   - A 是唯一能同时满足“独立 App + 最大化复用 + 任务栈与 Android/macOS 同源”的路线。先确认 CPython 嵌入与 OCR 原生依赖能解决；若不能，转 E 或 C1（并明确产品形态不是独立 App）。
   - 不建议为了“去 Python 化”而选 B，除非有强制合规/技术约束且愿意长期维护两套逻辑。
3. **如果目标是尽快得到“云游戏任务能跑”的证据/演示**：
   - C1（ArkWeb 宿主 + PC Python，HTTP 控制）或 C2（htbrowser/CDP + 设备 Python）最快；C1 更稳（Python 桌面现成），C2 不需要额外 PC 但依赖 htbrowser/CDP。两者都可作为验证任务逻辑、页面桥、OCR 的跳板；再决定是否值得做 A。
4. **不建议**：D（桌面模式硬搬）、B（ArkTS 重写）作为主路线；也不建议在没有验证退出串流/时长保护的情况下上线，避免空耗用户云游戏时长。

### 8.4 必须先验证的闸门（按优先级）

**已在工作区完成、无需重复的**（引用 `analysis/device-poc.md`、`poc/device`、`poc/arkweb-probe` 日志）：
- ArkWeb 7.0.0.117/Chromium 144 能加载桌面版官方页；原版 Android `bridge.js` 可注入；`probe()` 在登录阶段返回 `entryState=login, loggedIn=false`；WebMessagePort ArrayBuffer 可用（1920×1080 RGBA 8.29MB 约 100ms）；`canvas.drawImage(video)` 对合成视频流可用。
- htbrowser 2.0.28/CDP 能加载页面、读取 Vue/Pinia/webpack、合成 DOM 输入（`isTrusted=false`）、CDP 可信输入、JS 抓帧/截图；真实登录后游戏阶段未测。
- HarmonyOS 主机可运行 Python 3.14，OpenHarmony PC 索引/上游 musl 有部分 cp314 轮子（numpy/Pillow/opencv/psutil/Shapely/PyYAML/ruamel 等；ncnn 有 musl cp314；onnxruntime/pyclipper 待确认）。OHOS 索引的 onnxruntime/ncnn/pyclipper 只有 cp312（见 §5.4；最终以 runtime POC 为准）。
- 登录 iframe 全屏遮挡、Pinia store 登录前为空、页面无 `.game-player*`；说明**登录后的游戏阶段是当前最大未知**。

**必须新验证（登录后、需要用户明确授权并消耗云游戏时长）**：
1. **游戏阶段 DOM/Pinia**：登录并进入游戏后，`.game-player` / `.game-player__video` / `.game-player__event-layer` 是否存在、尺寸/类名；Pinia `_s` 是否出现 `client/gameMouse/common/dispatch/walletPlaycard/settings/...`；`webpack` 中 SDK 的 `mouseMove`/`keyboardKeyDown` 是否可找；`clickEnter`/`selectQueue` 是否按预期工作。
2. **真实视频帧抓取**：真实 WebRTC 视频流下 `drawImage(video)` 是否出非黑帧、有无 taint/DRM；`getImageData`/`toDataURL` 耗时；1920×1080 帧通过 ArkWeb `WebMessagePort` 的端到端 fps（目标 1–5fps）；`requestVideoFrameCallback` 是否可用；若失败，WebGL 抓帧/组件快照是否可行。
3. **输入**：真实游戏事件层是否接受合成鼠标/键盘事件；`isTrusted` 是否关键；Android 桥的 DOM 鼠标路径是否有效；SDK 键盘（macOS bridge 方式）在 ArkWeb 是否有效；必要时才评估 CDP/系统级输入（注意 `uitest` 对普通应用不可用，且 ~0.4s/次）。
4. **登录持久化/切换**：ArkWeb `WebCookieManager` 是否能持久化官方会话（跨重启）；登录后切回 `/cloud/` 是否保持；158 号段/验证码/二次验证流程是否可用；换号/注销清理是否彻底。
5. **运行时**：在 App 沙箱内能否启动 CPython 3.14；numpy/cv2/Pillow/OCR 模型加载；OCR 识别率（1920×1080 游戏画面）与单帧耗时；模板匹配与 `module/ocr` 的返回格式；`psutil`/`/proc`；内存占用与 App 体积。
6. **生命周期**：前后台/锁屏/窗口被覆盖/最小化时的 Web 渲染与 JS 活动；自动暂停/3 分钟停止；渲染进程退出恢复；保持亮屏 API 是否可用。
7. **退出/计费**：`stopGame`/退队/`about:blank` 兜底在 ArkWeb 是否确实停止串流并释放时长；断线/失败/暂停超时的清理；云游戏时长/排队提示。
8. **安全/合规**：生产构建关闭 Web 调试/远程调试；Cookie/日志/截图的隐私处理；用户风险确认；GPL 源码/许可证/第三方声明；确认不绕过排队/计费/时长。

**建议的 Go/No-Go 标准**：
- 第 1、2、3 项必须全部通过（真实游戏画面可抓取且合成输入能驱动游戏）；若真实视频无法 Canvas 抓取或输入无效，A/B/C 的“页面内自动化”路线要重新评估，可能只能走 C1/C2 的 CDP/系统输入或放弃。
- 第 5 项（CPython + OCR）是 A 的硬门槛；若不通过，A 不可行，转 E（系统 OCR）或 C1/C2。
- 第 6/7 项必须确保不会空耗用户时长，否则不能上线。
- 法务/伦理评审应在 MVP 前完成；至少保留风险确认页，并确认分发方式（GPL 开源/非商业/不承诺可用性）。

### 8.5 最终建议（一句话版）

**代码复用度足以支撑一次“高复用移植”，真正的可行性取决于两个闸门：登录后游戏阶段（真实帧/输入）与 HarmonyOS 上的 CPython/OCR 运行时。先花 1 周做这两个闸门，再用 14–24 人周做 A（独立 App）；若运行时过不了但游戏阶段能过，退到 C1（ArkWeb 宿主 + PC Python）或 C2（htbrowser/CDP + 设备 Python）做验证/轻量产品。不要选 B，也不要把 D 当作产品路线。**

---

## 附录 A：关键文件索引

| 主题 | 文件 |
|---|---|
| 任务模型/TaskId/步骤 | `Android/app/src/main/kotlin/top/m7a/TaskModel.kt:4-42,72-100`；`TaskSteps.kt` |
| 任务状态机/暂停/停止 | `TaskController.kt:987-1114,1401-1703,1751-2060,2128-2129` |
| WebView 宿主 | `WebCloudHost.kt`（常量 3174-3190；WebView 配置 2593-2750；帧 513-698/1563-1810；输入 1815-2185；退出/清理 2187-2515） |
| 页面桥 | `Android/app/src/main/assets/webcloud/bridge.js`（适配器 27-181；探测 633-1117；输入 1159-1542/2044-2390；帧 2392-2575；剪贴板 2585-2674；串流设置 2676-2825） |
| 能力检测 | `WebViewCapability.kt`；`assets/webcloud/capability_check.html` |
| Python 入口 | `Android/app/src/main/python/android_task.py`（OCR 184-273；日志 276-444；webcloud 1079-1412；run 1415-1424） |
| 云控制器 | `module/game/android_cloud.py` |
| 云输入 | `module/automation/webcloud_input.py` |
| 错误码 | `module/game/cloud_errors.py` |
| 共享 OCR | `module/ocr/ocr.py`、`module/ocr/ncnn_engine.py` |
| 共享自动化 | `module/automation/automation.py`、`module/automation/screenshot.py`、`module/automation/background_input.py` |
| 桌面/平台分支 | `module/game/__init__.py:1-55`；`module/game/cloud.py`；`module/game/cloud_webkit.py`；`tools/macos/webview_host/main.swift`；`assets/cloud/webkit_bridge.js` |
| 安卓打包 | `Android/app/build.gradle`（Chaquopy 69-80；stage 111-200）；`requirements.txt`；`native-wheels.txt`；`prepare_wheels.py` |
| 测试 | `tests/test_tasks/test_webcloud_bridge.py`、`test_android_webcloud_backend.py`、`test_android_webcloud_entry.py`、`test_android_package.py`、`test_android_entry.py`；`Android/app/src/test/**` |
| 文档 | `assets/docs/Android.md:13,43-47,56,84-87,145-163,169-171,199-204`；`assets/docs/Agent.md`（免责声明）；`app/tools/disclaimer.py` |
| macOS 宿主 HTTP 接口 | `tools/macos/webview_host/main.swift:1030-1110`；`module/game/cloud_webkit.py:171-241,618-...` |
| 工作区并行证据 | `analysis/device-poc.md`；`poc/device/*`；`poc/arkweb-probe/*`；`poc/runtime/evidence/*`（与本报告独立） |

## 附录 B：`.m7cloud` 之外的页面/宿主接口摘要

- **宿主 → 页面**（`evaluateJavascript`）：`window.m7cloud.probe/clickEnter/selectQueue/openLogin/dismissOverlays/leaveQueue/stopGame/key/mouse/relative/releaseAll/captureFrame/setClipboard/applyStreamSettings`；宿主还会注入 `<meta viewport>`、读取 `location.href`、`document.readyState`、`window.__m7NavPending`。
- **页面 → 宿主**（`WebMessageListener` / `postMessage`）：
  - `m7frameChannel`：字符串 JSON（元数据/错误）或 ArrayBuffer（RGBA）；
  - `m7capChannel`（仅能力页）：字符串 JSON。
- **Python → Kotlin**：`run` 的 14 参数 + `bridge` 回调 + `webHost` 方法（见 §3）；**Kotlin → Python**：`notifyPythonPause/Resume/Stop` → `pause_ctl.request_*`；`verify_or_reconnect_after_resume` 回调。
- **共享配置**：`WEBCLOUD_FIXED_SETTINGS` 强制 `control_backend=cloud`、`ui_profile=pc_1080`、`notification_enable=False`、`game_optimization_enable=True`、`weekly_divergent_stable_mode=True`、`cloud_game_login_timeout=10` 等（`android_task.py:96-108`）；`SETTING_KEYS` 共 108 键，Kotlin `toSettings()` 必须精确匹配。

---

*报告完成于 2026-12-20。仓库分析只读；未运行 Android App、未登录/操作云游戏账号。工作区证据仅引用并行 POC 的公开记录，详见 `analysis/device-poc.md` 与 `poc/`。*






