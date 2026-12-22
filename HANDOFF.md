# 交接文档：March7thAssistant 鸿蒙云游戏自动化（独立 HAP）

**交接时间**：2026-12-20（Asia/Shanghai）  
**工作目录**：`/storage/Users/currentUser/march7thassistant-hmos`  
**当前目标**：把 `github.com/moesnow/March7thAssistant` 移植到鸿蒙，做到「云·星穹铁道」官方网页版自动化；**最终形态必须是完全独立的 HAP**，采用 HarmonyOS 7（API 26）开发标准并对齐上游 Android 移动端界面与配置。

> **先读这 4 个文件**：根目录 [README.md](README.md)（当前成果与限制）、本文件、[harmony/m7a/README.md](harmony/m7a/README.md)（最终工程/构建细节）、[notes/python-embed.md](notes/python-embed.md)（内嵌 CPython 的原理与坑）。`FEASIBILITY.md`、`harmony/ARCHITECTURE.md`、`analysis/*.md` 是早期阶段/探针的详细分析，部分状态已过时，以 README 和本文件为准。

---

## 0. 一句话现状

**已完成 HarmonyOS 7（API 26）空间化 UI（Spatial UI + 沉浸光感 + UIDesignKit HDS）重写 + Python 桥接配置/目录接口升级，并已打包安装到 MatePad Edge 完成真机界面与接口验收**：

- **空间化 UI 重写（@ComponentV2 + @ObservedV2/@Trace + @kit.UIDesignKit）**：
  - 宽屏（≥600vp）：已移除侧边栏，统一使用与窄屏一致的透明悬浮玻璃 `HdsTabs` 底栏（`BottomTabBarStyle` + `barFloatingStyle` + `hdsMaterial.MaterialType.ADAPTIVE`）置于右下角（进入 `HdsNavDestination` 详情页自动隐藏，返回自动恢复）；“长夜”彩蛋 5 连击入口移至设置页「关于」图标；
  - 窄屏（<600vp）：官方 `HdsTabs`（`BottomTabBarStyle` + `adaptToHandedness: true` + 运行态 `miniBar` 悬浮胶囊，待手机真机验证）；
  - 沉浸光感标题栏与弹窗：`HdsNavigation`/`HdsNavDestination` 使用 `ScrollEffectType.GRADIENT_BLUR` + `hdsMaterial.MaterialType.ADAPTIVE`，通过 `ThemeModels.createTitleBarStyle(palette)` 显式设置 `originalStyle`/`scrollEffectStyle` 前景对比度，保证浅色深字暗图标、深色白字亮图标且玻璃圆形底维持半透明；弹窗采用 API 26 `uiMaterial.ImmersiveMaterial`（`THICK`, `interactive: true`）磨砂玻璃 `bindSheet` 与原生 `promptAction.showDialog`/`showToast`；
  - 分层画布与组件：浅色 `#F1F3F5` / OLED 纯黑 `#000000` / 长夜 `#09080F` 无边框分层设计、`TabSegmentButtonV2`、`SubHeaderV2`（`.margin({ left: -12 })` 与卡片齐平）、原生 `Search`、`EntryAbility` 冷启动调用 `applyThemeColorMode`。
- **Python 控制桥接升级（`harmony/python-bridge/`，28/28 单测通过）**：新增 `GET/POST /config`（108 项设置 + 14 项进度键）、`GET /catalog`（6 类副本过滤 `"无"` + 107 位角色）、`POST /pause` `reason`、`task.error_code` 与持久化进度同步，已同步至 `runtime-extra/` 并打入 HAP（`python-payload.zip` `65,662,572` 字节）。
- **真机验收（MatePad Edge，零崩溃）**：`devecocli check lint` **0 Errors / 0 Warnings**、`verify-hap.py` `OK`、`devecocli log --crash --bundle-name com.hm.hsrguide` 无崩溃日志；`17891/status`（`Bridge 2026.12.1` / `document-start`）、`17892/config` 108 项往返读写还原、`17892/catalog`（6 类 + 107 角色）、浅色/OLED 深色全宽首页与设置、右下角透明悬浮玻璃 `HdsTabs` 底栏（切页与主题切换保持选中态、详情页自动隐藏）、任务 2 列网格、清体力详情、日志/常见问题、磨砂玻璃 `bindSheet` / 对话框及官方登录覆盖层齐平渲染均已截图核验。
- **上一版真实云游戏闭环**：`DAILY`（78.1s）与 `ROUTINE safe=true`（243.2s）均已跑通；本次重构未触发 `POWER`（消耗开拓力）且未重跑真实云游戏任务，也未连接手机验证 `<600vp` 窄屏 `HdsTabs`/`miniBar`。

---

## 1. 用户要求与交互注意

