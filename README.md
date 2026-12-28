# 三月七小助手 · 鸿蒙云游戏自动化（独立 HAP）

基于 [moesnow/March7thAssistant](https://github.com/moesnow/March7thAssistant)（GPL-3.0，已跟进上游 `bd4b3267` / `v2026.12.25`）的 **HarmonyOS 7（API 26）** 移植与独立客户端工程。本仓库**仅包含鸿蒙端实现与适配层**，不包含上游源码本身（构建前需自行克隆上游仓库到 `repo/`）。

核心目标是在**单个独立 HAP 进程**内完成「云·星穹铁道」官方网页版（`https://sr.mihoyo.com/cloud/`）自动化：不依赖外部 Python 服务、不依赖电脑或独立浏览器标签页。

> [!IMPORTANT]
> 本项目仅用于个人学习与研究。使用自动化脚本可能违反米哈游用户协议并导致账号处罚风险；本项目基于 **GPL-3.0** 开源（见 [LICENSE](LICENSE)），分发与修改须遵守协议。程序**不会**接触、存储或代填任何账号密码，所有登录均由用户在官方网页内手动完成。

---

## 核心特性与进展

- **单进程独立运行**：HAP 内嵌 `libpython3.12.so`（NAPI 工作线程）+ `numpy` / `Pillow` / `OpenCV` / `ONNX Runtime` / `RapidOCR` + 共享 Python 任务核心 + ArkWeb 宿主，无需外部 Python 进程。
- **HarmonyOS 7（API 26）空间化 UI**：纯 ArkUI V2（`@ComponentV2` + `@ObservedV2`/`@Trace`）+ 官方 `@kit.UIDesignKit`（`HdsNavigation` / `HdsNavDestination`、`GRADIENT_BLUR`、`hdsMaterial.MaterialType.ADAPTIVE` 玻璃标题栏，并启用 `avoidLayoutSafeArea` / `enableComponentSafeArea` 避让手机状态栏）；宽/窄屏统一使用透明悬浮玻璃 `HdsTabs` 底栏（宽屏 ≥600vp 置于右下角，进入详情页自动隐藏；窄屏 <600vp 居中悬浮并支持 `adaptToHandedness` + 圆形单图标 `miniBar`）；弹窗采用 `uiMaterial.ImmersiveMaterial` 与原生 `promptAction.showDialog`/`showToast`；支持浅色 / OLED 纯黑 / 长夜主题。
- **多后端 OCR 与 Kirin NPU 加速**（`harmony/python-bridge/m7a_bridge/{core_vision_ocr,mslite_ocr}.py` + `entry/src/main/cpp/mslite_ocr.{h,cpp}`）：
  - 支持在 **`mslite_npu`**（MindSpore Lite Kit + NNRt 全链路 PP-OCRv4）、**`core_vision`**（系统 Core Vision Kit）与 **`onnx_cpu`**（RapidOCR ONNX Runtime CPU）之间切换。
  - 在 `mslite_npu` 路径中融合了 uint8 HWC BGR → float32 NCHW LUT 预处理与 C++ 侧 CTC argmax/max 后处理，支持 `det_640` 放宽至 `max_side=768`（`M7A_MSLITE_DET640_MAX_SIDE`）及基于代价阈值的静态批处理识别（`b8_160`、`b4_320`）。
  - 在 MatePad Edge（Kirin X90A，7/7 模型运行于 NPU）6 组真实游戏画面基准测试中，总耗时从 `1,281.2 ms` 降至 `765.4 ms`（**-40.3%**），较 Core Vision Kit（`1,139.9 ms`）快 **32.9%**，较 ONNX CPU（`6,963.1 ms`）快 **9.10×**（结果与旧版 float32/b1 完全一致；一次性初始化约 `4.55 s`）。
- **ArkWeb 桌面视口缩放与坐标映射修复**：
  - 在 `HIDDEN`、`LIVE_LARGE`、`LIVE_SMALL`、`LIVE_FULL` 模式下保持稳定的 `>=1280×720` 16:9 桌面布局视口，通过左上角锚点缩放适配预览框（`LOGIN` 模式保持响应式），避免缩小 Web 组件导致 CSS 像素放大和点击错位。
  - `bridge.js` 将 1920×1080 逻辑坐标映射到 `.game-player__video` / `object-fit` 实际内容矩形，修复非 16:9 窗口（平板/手机）点击错位问题，并加入 ArkWeb `pointer-lock` / `keyboard-lock` 权限查询兼容 shim。
- **运行时性能优化**（`harmony/python-bridge/m7a_bridge/perf_patches.py`）：不修改上游 `repo/`，运行时自动限制 OpenCV 线程数为 2、按 `(path, mtime_ns, size, flags)` 缓存模板图与掩码、对无掩码模板匹配启用 `0.5×` 金字塔粗筛 + 全分辨率 ROI 精匹配，并限制 ONNX Runtime YOLO 会话线程（`intra=2, inter=1`）。
- **配置、翻译与控制接口**：内嵌 Python 控制接口（`127.0.0.1:17892`）支持 `GET/POST /config`（108 项 UI 设置 + 14 项进度键）、`GET /catalog`（6 类副本 + 110 位角色，含上游 4.8 新增角色与副本说明）、`POST /pause` 与 `task.error_code`；构建脚本在打包期通过 `msguniq --use-first` + `msgfmt` 预编译 `zh_CN/LC_MESSAGES/march7th.mo`（运行时无需 `polib`）；ArkWeb 宿主（`127.0.0.1:17891`）与控制接口均已启用**每次启动随机生成的会话 Token**（`HostConfig.TOKEN` / `HostConfig.CONTROL_TOKEN`，仅绑定 `127.0.0.1`）。
- **手机端与后台稳定性适配**：手机端登录页自动切换横屏并启用单行紧凑顶栏与 `zoomAccess` / `overviewModeAccess`；修复 `LIVE_FULL` 横屏手机高度下限（精确居中 16:9）；切后台时乐观置暂停、`HostRuntime` 延迟 `180ms` 停服让 `POST /pause` 优先送达，并在回前台时按时间戳兜底校验 3 分钟自动停止超时。
- **上游 `v2026.12.25` 同步**（`bd4b3267`，21 个提交）：云游戏运行期每 60 秒通过控制通道发送保活信号；首次启动从网页获取 UID 并配置战斗二倍速；兑换码结果补充「已使用过同类型兑换码」；新增专项任务「二相乐园游梦记」（`tools/dreamland`，含 `WEBCLOUD_HANDOFFS` 交回用户处理状态：尾声「回旋」跑图、陵寝未解锁、混沌涟漪剧情、单局时限）；`bridge.js` 合并上游 `keepPlaying` / `startGameUidFetch` / `readGameUidFetch` 并保留本地坐标映射补丁；新增 `compat_patches.py` 修复鸿蒙 `sys.platform == "linux"` 导致的 `tools.dreamland.io` 抓帧缺 `selenium` 崩溃、OCR 被动耗时补偿、无延迟大世界 HUD（如观景车厢 `Enter` / 左侧 `前往拓境探游`）、不可知域/错误截图平台判断以及 `reply_ellen_sms` 尾声任务页死循环；修复 `host_http.py` `POST /reload` 后 `ensurePageReady()` 复用旧页面 `probe` 的竞态问题；修复任务停止/失败/`handoff` 时 `TaskBridge.finalize_steps` 与 `StepResultList` 步骤状态残留「进行中」的 UI 瑕疵；`/config` 仍为 108 项设置（上游新增配置键走 `config.example.yaml` 默认值）。

---

## 架构简述

```text
一个 HAP 进程（harmony/m7a）
├─ ArkUI V2 页面（首页 2 列 Bento / 12 任务详情 + 4 子页 / 日志 / 设置 / 登录覆盖层）
├─ ArkWeb 宿主 ─────────── 127.0.0.1:17891（随机 Token）──┐
│    └─ 官方云游戏页 + bridge.js（document-start 注入）      │
├─ 内嵌 CPython 3.12（NAPI 工作线程）                        │
│    └─ harmony/python-bridge/run_cloud.py serve            │
│         ├─ 共享 android_task / AndroidWebCloudController  │
│         ├─ 控制 HTTP 服务 127.0.0.1:17892（随机 Token）     │
│         └─ 经本机 HTTP 调用 ArkWeb 宿主 ──────────────────┘
└─ 可切换 OCR 后端：MindSpore Lite NPU / Core Vision Kit / RapidOCR ONNX CPU
```

更多技术细节：

- 独立 HAP 工程与构建说明：[harmony/m7a/README.md](harmony/m7a/README.md)
- 宿主 HTTP 协议：[harmony/HOST-PROTOCOL.md](harmony/HOST-PROTOCOL.md)
- Python 适配层说明：[harmony/python-bridge/README.md](harmony/python-bridge/README.md)
- 内嵌 CPython 原理与踩坑：[notes/python-embed.md](notes/python-embed.md)
- 开发交接记录：[HANDOFF.md](HANDOFF.md)（早期阶段记录，部分路径指向本地忽略目录）
- 初期可行性报告（历史阶段）：[FEASIBILITY.md](FEASIBILITY.md)

---

## 验证状态

测试设备：
- **平板**：HUAWEI MatePad Edge（`QXS-W10`，HarmonyOS 7.0.0.130 / API 26，3120×2080）
- **手机**：HUAWEI nova 12 Ultra 星耀版（`ADA-AL10U`，OpenHarmony 7.0.0.111 / API 26，1224×2776）

| 项目 | 设备 | 状态与关键数据 |
|---|---|---|
| 独立运行与冷启动 | 平板 + 手机 | 通过：内嵌 CPython 3.12 启动、无外部进程、`march7th.mo`（344 KB）预编译落盘且无 `polib` 警告；冷启动保留登录态 |
| 上游 `v2026.12.25` 同步与单测 | 本机 + 平板 | 通过：`harmony/python-bridge/run_tests.sh` **68/68 通过**；`scripts/build-payload.py` 重建成功（payload **2,641** 文件 / zip 101.8 MB，id `ade6e36f1be93232`）；`devecocli build`（23.9s）与 `verify-hap.py` `OK`（279.9 MB）；MatePad Edge 实测打通全部 10 关并真实触发尾声「回旋」`dreamland_epilogue_walk` `handoff`（60.3s 检出并 0.13s 断开；53 分钟长跑 27,670 次本机请求、6,764 次抓帧 `P50=142.2ms`、53+ 次 `keepPlaying` 心跳零断连零崩溃）；手动跑完尾声后复测正常从观景车厢进入活动、读取限时奖励 `9/14`、阅读 3 篇帖子、完成 2 则基地趣闻并进入无尽模式（第 1 轮 1–6 波、第 2 轮 1–5 波含暂停/恢复、第 3 轮 1–3 波稳定运行）；停止态/失败态/`handoff` 步骤状态均正确收敛（不再卡在「进行中」）；二次启动 UID 检测 0.35s 正常通过 |
| 宽屏 UI 与顶部避让 | 平板 | 通过：窗口态 2 列 Bento 首页、任务、日志、设置、`清体力` 详情页（底栏自动隐藏）、`enableComponentSafeArea` 间距协调、零崩溃 |
| 窄屏 UI 与横屏交互 | 手机 | 通过：状态栏完全避让、顶部间距紧凑、圆形 `miniBar` 无裁切、`PP-OCR` 不截断、横屏登录页完整可缩放、`LIVE_FULL` 精确居中 16:9（`[300,0][2476,1224]`）、零崩溃 |
| `DAILY`（每日实训） | 手机 + 平板 | 通过：手机端 **74.1 秒**（`每日实训活跃度 500/500`，38 次抓帧 `P50=145.0ms`，`mslite_hybrid` 2 次共 `0.30s`）；平板上一版 **78.1 秒** |
| 独立 `REDEEM`（兑换码） | 手机 | 通过：**132.7 秒**（拉取并处理 5 个国服兑换码，验证 HTTPS/OpenSSL 3、剪贴板粘贴与已使用记录持久化，`mslite_hybrid` 11 次共 `6.10s`） |
| `POWER`（清体力） | 手机 | 通过：**234.2 秒**（`侵蚀隧洞 · 霜风之径` 完成 3 次挑战，开拓力 `136/300 → 16/300`，未消耗燃料/后备体力；OCR 65 次共 `16.29s`，367 次抓帧 `P50=133.3ms`） |
| `ROUTINE safe=true` | 平板 | 上一版通过：**243.2 秒**（兑换码 → 活动 → 日常领奖 → 每日实训，不消耗体力） |
| 切后台自动暂停与停止 | 手机 | 通过：切到桌面后优雅触发 `POST /pause`、弹出「已暂停」对话框（无 `host_background` 报错）；主动停止 0.4s 确认断开串流 |
| OCR 后端与热切换 | 平板 + 手机 | 通过：平板 `mslite_npu`（预热 `4.39s`，6 组基准 `765.4ms`）；手机 `mslite_hybrid`（预热 `3.1s`，`POWER` 均值 `250ms/次`）；三后端运行态热切换零崩溃 |
| 构建与校验 | 本机 | `devecocli check lint` 0 Errors / 0 Warnings / 1 Suggestion；`verify-hap.py` `OK`（153 个原生库，签名 HAP 约 **267 MiB / 279.8 MB**） |

> 注：本仓库不提交 HAP 构建产物与真机截图证据目录（`dist/`、`**/evidence/` 已被 `.gitignore` 忽略）。若发布预编译安装包，请查看仓库的 **Releases** 页面。
>
> 注：上表其余行是 `v2026.12.23`（v2.1.0）阶段的真机记录；`v2026.12.25`（v2.2.0）已完成兼容补丁修复、`/reload` 竞态修复、UI 步骤状态修复、HAP 重建与平板端 `DREAMLAND` 全 10 关 + 尾声 `dreamland_epilogue_walk` `handoff` + 尾声后帖子/趣闻/无尽模式实测（无尽刷满 4 星后最终领奖、「已使用过同类型兑换码」及手机端尚待复验）。

---

## 快速上手（自签安装说明）

本应用目前**未上架应用市场**，且不分发签名包（Releases 仅提供未签名 HAP）。普通用户安装前需使用自己的设备证书完成自签：

### 方式一：使用未签名 HAP 自签安装（推荐不想配源码的用户）

1. **开启开发者模式**：在鸿蒙手机/平板进入「设置 → 系统 → 开发者选项」（若未显示，在「关于本机」连续点击软件版本 7 次），开启 **开发者模式** 与 **USB 调试**（或无线调试）。
2. **下载未签名包**：前往本仓库 **Releases** 页面下载最新的 `*-unsigned.hap`（约 264 MiB）。
3. **重签名并安装**：
   - 使用你常用的鸿蒙自签安装工具（需登录个人华为开发者账号并绑定目标设备 UDID），选择下载的未签名 HAP，签入你自己的包名（如 `com.<你的标识>.march7thassistant`）与调试/内测证书后安装到设备。
   - 如使用命令行工具（`devecocli` / `hdc`），请先参考下方「从源码构建」准备环境后执行签名安装。
4. **首次启动与登录**：
   - 首次启动会自动解压内嵌 Python 运行时与 OCR 模型（约数秒）；
   - 点击首页「登录云·星穹铁道」，在自动打开的官方页面内**手动登录**（手机端会自动切至横屏并支持双指缩放，程序不接触账号密码），登录成功后自动返回应用。
5. **配置与运行**：在「任务」页配置所需任务（108 项设置持久化至沙箱 `config.yaml`），回到「首页」选择首页任务并启动；运行期间请保持**前台亮屏**（切后台自动暂停，超过 3 分钟自动停止并退出串流）。

> [!NOTE]
> - 更换签名包名会生成独立应用沙箱，原有云游戏登录态与 `config.yaml` 不会自动迁移，升级重签时请尽量保持与上一版相同的包名。
> - 安装包仅面向 **HarmonyOS 7 / API 26、arm64-v8a** 设备（已适配手机和平板/2in1）。

---

## 从源码构建

### 1. 前置依赖

本仓库**不包含**以下本地输入（均在 `.gitignore` 中），构建前需自行准备：

1. **上游仓库**：在仓库根目录克隆 `moesnow/March7thAssistant` 至 `repo/`：
   ```bash
   git clone https://github.com/moesnow/March7thAssistant.git repo
   # 已验证提交（可选检出）：
   # git -C repo checkout bd4b3267
   ```
2. **HarmonyOS 工具链**：HarmonyOS 7 / API 26 SDK（Command Line Tools）、`devecocli`、`hdc` 与 `llvm-readelf`；可选安装 `gettext`（`msguniq` + `msgfmt`）用于在构建期预编译 `zh_CN/LC_MESSAGES/march7th.mo`。
3. **签名配置**：复制模板并填入你自己的华为开发者调试/发布签名（切勿提交 `build-profile.json5`）：
   ```bash
   cp harmony/m7a/build-profile.json5.example harmony/m7a/build-profile.json5
   ```
   如需安装到其他设备或发布，请同步修改 `harmony/m7a/AppScope/app.json5` 中的 `bundleName`（当前包名为 `com.littlezhuxzz.march7thassistant`）。也可以在连接设备后通过 `devecocli auth login` 与 `devecocli signature generate --product default` 自动生成绑定当前设备 UDID 的调试签名。
4. **内嵌 Python 3.12 运行时与 payload 叠加层**：
   - OHOS arm64-v8a 的 CPython 3.12 共享库与标准库，以及对应 wheel site 目录（脚本默认路径见 [build-payload.py](harmony/m7a/scripts/build-payload.py)，可通过环境变量 `PY312_STDLIB`、`HARMONYBREW`、`LLVM_READELF` 覆盖）。
   - `harmony/m7a/runtime-extra/`：包含待打包进 HAP 的 `app/repo`（上游模块/任务/素材）、`app/models/mslite` 与 `app/harmony/python-bridge`（脚本会自动同步最新 `harmony/python-bridge/m7a_bridge/`）。

### 2. 构建与校验

```bash
cd harmony/m7a

# 1) 生成内嵌运行时（libs + python-payload.zip + PayloadMeta.ets）
EMBED_EXTRA_DIR="$PWD/runtime-extra" python3 scripts/build-payload.py

# 2) 构建前清理增量打包缓存，避免 hvigor 沿用旧 python-payload.zip
rm -rf entry/build/default/outputs entry/build/default/intermediates/package
devecocli check lint
devecocli build

# 3) 校验原生库 64K LOAD 对齐与 NEEDED 闭包
python3 scripts/verify-hap.py

# 4) 安装到设备并启动
hdc -t <hdc-target> install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc -t <hdc-target> shell aa start -a EntryAbility -b com.littlezhuxzz.march7thassistant
```

### 3. 运行 Python 适配层单测

```bash
harmony/python-bridge/run_tests.sh
```

---

## 目录结构

| 路径 | 是否入库 | 说明 |
|---|---|---|
| `harmony/m7a/` | 是 | 独立 HAP 主工程（ArkUI V2 + ArkWeb 宿主 + NAPI + `mslite_ocr` C++ + 构建脚本） |
| `harmony/python-bridge/` | 是 | Python 适配层（控制服务、宿主 HTTP 客户端、OCR 后端切换、性能优化补丁、单元测试） |
| `harmony/host-lab/` | 是 | 早期 ArkWeb 宿主探针工程（核心逻辑已被 `harmony/m7a` 吸收） |
| `harmony/ARCHITECTURE.md`、`harmony/HOST-PROTOCOL.md` | 是 | 架构设计与宿主 HTTP 协议文档 |
| `notes/`、`analysis/`、`FEASIBILITY.md`、`HANDOFF.md` | 是 | 内嵌 CPython 笔记、调研分析、可行性报告与开发交接记录 |
| `LICENSE` | 是 | GPL-3.0 许可证 |
| `repo/`、`poc/`、`dist/`、`userdata/`、`**/evidence/` | 否 | 上游克隆、本地运行时准备、HAP 输出、运行数据与真机截图证据（已加入 `.gitignore`） |

---

## 已知限制与待办

1. **Python 3.12 生态限制**：目前 OpenHarmonyPCDeveloper PyPI 镜像中的 `onnxruntime` 与 `pyclipper` 仅提供 `cp312` wheel（上游 `pyproject.toml` 当前仍兼容 `>=3.12,<3.15`），后续待镜像补齐 `cp314` wheel 或上游抬升最低版本后再迁移。
2. **非 X90A 机型 OCR 回退**：在 `nova 12 Ultra 星耀版` 上 PP-OCRv4 加载为 `mslite_hybrid`（部分算子回落 MindSpore CPU，实测 `POWER` 65 次均值约 `250 ms/次` 仍远快于纯 ONNX CPU）；平板 `Kirin X90A` 上为全 NPU（`mslite_npu`）。
3. **前台亮屏限制**：虽已支持切后台自动暂停（含 3 分钟超时自动停止兜底），系统挂起后仍无法真正后台挂机。
4. **HAP 体积较大**：因内嵌完整 CPython 3.12 + numpy/OpenCV/ONNX Runtime + 7 个 MSLite 模型 + RapidOCR ONNX 模型（未 strip 以保持 64K LOAD 段对齐），签名包约 **267 MiB（279.8 MB）**；后续可通过裁剪 OpenCV 视频编解码依赖、量化或按需下载模型进一步瘦身。
5. **平板端新版本全任务待复跑**：本轮已在平板确认 UI 与 `mslite_npu` 预热正常，但未在平板重登复跑新版 `DAILY` / `POWER` / `ROUTINE`。
6. **上游页面依赖与 ToS 风险**：自动化依赖官方云游戏页面 DOM、Pinia 与云 SDK，页面改版可能导致失效。

---

## 致谢与许可证

- 上游项目：[moesnow/March7thAssistant](https://github.com/moesnow/March7thAssistant)（GPL-3.0）
- 本仓库代码遵循 [GNU General Public License v3.0](LICENSE)。
