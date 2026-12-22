# 三月七小助手 · 独立 HAP 工程（harmony/m7a）

这是可直接安装运行的独立鸿蒙 HAP 的源码工程：ArkWeb 宿主 + 内嵌 CPython 3.12 + RapidOCR + 共享 March7thAssistant 云游戏自动化核心 + ArkUI 控制面板。全部运行在**一个 HAP 进程**里。

当前状态（2026-12-20）：

- **已完成 HarmonyOS 7（API 26）空间化 UI 重写**：纯 ArkUI V2（`@ComponentV2`、`@ObservedV2`/`@Trace`）+ 官方 `@kit.UIDesignKit`（`HdsNavigation`/`HdsNavDestination` `GRADIENT_BLUR` + `hdsMaterial.MaterialType.ADAPTIVE` 玻璃标题栏；宽屏无侧边栏，统一使用透明悬浮玻璃 `HdsTabs` 底栏置于右下角；窄屏居中悬浮 `HdsTabs` 含 `adaptToHandedness` + `miniBar`）+ `ohos.arkui.UIMaterial.state=enable`；`ThemeModels.createTitleBarStyle(palette)` 统一控制浅/深标题栏与玻璃按钮前景对比度；弹窗采用 `uiMaterial.ImmersiveMaterial`（`THICK`, `interactive: true`）与原生 `promptAction.showDialog`/`showToast`；内容层使用 `TabSegmentButtonV2`、`SubHeaderV2`（左偏移 `-12vp` 齐平卡片）、原生 `Search`、宽屏 2 列 Bento 看板与无边框分层配色（浅色 `#F1F3F5` / OLED 纯黑 `#000000` / 长夜 `#09080F`）。`EntryAbility` 冷启动即调用 `applyThemeColorMode` 同步持久化主题，“长夜”彩蛋 5 连击入口位于设置页「关于」图标。
- **Python 控制接口已升级（28/28 单测通过）**：新增 `GET/POST /config`、`GET /catalog`、`POST /pause` `reason`、`task.error_code`、持久化进度时间戳，并已在 `AppStore.ensurePayload()` 内加入旧解包目录自愈检查（确认 `control.py` 含 `/config`）。
- **真机验收（MatePad Edge QXS-W10 / HarmonyOS 7.0.0.130 / API 26）**：`devecocli check lint` **0 Errors / 0 Warnings**、`verify-hap.py` `OK`、`python-payload.zip` `65,662,572` 字节、HAP `244,306,629` 字节（sha256 `7ca4e3271534257b9ee4077e577978333ceb4e62456191b20130f520579a0611`）；`17891/status`（`Bridge 2026.12.1` / `document-start`）、`17892/config`（108 项 + 往返读写还原）、`17892/catalog`（6 类副本 + 107 位角色）、浅色/OLED 深色全宽页面截图、右下角透明悬浮玻璃底栏切页与详情页自动隐藏、登录覆盖层齐平渲染与零崩溃均已验证。
- 上一版已端到端跑通 `DAILY`（78.1 秒）与 `ROUTINE safe=true`（243.2 秒）；本次重写后尚未重跑真实云游戏任务，也未验证 `POWER`（消耗开拓力）与手机 `<600vp` 窄屏 `HdsTabs`/`miniBar`。
- **包名变更与重签安装（2026-12-22）**：已将 `AppScope/app.json5` 的 `bundleName` 从旧调试包名 `com.hm.hsrguide` 改为 `com.littlezhuxzz.march7thassistant`，重新生成调试签名并构建安装到 MatePad Edge（`devecocli check lint` **0 Errors / 0 Warnings / 1 Suggestion**、`verify-hap.py` `OK`、`python-payload.zip` `101,427,911` 字节、HAP `279,543,835` 字节、sha256 `ba45d8c5530fb19efeb1d910dc06ebcaa1c85dd2048310618116a9eb665b58bb`），确认启动后内嵌 Python 与 ArkWeb 宿主 `/status`、`/probe` 正常且无崩溃日志，并已卸载旧包 `com.hm.hsrguide`（新沙箱需在 App 内重新手动登录）。

## 目录