- 用户要的是**完全独立 HAP**，不接受「HAP + 本机 Python 辅助服务」作为最终形态；由本会话已经实现。
- 用户希望**考虑手机适配**；当前只做了手机可安装声明/自适应面板，**没有手机真机验证，也没有强制横屏**。
- **需要登录时必须提醒用户本人操作**：官方页面登录框由用户自己扫码/验证码登录，**从未接触账号密码**。不要让用户把密码/验证码发到聊天里。
- **登录前绝不点击「开始游戏/点击进入」**；自动化在 `/probe` 显示 `loggedIn=true` 前只轮询。用户账号目前有 600 分钟免费云游戏时长。
- **消耗游戏资源的操作先问用户**：「清体力」会真实消耗开拓力并使用默认副本/队伍（目前 App 没有副本/队伍设置 UI），用户尚未明确同意；「每日实训」「日常（不刷体力）」「活动」「兑换码」不消耗体力和燃料。
- 用户常用中文，偏好直接推进和看结果，不喜欢反复确认琐事；登录这类需要本人操作的事要提前说明「要做什么、要等多久」。
- 当前用户账号的云游戏登录态：最近一次检查（21:15 前后）应用已在后台、控制端口不可达；重新唤起后曾看到 `signed_in_lobby` 已登录大厅。若显示未登录，让用户在 App 页面里手动登录一次。
- 自动化云游戏可能违反米哈游 ToS 并带来账号风险；代码为 **GPL-3.0**。仅建议个人自用，不要对外分发/商业化。

---

## 2. 设备、环境与当前部署状态

| 项目 | 值 |
|---|---|
| 设备 | HUAWEI MatePad Edge，型号 QXS-W10，HarmonyOS 7.0.0.130 / API 26，aarch64，3120×2080 |
| hdc | `/storage/Users/currentUser/.harmonybrew/bin/hdc -t 127.0.0.1:45037`（无线调试回环地址；如失联需重新 `hdc tconn`） |
| App | 应用名「三月七小助手」，**当前包名 `com.littlezhuxzz.march7thassistant`**（已重签构建安装到平板，旧包 `com.hm.hsrguide` 已卸载；包名变更后沙箱独立，首次使用需重新手动登录云·星穹铁道） |
| 可交付 HAP | `dist/m7a-2.0.0-dev-signed.hap`（= `harmony/m7a/dist/m7a-2.0.0-dev-signed.hap`），`279,543,835` 字节（约 266.6 MiB / 279.5 MB），sha256 `ba45d8c5530fb19efeb1d910dc06ebcaa1c85dd2048310618116a9eb665b58bb` |
| 正式工程 | `harmony/m7a/`（独立 App：ArkTS + NAPI + 内嵌运行时 + UI） |
| 其他设备 | 截至 21:15 未连接手机；`com.dshremote.app` 探针已卸载；`com.hm.hsrguide`（最终 App）保留 |

**当前 App 状态**：HAP 已安装；应用在后台时 17891/17892 端口不会响应，这是正常的（宿主服务随 App 生命周期启停）。用 `aa start -a EntryAbility -b com.littlezhuxzz.march7thassistant` 唤起后，等 5–10 秒（冷启动约需解压/启动）再访问。最后确认的登录态是已登录大厅；最后的任务结果保存在内存/Python 中（重启后 `/status` 可能回到 idle）。

---

## 3. 运行手册（Commands）

### 3.1 唤起、检查健康

```bash
HDC="/storage/Users/currentUser/.harmonybrew/bin/hdc -t 127.0.0.1:45037"
$HDC shell 'aa start -a EntryAbility -b com.littlezhuxzz.march7thassistant'
sleep 6

# ArkWeb 宿主（17891，需要 token）
curl -sS -H 'X-M7A-Token: m7a-hostlab-dev-token-20261220' http://127.0.0.1:17891/status

# 内嵌 Python 控制服务（17892，仅回环、无 token）
curl -sS http://127.0.0.1:17892/status
```

判定「可开始」：Python `/status` 里 `state=idle`、`ready=true`、`login.logged_in=true`；宿主 `/status` 里 `bridgeReady=true`。若 `/probe` 是 `login`/未登录，让用户在 App 页面手动登录。

### 3.2 用控制接口启动/停止任务（App 在前台时）

```bash
# 开始任务；task 支持 DAILY / POWER / ROUTINE / REDEEM / ...；safe=true 使用安全预设
curl -sS -X POST -H 'Content-Type: application/json' \
  -d '{"task":"DAILY","safe":true}' http://127.0.0.1:17892/start

curl -sS http://127.0.0.1:17892/status    # task.state / steps / summary / logs
curl -sS 'http://127.0.0.1:17892/logs?since=0&tail=200'
curl -sS -X POST -d '{}' http://127.0.0.1:17892/stop
```

UI 操作路径：

1. 启动「三月七小助手」，官方页加载后，左下角悬浮条显示状态；未登录时显示「请先登录云·星穹铁道 · 点此查看说明」。
2. 在页面登录成功 → 悬浮条显示「已登录云游戏大厅 · 打开任务面板」。
3. 点击悬浮条打开任务面板（全屏底部面板，日志最新在上）；按钮：
   - **每日实训**（DAILY，safe=true）——已实测通过。
   - **清体力**（POWER，safe=true：不烧燃料/后备开拓力，但会消耗开拓力）——**未实测，先获得用户同意**。
   - **日常（不刷体力）**（ROUTINE，safe=true）——已实测通过。
   - **兑换码**（REDEEM）——未单独测试；ROUTINE 里的兑换码步骤已通过。
4. 运行时面板可收起看画面；任务结束自动停止串流回大厅。运行期间 App 必须保持前台/亮屏。

> 注意：不要同时运行 UI 触发和外部 `curl /start`；同一时间仅一个任务。面板收起时点击左下角悬浮条可重新打开；面板打开时点「收起」或点背景关闭。用 `uitest` 点 UI 时注意 `uitest uiInput click x y` 屏幕物理坐标，按钮实际位置以 `uitest dumpLayout -p /data/local/tmp/x.json` 再 `hdc file recv` 解析为准（面板打开时按钮的 y 约 1050–1150，视布局而定）。

### 3.3 日志与调试

```bash
# Python 控制服务的日志（结构化，含步骤）
curl -sS 'http://127.0.0.1:17892/logs?since=0&tail=300'

# App 沙箱文件（hdc shell 可读 alias 路径）
# /data/app/el2/100/base/com.littlezhuxzz.march7thassistant/haps/entry/files/{py-status.json,py-console.log,host.log,data/}
$HDC shell 'tail -50 /data/app/el2/100/base/com.littlezhuxzz.march7thassistant/haps/entry/files/py-console.log'
$HDC shell 'ls -la /data/app/el2/100/base/com.littlezhuxzz.march7thassistant/haps/entry/files/'

# 宿主接口文档与调试：/logs、/probe、/eval、/bridge、/capture（见 harmony/HOST-PROTOCOL.md）
curl -sS -X POST -H 'X-M7A-Token: m7a-hostlab-dev-token-20261220' -H 'Content-Type: application/json' \
  -d '{}' http://127.0.0.1:17891/probe
```

宿主 `host.log`、`harmony/HOST-PROTOCOL.md` 里有 `/capture` 响应头、错误码与调试方法。常见错误：`409 webview_no_frame`（无 `.game-player__video` / 未进入游戏）、`504 capture_timeout`、`502 capture failed`、`webview_not_logged_in`。

---

## 4. 架构与数据流（交接给下一位 agent 的心智模型）

```text
一个 HAP 进程（com.littlezhuxzz.march7thassistant「三月七小助手」）
├─ ArkUI 页面（entry/src/main/ets/pages/Index.ets）
│    ├─ Web 组件：官方云游戏页（全屏，桌面 Windows Chrome UA）
│    ├─ 悬浮条 + 任务/日志面板（轮询 17892）
│    └─ bootstrap：首次解压 python-payload.zip → 启动内嵌 CPython
├─ ArkWeb 宿主（entry/src/main/ets/host/*）
│    ├─ 文档起点注入 host-listener.js + bridge.js（上游 bridge.js 的修复副本）
│    ├─ 本机 HTTP API 127.0.0.1:17891（X-M7A-Token）
│    └─ 页面状态/抓帧/输入：/probe /eval /capture /bridge ...
├─ 内嵌 CPython 3.12（entry/src/main/cpp/napi_init.cpp + libs/arm64-v8a）
│    ├─ libpython3.12.so.1.0 + 全部扁平化扩展 .so（HAP 原生库目录）
│    ├─ stdlib/site 解压到 filesDir/python
│    └─ 启动 harmony/python-bridge/run_cloud.py serve（17892）
└─ 共享 March7thAssistant 代码（payload 的 app/repo）
     └─ android_task.run(WEBVIEW_CLOUD) → AndroidWebCloudController / 任务 / OCR
```

**启动流程**：

1. `HostRuntime.init/ensureStarted` 启动 17891 服务。
2. `Index.aboutToAppear` 开始每秒轮询 `17892/status`，并调用 `bootstrapRuntime()`。
3. `ensurePayload()` 对比 `filesDir/python/.payload-id` 与 `PAYLOAD_ID`；不匹配则用 `zlib.decompressFile(libDir/python-payload.zip, filesDir/python)` 解压（首次约数秒，解压完写入 marker）。
4. `startPython(filesDir, filesDir/python/app/harmony/python-bridge/run_cloud.py, envJson)` 启动内嵌 CPython 的常驻 `serve`。环境变量见 §5.3 / `harmony/m7a/README.md`。
5. Python 控制服务启动后，UI 显示引擎就绪，按钮根据登录/就绪状态启用。
6. 任务：Python 通过 17891 调宿主，宿主对页面桥接；任务结束 `finish_run` 调用 `stopGame` 退出串流，回大厅。

**关键端口/令牌**（仅本机回环）：