| 路径 | 说明 |
|---|---|
| `entry/src/main/ets/pages/{Index,HomeView,TasksView,LogsView,SettingsView,TaskDetailPages,SubDetailPages}.ets` | HarmonyOS 7（ArkUI V2 + HDS）完整页面层与路由（含宽/窄屏自适应与 12 任务详情 + 4 配置子页） |
| `entry/src/main/ets/components/{ThemeComponents,HeroBanner,WebHostLayer}.ets` | 通用 V2 组件、Hero 看板（含立绘与彩蛋）、常驻单 `<Web>` 与登录/直播/调暗覆盖层 |
| `entry/src/main/ets/model/{ThemeModels,ErrorCatalog,TaskModels}.ets` | 浅/深/长夜配色与符号表、19 类 WebCloud 错误目录、`@ObservedV2` 全量 108 项任务配置模型 |
| `entry/src/main/ets/viewmodel/AppStore.ets` | `@ObservedV2` 单一数据源：payload 解压自愈、1s 轮询、配置防抖同步、前后台自动暂停 |
| `entry/src/main/ets/host/*` | 由 host-lab 吸收的 ArkWeb 宿主：文档起点注入 bridge.js、本机 HTTP API（17891）、帧抓取、页面状态、权限兼容 shim |
| `entry/src/main/ets/common/{ControlClient,CatalogLoader,RedemptionFetcher,WindowManager}.ets` | 17892 API 客户端、本地/远端目录加载、兑换码获取、窗口避让/亮度/方向/深色模式管理 |
| `entry/src/main/ets/payloadmeta/PayloadMeta.ets` | 由 `scripts/build-payload.py` 生成的 payload id；id 变化时重新解压 `filesDir/python` |
| `entry/src/main/cpp/` | NAPI 嵌入层：`napi_init.cpp`、`mslite_ocr.{h,cpp}`、`CMakeLists.txt`、vendored Python 3.12 头文件、`types/libentry` 声明 |
| `entry/src/main/resources/rawfile/bridge.js` | 上游 `bridge.js` 的鸿蒙副本，含坐标映射修复（见下） |
| `entry/src/main/resources/rawfile/host-listener.js` | 文档起点脚本：WebMessagePort 接收、`m7frameChannel` 兼容层、pointer-lock/keyboard-lock 权限 shim |
| `entry/libs/arm64-v8a/` | 本地构建产物（`.gitignore` 忽略）：libpython3.12、libintl、所有 Python 扩展与依赖（扁平化、私有 SONAME）、`python-payload.zip` |
| `src-python/` | 内嵌 Python 引导与阶段测试脚本（`embed_bootstrap.py` 等） |
| `scripts/` | payload 构建、ELF 重命名、HAP 校验与设备测试脚本 |
| `runtime-extra/` | 本地构建输入（`.gitignore` 忽略）：会被 `EMBED_EXTRA_DIR` 叠加进 payload 的 `app/repo` 与 `app/harmony/python-bridge` |
| `payload/manifest.json` | 本地构建清单（`.gitignore` 忽略） |
| `evidence/final-run/` | 本地真机验证证据（`.gitignore` 忽略）：状态 JSON、日志、截图 |
| `dist/` | 本地 HAP 备份（`.gitignore` 忽略） |

## 启动与 IPC 流程

```text
EntryAbility/Payload 初始化
  HostRuntime.init + ensureStarted（ArkWeb 宿主 + 17891 HTTP 服务）
  Index.aboutToAppear:
    ├─ 每秒 GET http://127.0.0.1:17892/status（Python 控制服务）
    ├─ bootstrapRuntime():
    │     checks filesDir/python/.payload-id == PAYLOAD_ID
    │       不匹配/缺失 → zlib 解压 libDir/python-payload.zip 到 filesDir/python（首次约数秒）
    │     startPython(filesDir, filesDir/python/app/harmony/python-bridge/run_cloud.py, envJson)
    └─ NAPI 启动 CPython 工作线程 → run_cloud.py serve
         → 在 17892 起控制服务（/status /logs /start /stop ...）
         → 通过 HostRuntime 的 17891 API 驱动页面（/probe /eval /capture /navigate /bridge ...）
```

NAPI（`libentry.so`）接口：