- 宿主 `127.0.0.1:17891`，token `m7a-hostlab-dev-token-20261220`（`X-M7A-Token`；当前固定开发值，正式发布前应替换/随机化）。
- Python 控制 `127.0.0.1:17892`，无 token（仅回环）。
- 如果 App 在后台，两个端口都不可达；回前台后恢复。

---

## 5. 源码地图与构建/修改指南

### 5.1 最终工程 `harmony/m7a/`

| 路径 | 作用 |
|---|---|
| `entry/src/main/ets/pages/Index.ets` | 最终 App 主页面：Web、悬浮条、任务面板、日志、内嵌 Python 启动/解压、轮询控制接口 |
| `entry/src/main/ets/common/ControlClient.ets` | 17892 HTTP 客户端（status/start/stop 的类型与请求） |
| `entry/src/main/ets/host/` | ArkWeb 宿主（HostConfig/HostServer/HostRuntime/HostHttp/HostLog），由 host-lab 整理而来 |
| `entry/src/main/ets/entryability/EntryAbility.ets` | 窗口最大化/全屏/亮屏、生命周期里启动/停止宿主服务 |
| `entry/src/main/ets/payloadmeta/PayloadMeta.ets` | **生成文件**：payload id，由 `scripts/build-payload.py` 重写 |
| `entry/src/main/cpp/` | NAPI：`napi_init.cpp`、`CMakeLists.txt`、vendored Python 3.12 头文件、`types/libentry/index.d.ts` |
| `entry/libs/arm64-v8a/` | **构建产物**：`libpython3.12.so.1.0`、`libintl`、扁平扩展/依赖（含 `p9*` 私有 SONAME）、`python-payload.zip`（约 66 MB，内含 3990 文件） |
| `entry/src/main/resources/rawfile/bridge.js` | 上游 bridge.js 副本 + 坐标修复（见 §6） |
| `entry/src/main/resources/rawfile/host-listener.js` | 文档起点注入：WebMessagePort/帧通道 + pointer/keyboard-lock 权限 shim |
| `entry/src/main/module.json5` | 权限：`INTERNET`、`LOCK_WINDOW_CURSOR`；deviceTypes phone/tablet/2in1 |
| `runtime-extra/` | **需要同步更新**的打包素材：`app/repo`（上游拷贝）+ `app/harmony/python-bridge`（适配层拷贝） |
| `scripts/`、`src-python/` | 从 `poc/embed-probe` 复制的 payload 构建/引导/校验脚本 |
| `dist/`、`evidence/` | HAP 备份与最终验证证据 |
| `entry/build-profile.json5` | 关键：`externalNativeOptions`、`nativeLib.collectAllLibs=true`、**`nativeLib.debugSymbol.strip=false`** |
| `entry/oh-package.json5` | `"libentry.so": "file:./src/main/cpp/types/libentry"` |

### 5.2 payload 内容与两个事实来源

- `harmony/m7a/runtime-extra/app/repo/` = 上游 `repo/` 的**云游戏所需拷贝**（`module/ tasks/ utils/ assets/{config,images,model,locales,touch_720,scripts}/ Android/app/src/main/python/android_task.py LICENSE`；约 35 MB）。它**不是符号链接**；修改上游后必须重新 sync，否则 App 内跑的仍是旧代码。
- `harmony/m7a/runtime-extra/app/harmony/python-bridge/` = `harmony/python-bridge/` 的拷贝（`run_cloud.py`、`m7a_bridge/`、README；不含 tests/evidence/state）。
- `harmony/python-bridge/` 和 `repo/` 是开发源；最终 App 运行的是 `runtime-extra/` 里的副本。**改任何 Python 逻辑/任务/配置后，重新 sync runtime-extra，再重跑 payload 构建**。
- `harmony/m7a/src-python/`、`scripts/` 只在构建时用；`embed_bootstrap.py` 被放进 payload 的 site-packages，阶段脚本和 `runtime-extra` 叠进 payload 的 `app/`。
- `harmony/m7a/entry/src/main/ets/payloadmeta/PayloadMeta.ets` 与 `entry/libs`、`python-payload.zip` 都是构建生成物，不要手改。

### 5.3 构建命令（已验证）

```bash
cd /storage/Users/currentUser/march7thassistant-hmos/harmony/m7a

# 1) 重建内嵌运行时（libs + python-payload.zip + PayloadMeta）；必须在修改 runtime-extra 或适配层后运行
EMBED_EXTRA_DIR="$PWD/runtime-extra" python3 scripts/build-payload.py

# 2) 构建 HAP（rebuild payload 后务必清 outputs 与 intermediates/package，避开 hvigor 增量打包旧 zip 的坑）
rm -rf entry/build/default/outputs entry/build/default/intermediates/package
export PATH=/storage/Users/currentUser/.harmonybrew/bin:$PATH
export COMMAND_LINE_TOOL_PATH=/data/service/hnp/hmos-clt.org/hmos-clt_1.0.0
/storage/Users/currentUser/npm/bin/devecocli check lint
/storage/Users/currentUser/npm/bin/devecocli build

# 3) 校验 HAP 原生库对齐/闭包（应输出 OK）
python3 scripts/verify-hap.py

# 4) 安装/启动
HDC="/storage/Users/currentUser/.harmonybrew/bin/hdc -t 127.0.0.1:45037"
$HDC install -r entry/build/default/outputs/default/entry-default-signed.hap
$HDC shell 'aa start -a EntryAbility -b com.littlezhuxzz.march7thassistant'
```

- 当前环境的 `devecocli` 必须用上面的 npm 版本（`/storage/Users/currentUser/npm/bin/devecocli`）并设置 `COMMAND_LINE_TOOL_PATH`；直接 `devecocli`（harmonybrew 1.3.1-stable）会报找不到 DevEco Studio。
- 首次启动要解压 payload；重新安装后首次启动也一样。`python-payload.zip` 的 payload id 改变时 App 会清空 `filesDir/python` 重新解压（保留 `filesDir/data`）。
- 构建环境：Python 3.12.16（`~/.harmonybrew/opt/python@3.12/bin/python3.12`，另 python@3.14 也有）、OHOS cp312 wheels 在 `poc/runtime/py312/site`、PyPI 镜像 `https://pypi.cnb.cool/OpenHarmonyPCDeveloper/pypi/-/packages/simple`。**不要用 musllinux 通用 wheel 替代 OHOS wheel**（缺 `.note.ohos.ident`，dlopen 报 Permission denied）。
- `src-python/` 里 NAPI 环境变量：见 `harmony/m7a/README.md`；最终 App 当前传入：
  `M7A_DATA_DIR=<files>/data`、`M7A_HOST_URL=http://127.0.0.1:17891`、`M7A_HOST_TOKEN=<HostConfig.TOKEN>`、`M7A_CONTROL_PORT=17892`、`M7A_WORKSPACE=<files>/python/app`、`M7A_LIGHT_GAME=1`、`M7A_ECHO_LOG=0`、`M7A_PRELOAD_OCR=1`。
- 开发 token 在 `entry/src/main/ets/host/HostConfig.ets`（`TOKEN='m7a-hostlab-dev-token-20261220'`）；改它要同步 Python 侧环境变量（Index.ets 已引用 `HostConfig.TOKEN`，会自动跟）。

### 5.4 外部开发/验证工程（不是最终交付）

| 路径 | 内容 |
|---|---|
| `harmony/python-bridge/` | 共享 Python 到宿主 HTTP 的适配层；27 个 pytest 测试通过；`run_cloud.py` 可直接在宿主 Python 3.12 跑；**真机最终 App 用的是它的 runtime-extra 副本** |
| `poc/embed-probe/` | CPython 嵌入探针（libpython/NAPI/payload/ELF 重命名/验证脚本的原始诞生地）；`notes/python-embed.md` |
| `harmony/host-lab/` | ArkWeb 宿主探针 HAP（57/57 curl 检查、HOST-PROTOCOL 的原始实现）；最终 App 的宿主代码源自它；**已不再安装** |
| `poc/arkweb-probe/` | 最初的 ArkWeb 探针，证明页面加载、bridge 注入、WebMessagePort/ArrayBuffer、captureFrame |
| `poc/login-session/` | 2026-12-20 18:01 在**海泰浏览器（Chromium 132）**里用户登录后的真实游戏阶段验证：`RESULTS.md`、`ingame-frame.jpg`、`after-esc.jpg` 等。它证明桥/真实帧/合成 Esc 可行；ArkWeb 的对应验证在最终 App 内完成 |
| `poc/device/` | 早期浏览器/CDP/uitest 能力验证、browser-relay 不可用、海泰 CDP 备用路径、后台行为等 |
| `poc/runtime/` | Python 3.12/OHOS wheels 测试与 OCR 基准；`py312/site` 是最终 payload 的依赖源 |
| `analysis/` | 可行性阶段的 4 份详细报告（架构/能力/设备/Python 运行时）；**状态是 12-20 早些时候的，后续已被实现超越** |
| `FEASIBILITY.md` | 最初可行性报告（历史）；当前实现见根 README |

---

## 6. 调通过程中最关键的问题与修复（务必保留）

### 6.1 ArkWeb pointer/keyboard-lock 权限（用户看到的提示）

- 现象：用户提示「浏览器没有键盘鼠标权限」；页面自动化反复检测到「点击进入」却不进游戏。
- 原因：云游戏页面 `lock-permission-store` 检查 `navigator.permissions.query({name:'pointer-lock'|'keyboard-lock'})`；ArkWeb 7.0.0.117 即使声明 `ohos.permission.LOCK_WINDOW_CURSOR` 也返回 `denied`，页面弹出阻塞性权限对话框。
- 修复：
  - `entry/src/main/module.json5`：加 `ohos.permission.LOCK_WINDOW_CURSOR`。
  - `entry/src/main/resources/rawfile/host-listener.js`：在文档起点对 `pointer-lock` / `keyboard-lock` 查询做最小 shim：原生 `granted`/`undefined` 原样通过，其他（`denied`/`prompt`/异常）返回一个 `granted` 的 PermissionStatus 形状；**其他权限名不改**（如 geolocation 仍为 denied）。只作用于官方 origin。
  - 页面内合成 DOM 事件不需要真实 pointer lock；此修复只解除门禁。