```ts
getLibDir(): string
startPython(filesDir: string, scriptPath: string, envJson: string): { ok: boolean; message: string }
runPython(scriptPath: string, envJson: string): { ok: boolean; message: string }
stopPython(): { ok: boolean; message: string }
getStatus(): string   // filesDir/py-status.json 内容
getLog(): string      // filesDir/py-console.log 尾部
```

`run_cloud.py serve` 是长驻脚本，`startPython` 成功后控制接口可用；生命周期内不调用 `runPython`/`stopPython`（`stopPython` 会最终化 CPython，无法在同一进程重启）。NAPI 的细节与踩坑见根目录 `notes/python-embed.md`。

启动时环境变量（Index.ets 中设置）：

| 变量 | 值/用途 |
|---|---|
| `M7A_DATA_DIR` | `<filesDir>/data`（配置、日志、任务状态） |
| `M7A_HOST_URL` | `http://127.0.0.1:17891` |
| `M7A_HOST_TOKEN` | 宿主会话 token（`HostConfig.TOKEN`，每次启动随机生成） |
| `M7A_CONTROL_PORT` | `17892` |
| `M7A_CONTROL_TOKEN` | 控制服务会话 token（`HostConfig.CONTROL_TOKEN`，每次启动随机生成） |
| `M7A_WORKSPACE` | `<filesDir>/python/app`（内含 `repo/` 与 `harmony/python-bridge/`） |
| `M7A_LIGHT_GAME` | `1`：不加载桌面 `module.game`（跳过 psutil/selenium/pyautogui），仅保留云端控制器 |
| `M7A_ECHO_LOG` | `0` |
| `M7A_PRELOAD_OCR` | `1`（登录等待期间预热 RapidOCR） |

## 关键修复与设计决定

### 1. ArkWeb pointer/keyboard-lock 权限查询

- ArkWeb 7.0.0.117 中，即使清单声明了 `ohos.permission.LOCK_WINDOW_CURSOR`，`navigator.permissions.query({name:'pointer-lock'|'keyboard-lock'})` 仍返回 `denied`；云游戏页面 `lock-permission-store.checkLockPermission()` 因此弹出阻塞性「权限提示/需打开浏览器鼠标/键盘相关权限」并导致标题页点击无效，用户也看到了该提示。
- 修复：`module.json5` 加 `ohos.permission.LOCK_WINDOW_CURSOR`；并在 `host-listener.js`（文档起点、只作用于 `sr.mihoyo.com`）对这两个名字做最小 shim：原生结果 `granted`/`undefined` 原样通过；`denied`/`prompt`/抛错映射为 `granted` 的 PermissionStatus 形状。其他权限名原样透传。
- 自动化使用页面内合成 DOM 事件，不依赖真实 pointer/keyboard lock；此修复仅解除页面的阻塞门禁。

### 2. 非 16:9 窗口下的坐标映射（关键）

- 实测在 3120×2080 平板上，ArkWeb 全屏视口是 ~1419×946 CSS px；16:9 游戏画面实际是 1424×800、顶部偏移 74。`.game-player__event-layer` 覆盖整个视口，而 `.game-player__video` 才是游戏画面矩形。
- 上游 `bridge.js` 的 `logicalToClient` 用 event-layer 矩形换算 1920×1080 逻辑坐标；页面自身又把事件坐标相对 `.game-player__video`（gameRect）归一化。结果点击「点击进入」等位置时，事件落在画面外/错误位置，自动化一直重复点击但进不了游戏。键盘（Esc）不受坐标影响，所以能生效，这也是最初容易误判的原因。
- 修复：将 `logicalToClient` 改为优先使用 `.game-player__video`（video 或 canvas）的实际 `getBoundingClientRect()`，不存在时回退到 event layer。修复后自动点击标题页成功，DAILY 通过。
- 对手机竖屏/横屏和不同窗口比例同样适用（只要有 `.game-player__video`）。

### 3. 内嵌运行时