### 6.2 非 16:9 窗口下的坐标映射（真正让自动点击生效的修复）

- 现象：权限修好后，页面仍停在大厅标题「点击进入」，自动点击无效果。
- 原因：平板全屏 ArkWeb 视口约 1419×946 CSS，而 16:9 游戏画面是 1424×800、顶部偏差 74。`.game-player__event-layer` 铺满视口，`.game-player__video` 才是游戏画面矩形。上游 `bridge.js` 的 `logicalToClient` 用 event-layer 矩形换算 1920×1080 逻辑坐标，而页面自己对事件坐标按视频矩形（gameRect）归一化，导致点击落到游戏画面外/错误位置；键盘 Esc 不依赖坐标所以能生效。
- 修复：`harmony/m7a/entry/src/main/resources/rawfile/bridge.js` 的 `logicalToClient` 优先用 `.game-player__video` 的 `getBoundingClientRect()`（video 或 canvas 都支持），无视频时回退 event layer。修复后自动点击「点击进入」成功，DAILY 通过。
- 这是手机上同样重要的修复；**不要为了图省事把 event-layer 全屏假设改回去**。

### 6.3 内嵌 CPython 运行时

- HAP 原生库目录可以加载 `.so`；**应用沙箱 `filesDir` 下的 `.so` 被 OHOS linker 拒绝**（`check ns accessible failed` / 随后 SIGSEGV）。所有原生库必须在 `entry/libs/arm64-v8a`；只有纯 Python/数据文件放 `filesDir/python`。
- **hvigor strip 会破坏 OHOS wheel `.so` 的 64K LOAD 段对齐**（尤其 `.note.ohos.ident` 段），musl 在 `find_sym2` 崩溃，表象是加载 `_bz2/libz` 崩溃。必须保留 `entry/build-profile.json5` 的 `nativeLib.debugSymbol.strip=false`。不要手动 strip `entry/libs`。
- wheel 自带共享依赖被重命名为 `p9*` 私有 SONAME、去除 RPATH；`scripts/build-payload.py` / `elf_rename.py` 负责；用 `scripts/verify-hap.py` 验证 NEEDED 闭包与 LOAD 对齐。
- 不要把 `.so` 拷到 `filesDir` 试图加载；不要绕过 `_LibDirFinder`（`embed_bootstrap.py`）。
- psutil：宿主 Python 的 OHOS 构建在 `sys.platform=linux` 下会失败；`embed_bootstrap` 会预置 `psutil._common.OHOS=True`，且适配层的 `install_psutil_shim` 会变成 no-op。最终 App 用 `M7A_LIGHT_GAME=1` 绕过桌面 `module.game`（psutil/selenium）依赖；**不要关闭这个变量**，否则内嵌运行时可能导入失败。
- `run_cloud.py serve` 是长驻脚本；NAPI `startPython` 后不要调用 `runPython`/`stopPython`（会 finalize，不能在同一进程重启）。控制用 17892 HTTP。
- 本 App 里 `M7A_EMBED`/host URL/token 由 `Index.ets` 传入；`M7A_PY_SITE` 不需要（payload 内 site 已在 sys.path）。
- 详细原理、失败模式、payload 结构见 `notes/python-embed.md` §5/§8。

### 6.4 Python 适配层 / 宿主契约

- Python 复用 `android_task.run(WEBVIEW_CLOUD)`、`AndroidWebCloudController`、`AndroidWebCloudInput`、全部任务与 OCR 代码；适配层只提供 `web_host`（HTTP）和 `bridge`（日志/进度/步骤/取消）。`/status /probe /eval /capture /navigate /bridge /clipboard /exit /reset` 的语义、错误码和 /capture 响应头见 `harmony/HOST-PROTOCOL.md` 与 `harmony/python-bridge/README.md`。
- 安全预设：`DAILY`/`POWER` 默认 `safe=true`；`ROUTINE` 在 UI 中显式传 `safe=true`（不刷体力）；`REDEEM` 不需要体力。`safe=true` 的 ROUTINE 只跑 兑换码/活动/日常领奖/每日实训。**执行 POWER 前请再次确认用户意愿**。
- 登录门禁：Python 只轮询 `/status`+`/probe`；`loggedIn=true` 才允许开始；绝不操作登录 iframe。登录 iframe 是跨域全屏弹层，自动化不注入它。
- 启动/重连边界：宿主服务随 HAP 前后台启停；若 App 在后台，`/status` 会超时，回前台后恢复。**未实现后台任务自动暂停/释放输入/断点续跑**；运行中切走 App 可能让任务失败或卡住，务必提醒用户保持前台。测试时曾出现 App 后台后控制端口超时、回前台恢复且任务结果保留的情况；不代表任务中切断安全。
- 页面启动/队列/首帧/标题点击/退出串流由共享控制器处理（`_wait_for_webcloud_game_ready` 会用模板 `assets/images/screen/click_enter.png` 自动点击标题页）。真实帧抓取来源可能 CANVAS 或 VIDEO，均支持。
- 日志里 `i18n 缺失翻译`/英文属已知问题（payload 没 `polib`/未编译 `.mo`），不影响功能。

### 6.5 测试时不要做的事

- 不要在任务运行时重装/卸载 App 或强行杀进程；先通过 `/stop` 停止任务。
- 不要在用户未确认时执行 POWER（消耗开拓力）。
- 不要重置 `~/.ohos/config` 签名材料/删除其它项目；
- 不要删除 `harmony/m7a/runtime-extra`；它是打包源。
- 不要把用户 Cookie/登录凭据导出或写到聊天；App 登录态存在沙箱内。
- 不要关闭 `LOCK_WINDOW_CURSOR`、`strip:false`、`M7A_LIGHT_GAME=1`。
- 云游戏页面内部使用 Vue/Pinia/云 SDK 内部状态；改版本或改页面时任何 UI 变化都可能破坏任务，验证时优先看 `/probe`、抓帧和日志。

---

## 7. 已验证 / 未验证（准确清单）

**已验证（在最终独立 HAP 内，除非注明）**

- 独立 HAP 安装、启动、内嵌 Python 运行、payload 解压、冷启动；无外部 Python 进程。
- 真实远程页面加载、登录手动完成、自动进入游戏、标题页点击、进入可操作界面。
- `DAILY safe`：两次成功，最后一次 78.1 秒；证据 `harmony/m7a/evidence/final-run/{status.json,logs.json,02-daily-done.jpg,status-after-cold-restart.json}`。
- `ROUTINE safe`：243.2 秒成功；步骤 兑换码/活动/日常领奖/每日实训 全部 succeeded；证据 `harmony/m7a/evidence/final-run/routine-safe/{status.json,logs.json,ui-routine-done.jpg}`。
- 冷启动（force-stop→start）后内嵌 Python 启动且登录态保持。
- 真实 1920×1080 帧抽取；耗时可接受（单帧约 0.09–0.16s 取帧，OCR 约 1–2s/次，具体视画面）。
- 任务结束自动停止云游戏串流并回到大厅。
- 宿主登录页阶段：57/57 curl 测试、host-lab 探针；真实游戏阶段：Chromium 132 浏览器（`poc/login-session/RESULTS.md`）和 ArkWeb 最终 App 均通过。
- Python 适配层 27 个测试通过（mock/真实共享入口）；embed 探针证据。

**未验证 / 待办**

1. **清体力（POWER）真机**：会真实消耗开拓力；需用户明确同意及确认默认副本/队伍，或者后续加设置界面。未运行。
2. **独立「兑换码」按钮**：未单独触发；但 ROUTINE 中的兑换码步骤已 succeeded。
3. **手机真机**：未连接。需检查当前 profile 的第二个 UDID 是否就是用户手机，或用自己华为开发者账号重新签名；需要改 bundleName/包名、可能验证手机横屏布局与 ArkWeb 在手机的渲染。建议在 EntryAbility 里对 `deviceInfo.deviceType === 'phone'` 调用 `setPreferredOrientation(window.Orientation.LANDSCAPE)`，本次**未实现**。
4. **设置 UI**：无副本/队伍/体力计划/兑换码配置界面；按钮走安全预设。
5. **后台行为**：未做运行中后台自动暂停/释放输入；已知前台要求。
6. **HAP 体积**：约 229 MB（240,441,545 B 构建产物 / dist 229MB 显示），包含未 strip 的 wheel 库与 OCR 模型；可裁剪。
7. **登录持久化**：冷启动一次验证保留；长时间/重装/换网络后的会话 Cookie 行为未覆盖。
8. **手机/其他设备安装签名**：当前 `com.hm.hsrguide` 的调试 profile 来自旧项目；不能分发。
9. **弱网/排队/断线重连/时间耗尽**等真实异常路径未系统测试；共享控制器有对应逻辑但实机未覆盖。
10. **多账号**、切换云游戏账号、定时任务、推送等桌面功能未做。

---

## 8. 签名与手机适配（下一步关键路径）

当前签名：