- 运行时来源：Python 3.12.16 shared lib + stdlib + `poc/runtime/py312/site` 的 OHOS wheels（numpy 2.5.4、Pillow 12.3.0、OpenCV 5.0.0.93、onnxruntime 1.28.0、RapidOCR 3.8.1、pyclipper、shapely、urllib3、certifi、selenium、psutil 等）。
- **所有 `.so` 都必须放在 HAP 原生库目录**（`libs/arm64-v8a`）。应用沙箱 `filesDir` 里的 `.so` 被 OHOS linker 拒绝（dlopen 失败并崩溃）；纯 Python 与数据文件才解压到 `filesDir/python`。
- hvigor 默认的 strip 会破坏 OHOS wheel `.so` 的 64K LOAD 段对齐，musl 在 `find_sym2` 崩溃（表现为加载 `_bz2/libz` 等崩溃）。`entry/build-profile.json5` 的 `nativeLib.debugSymbol.strip=false` 必须保留。
- Wheel 自带的共享依赖会被重命名成私有 SONAME（`p9*`），避免与系统/其他库冲突；`scripts/build-payload.py` 负责构建 `libs`、payload zip 和 PayloadMeta。
- 应用内 Python 已能导入 numpy/PIL/cv2/onnxruntime/rapidocr 并跑 OCR（600×300 图 9 行）。payload 的 `app/` 里通过 `EMBED_EXTRA_DIR=runtime-extra` 叠进了本应用需要的 `repo/` 与 `harmony/python-bridge/`。

### 4. Python 适配层

- 复用上游 `android_task.run(run_mode="WEBVIEW_CLOUD")`、`AndroidWebCloudController`、`AndroidWebCloudInput` 和全部任务/OCR 代码，不修改上游任务逻辑。
- 宿主契约由 `harmony/python-bridge` 的 HTTP 适配层实现：`/status /probe /eval /capture /navigate /bridge /clipboard /exit /reset`（见 `harmony/HOST-PROTOCOL.md`）。
- `M7A_LIGHT_GAME=1` 时 `m7a_bridge/bootstrap.py` 注入一个云端专用 `module.game` 包（保留真实 `__path__` 以便 `module.game.android_cloud` 等子模块加载），避免在只有云端依赖的内嵌运行时里导入桌面 `module.game.cloud`（psutil/selenium）与 `module.game.local`。该路径已在宿主 Python 与内嵌 Python 中验证（`M7A_LIGHT_GAME=1`）。
- 登录门禁：`/probe` 显示 `loggedIn=true` 才允许开始任务；程序不输入账号密码、不操作登录 iframe。按钮在未登录/引擎未就绪时禁用。
- 安全预设：`DAILY`/`POWER` 默认 `safe=true`，`ROUTINE` 从按钮传入 `safe=true`（不刷体力），`REDEEM` 不消耗体力。这些预设只影响当次任务，不改持久配置。
- 控制接口：`GET /status`、`GET /logs`、`GET/POST /config`、`GET /catalog`、`POST /start {"task":"DAILY","safe":true}`、`POST /pause`、`POST /resume`、`POST /stop` 等，默认绑定 `127.0.0.1:17892`，独立运行时由 `HostConfig.CONTROL_TOKEN` 传入每次启动随机生成的 token（`M7A_CONTROL_TOKEN` 未设置时允许回环无 token 调试）。

### 5. 后续增量改进（相对 2026-12-20）

- **桌面 16:9 视口缩放**：`WebHostLayer.ets` 在 `HIDDEN` / `LIVE_LARGE` / `LIVE_SMALL` / `LIVE_FULL` 模式下保持稳定的 `>=1280×720` 16:9 布局视口，以左上角锚点缩放适配预览槽位（`LOGIN` 模式保持响应式），`bridge.js` 按 `object-fit` 实际内容矩形映射逻辑坐标，并在 `HostRuntime.ets` 记录坐标映射日志便于真机核对。
- **MindSpore Lite NPU OCR 加速**：新增 `entry/src/main/cpp/mslite_ocr.{h,cpp}` 与 `harmony/python-bridge/m7a_bridge/mslite_ocr.py`，融合 uint8 预处理与 C++ 侧 CTC argmax/max 后处理，启用 `b8_160` / `b4_320` 代价感知静态批处理识别（Kirin X90A 6 组用例 `1,281.2 ms` → `765.4 ms`）。
- **随机会话 Token**：`HostConfig.ets` 已为 `17891` 与 `17892` 改为每次启动随机生成 `TOKEN` / `CONTROL_TOKEN`。

## 构建

前置：
- 克隆上游仓库到根目录 `repo/`，并准备 OHOS arm64-v8a Python 3.12 运行时与 wheel site（路径可通过 `PY312_STDLIB`、`HARMONYBREW`、`LLVM_READELF` 环境变量覆盖）；
- 复制 `build-profile.json5.example` 为 `build-profile.json5`，填入自己的签名配置（勿提交到 Git）；
- 准备 `runtime-extra/`（`app/repo` 与 `app/harmony/python-bridge`；脚本会自动同步最新 `harmony/python-bridge/m7a_bridge/`）。

```bash
cd harmony/m7a
# 1) 生成内嵌运行时（libs + python-payload.zip + PayloadMeta）
EMBED_EXTRA_DIR="$PWD/runtime-extra" python3 scripts/build-payload.py
# 2) 构建 HAP（重建 payload 后必须清除 outputs 和 intermediates/package，避免 hvigor 增量打包遗留旧 zip）
rm -rf entry/build/default/outputs entry/build/default/intermediates/package
devecocli check lint
devecocli build
# 3) 校验原生库 LOAD 对齐与 NEEDED 闭包
python3 scripts/verify-hap.py
# 4) 安装/启动
hdc -t <hdc-target> install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc -t <hdc-target> shell aa start -a EntryAbility -b com.littlezhuxzz.march7thassistant
```

首次启动会解压 payload（数十 MB），随后启动内嵌 Python；UI 悬浮条会显示启动进度。安装/权限与签名注意：调试 profile 仅覆盖签入 `device-ids` 的测试设备；换手机/正式发布需使用你自己的开发者账号、正式 `bundleName` 与对应签名。

## 证据与验证限制

- 独立 HAP 的 DAILY 证据：`evidence/final-run/status.json`（`task.state=succeeded`、`summary=每日实训活跃度 500/500`、`elapsed_s≈78`）、`logs.json`、`02-daily-done.jpg`；`status-after-cold-restart.json` 证明冷启动后引擎与登录态仍在。
- 独立 HAP 的 ROUTINE safe 证据：`evidence/final-run/routine-safe/status.json`（`task.state=succeeded`、步骤 兑换码/活动/日常领奖/每日实训 均 succeeded、耗时 243.2 秒）、`logs.json`、`ui-routine-done.jpg`。
- 在此之前，宿主 Python 3.12 与同一宿主 HAP 也已跑通 DAILY（两次）；`analysis/python-adapter.md`、`harmony/python-bridge/evidence/real-run/` 有完整日志。
- 未验证：独立「清体力」与独立「兑换码」按钮、手机横竖屏、正式签名与账号切换、应用后台时的自动暂停/停止、不同游戏/账号/弱网。

## 已知问题

- HAP 体积约 266.6 MiB / 279.5 MB（`279,543,835` 字节；未 strip 的 wheel 原生库 + OCR 模型 + CPython + 品牌立绘）；可裁掉 numpy 测试、非移动 OCR 模型、重复依赖等。
- 日志中出现 `i18n 缺失翻译`/英文日志，因未打包 `polib` 或预编译 `.mo`；不影响任务。
- **hvigor 增量打包坑**：更新 `entry/libs/arm64-v8a/python-payload.zip` 后，hvigor 的 `Add incremental package command for libs` 可能沿用旧 HAP 里的 zip，导致运行旧 Python 代码；构建前应先清理 `entry/build/default/outputs` 与 `entry/build/default/intermediates/package`。
- 当前设备 shell 无 `curl`，真机脚本排查端口时需用 `hdc fport tcp:27891 tcp:17891` / `tcp:27892 tcp:17892` 转发至宿主机。
- 本次重构已加入前后台自动暂停（`POST /pause` + `releaseInputsSafe`）与离开超过 3 分钟自动停止；但真实云游戏中的暂停/恢复与 `POWER` 尚未实机回归。
- `17891` 与 `17892` 端口已通过 `HostConfig.ets` 改为每次启动随机生成会话 Token，并仅绑定本机回环地址。
- 官方云游戏页面内部结构/ToS 风险与 GPL-3.0 分发要求依旧适用。