- `build-profile.json5`（已忽略，见 `build-profile.json5.example`）已于 2026-12-22 通过 `devecocli signature generate --product default` 为 `com.littlezhuxzz.march7thassistant` 重新生成调试证书与 profile（覆盖当前连接的测试平板；UDID/团队 ID/材料路径不写入公开仓库）。
- 平板上的旧包 `com.hm.hsrguide` 已卸载，新包 `com.littlezhuxzz.march7thassistant` 已安装并验证启动（内嵌 Python 与 ArkWeb 宿主 `/status`、`/probe` 正常）；由于包名变更导致沙箱独立，原有云游戏登录态与 `config.yaml` 不会迁移，需在新 App 内手动重新登录一次。
- 如后续要在手机等其他设备安装调试：连接设备后重新运行 `devecocli signature generate --product default`（或使用 `--udid <phone-udid>:phone` 注册设备 UDID），再执行 `devecocli build` 与安装。
- 若直接用当前 profile 在手机安装：连接手机 `hdc` 后先 `hdc shell bm get --udid` 核对是否与本地 profile 中的第二个 UDID 一致；如果 profile 不含该 UDID，`hdc install` 会失败（签名/profile 不含设备）。
- 手机安装后先验证：ArkWeb 加载页面与登录、`/probe`、`/capture` 实际帧分辨率；再考虑横屏锁定、面板高度和触控；`deviceTypes` 已含 phone，`HostRuntime` 对 `window.maximize()` 失败（801）有容错。
- 当前 `com.dshremote.app` 探针已卸载；`com.hm.hsrguide` 是最终 App，建议保留给用户继续测试，不要随意卸载。

---

## 9. 关键证据/文档索引

- 交付说明/截图：[README.md](README.md)、[harmony/m7a/README.md](harmony/m7a/README.md)
- 每日实训证据：`harmony/m7a/evidence/final-run/status.json`、`logs.json`、`02-daily-done.jpg`、`status-after-cold-restart.json`
- 日常（不刷体力）证据：`harmony/m7a/evidence/final-run/routine-safe/status.json`、`logs.json`、`ui-routine-done.jpg`
- 内嵌 CPython 原理/踩坑：`notes/python-embed.md`；源代码 `poc/embed-probe/`
- 宿主 HTTP 协议：`harmony/HOST-PROTOCOL.md`；宿主探针证据 `harmony/host-lab/evidence/`
- Python 适配层：`harmony/python-bridge/README.md`、`analysis/python-adapter.md`、`harmony/python-bridge/evidence/`
- 早期游戏阶段浏览器验证：`poc/login-session/RESULTS.md` 与 `ingame-frame.jpg`、`after-esc.jpg`
- 可行性阶段分析（历史）：`FEASIBILITY.md`、`analysis/android-webcloud-architecture.md`、`analysis/harmonyos-capabilities.md`、`analysis/device-poc.md`、`analysis/python-runtime.md`
- 原始上游代码：`repo/`（commit `d6dc741f7d7192fde75a6547e813a269893108c6`，GPL-3.0）
- `dist/`：交付用 HAP 副本

---

## 10. 建议的下一步顺序

1. **先做健康检查**：唤起 App，确认 17892 可用；未登录就请用户在下方的官方页面手动登录，不要代填凭据。用 curl 或 UI 运行一次已知安全的 DAILY/ROUTINE 作为回归（若云游戏时长允许）。
2. **取得用户对清体力的确认后**再跑 POWER（默认副本/队伍；如用户有指定，先通过 `/start` 的 `settings` 或配置注入设置）。若失败，先看 `status.json` 的 `task.result/message`、最后 100 条日志、最后抓帧（如保留）。
3. **手机**：请用户连接手机/无线调试；核对 UDID 与 profile；若不在其中，请用户登录华为开发者账号重新签名；装到手机后验证登录、抓帧、横屏、UI 和任务（优先 DAILY/ROUTINE 安全模式）。
4. **产品化改进**：设置界面、后台自动暂停/输入释放、去固定 token/端口、裁剪 HAP、补充翻译与 OCR 调优；最后换成正式签名和正式包名。
5. **每次改动后的构建/回归**：先更新 `runtime-extra`（如果动了上游/适配层），再 `scripts/build-payload.py`、`devecocli build`、`scripts/verify-hap.py`、安装、冷启动、检查 17891/17892、跑 DAILY/ROUTINE。

---

## 11. 当前未决/需要用户答复的点

- 是否允许消耗游戏内开拓力测试「清体力」，以及是否接受当前默认副本/队伍（或给出想刷的副本/队伍）。
- 是否现在连接手机做适配；若当前调试 profile 不覆盖手机，是否愿意登录华为开发者账号生成新签名。
- 包名已改为 `com.littlezhuxzz.march7thassistant`（应用名「三月七小助手」），已完成重签、构建、安装并卸载旧包 `com.hm.hsrguide`（新沙箱需在 App 内重新手动登录云游戏）。

---

**交接前检查建议**：`ls dist/` 确认 HAP 存在；`hdc list targets` 看设备；`aa start -a EntryAbility -b com.littlezhuxzz.march7thassistant` 后看 17892；若 App 已被替换/卸载请按 §5.3 重装。当前无运行中的后台任务/测试进程；测试探针 App 已卸载。
