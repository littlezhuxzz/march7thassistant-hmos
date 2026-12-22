# 三月七小助手 · 鸿蒙云游戏自动化（独立 HAP）

基于 [moesnow/March7thAssistant](https://github.com/moesnow/March7thAssistant)（GPL-3.0，基线提交 `d6dc741`）的 **HarmonyOS 7（API 26）** 移植与独立客户端工程。本仓库**仅包含鸿蒙端实现与适配层**，不包含上游源码本身（构建前需自行克隆上游仓库到 `repo/`）。

核心目标是在**单个独立 HAP 进程**内完成「云·星穹铁道」官方网页版（`https://sr.mihoyo.com/cloud/`）自动化：不依赖外部 Python 服务、不依赖电脑或独立浏览器标签页。

> [!IMPORTANT]
> 本项目仅用于个人学习与研究。使用自动化脚本可能违反米哈游用户协议并导致账号处罚风险；本项目基于 **GPL-3.0** 开源（见 [LICENSE](LICENSE)），分发与修改须遵守协议。程序**不会**接触、存储或代填任何账号密码，所有登录均由用户在官方网页内手动完成。

---

## 核心特性与进展

- **单进程独立运行**：HAP 内嵌 `libpython3.12.so`（NAPI 工作线程）+ `numpy` / `Pillow` / `OpenCV` / `ONNX Runtime` / `RapidOCR` + 共享 Python 任务核心 + ArkWeb 宿主，无需外部 Python 进程。
- **HarmonyOS 7（API 26）空间化 UI**：纯 ArkUI V2（`@ComponentV2` + `@ObservedV2`/`@Trace`）+ 官方 `@kit.UIDesignKit`（`HdsNavigation` / `HdsNavDestination`、`GRADIENT_BLUR`、`hdsMaterial.MaterialType.ADAPTIVE` 玻璃标题栏）；宽/窄屏统一使用透明悬浮玻璃 `HdsTabs` 底栏（宽屏 ≥600vp 置于右下角，进入详情页自动隐藏；窄屏 <600vp 居中悬浮并支持 `adaptToHandedness` + `miniBar`）；弹窗采用 `uiMaterial.ImmersiveMaterial` 与原生 `promptAction.showDialog`/`showToast`；支持浅色 / OLED 纯黑 / 长夜主题。
- **多后端 OCR 与 Kirin NPU 加速**（`harmony/python-bridge/m7a_bridge/{core_vision_ocr,mslite_ocr}.py` + `entry/src/main/cpp/mslite_ocr.{h,cpp}`）：
  - 支持在 **`mslite_npu`**（MindSpore Lite Kit + NNRt 全链路 PP-OCRv4）、**`core_vision`**（系统 Core Vision Kit）与 **`onnx_cpu`**（RapidOCR ONNX Runtime CPU）之间切换。
  - 在 `mslite_npu` 路径中融合了 uint8 HWC BGR → float32 NCHW LUT 预处理与 C++ 侧 CTC argmax/max 后处理，支持 `det_640` 放宽至 `max_side=768`（`M7A_MSLITE_DET640_MAX_SIDE`）及基于代价阈值的静态批处理识别（`b8_160`、`b4_320`）。
  - 在 MatePad Edge（Kirin X90A，7/7 模型运行于 NPU）6 组真实游戏画面基准测试中，总耗时从 `1,281.2 ms` 降至 `765.4 ms`（**-40.3%**），较 Core Vision Kit（`1,139.9 ms`）快 **32.9%**，较 ONNX CPU（`6,963.1 ms`）快 **9.10×**（结果与旧版 float32/b1 完全一致；一次性初始化约 `4.55 s`）。
- **ArkWeb 桌面视口缩放与坐标映射修复**：
  - 在 `HIDDEN`、`LIVE_LARGE`、`LIVE_SMALL`、`LIVE_FULL` 模式下保持稳定的 `>=1280×720` 16:9 桌面布局视口，通过左上角锚点缩放适配预览框（`LOGIN` 模式保持响应式），避免缩小 Web 组件导致 CSS 像素放大和点击错位。
  - `bridge.js` 将 1920×1080 逻辑坐标映射到 `.game-player__video` / `object-fit` 实际内容矩形，修复非 16:9 窗口（平板/手机）点击错位问题，并加入 ArkWeb `pointer-lock` / `keyboard-lock` 权限查询兼容 shim。
- **运行时性能优化**（`harmony/python-bridge/m7a_bridge/perf_patches.py`）：不修改上游 `repo/`，运行时自动限制 OpenCV 线程数为 2、按 `(path, mtime_ns, size, flags)` 缓存模板图与掩码、对无掩码模板匹配启用 `0.5×` 金字塔粗筛 + 全分辨率 ROI 精匹配，并限制 ONNX Runtime YOLO 会话线程（`intra=2, inter=1`）。
- **配置与控制接口**：内嵌 Python 控制接口（`127.0.0.1:17892`）支持 `GET/POST /config`（108 项设置 + 14 项进度键）、`GET /catalog`（6 类副本过滤 `"无"` + 107 位角色）、`POST /pause` 与 `task.error_code`；ArkWeb 宿主（`127.0.0.1:17891`）与控制接口均已启用**每次启动随机生成的会话 Token**（`HostConfig.TOKEN` / `HostConfig.CONTROL_TOKEN`，仅绑定 `127.0.0.1`）。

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

| 项目 | 状态 |
|---|---|
| 独立运行与冷启动 | 已在 MatePad Edge（QXS-W10，HarmonyOS 7.0.0.130 / API 26，3120×2080）验证：内嵌 Python 启动、无外部进程、冷启动保留已登录大厅 |
| UI 与配置接口 | 已完成浅色/OLED 深色全页面、宽屏右下角悬浮玻璃 `HdsTabs` 底栏、详情页自动隐藏、`GET/POST /config`（108 项往返）、`GET /catalog`（6 类副本 + 107 角色）、登录覆盖层及零崩溃验证 |
| `DAILY` / `ROUTINE safe=true` | 上一版真机跑通：`DAILY` **78.1 秒**；`ROUTINE safe=true` **243.2 秒**（兑换码 → 活动 → 日常领奖 → 每日实训，不消耗体力），结束自动退出串流 |
| `mslite_npu` OCR 加速 | 真机 Kirin X90A 6 组用例基准测试通过（`765.4 ms`，与旧版文本一致） |
| 桌面 16:9 视口缩放 | 已修复并在真机排查逻辑坐标映射日志 |

> 注：本仓库不提交 HAP 构建产物与真机截图证据目录（`dist/`、`**/evidence/` 已被 `.gitignore` 忽略）。若发布预编译安装包，请查看仓库的 **Releases** 页面。

---

## 快速上手（使用）

1. 获取已签名安装包（或在下方从源码自行构建，使用你自己的签名），通过 `hdc install -r <path-to-hap>` 安装并启动「三月七小助手」。
2. 首次使用点击首页「登录云·星穹铁道」，在官方页面内**手动登录**；登录成功后自动返回应用。
3. 在「任务」页配置所需任务（12 个详情页 + 4 个子页面，共 108 项设置持久化至沙箱 `config.yaml`）。
4. 在「首页」选择首页任务并启动；运行期间请保持前台亮屏（切到后台会触发自动暂停与输入释放，超过 3 分钟自动停止并退出串流）。

---

## 从源码构建

### 1. 前置依赖

本仓库**不包含**以下本地输入（均在 `.gitignore` 中），构建前需自行准备：

1. **上游仓库**：在仓库根目录克隆 `moesnow/March7thAssistant` 至 `repo/`：
   ```bash
   git clone https://github.com/moesnow/March7thAssistant.git repo
   # 已验证基线提交（可选检出）：
   # git -C repo checkout d6dc741
   ```
2. **HarmonyOS 工具链**：HarmonyOS 7 / API 26 SDK（Command Line Tools）、`devecocli`、`hdc` 与 `llvm-readelf`。
3. **签名配置**：复制模板并填入你自己的华为开发者调试/发布签名（切勿提交 `build-profile.json5`）：
   ```bash
   cp harmony/m7a/build-profile.json5.example harmony/m7a/build-profile.json5
   ```
   如需安装到其他设备或发布，请同步修改 `harmony/m7a/AppScope/app.json5` 中的 `bundleName`（当前包名为 `com.littlezhuxzz.march7thassistant`）。
4. **内嵌 Python 3.12 运行时与 payload 叠加层**：
   - OHOS arm64-v8a 的 CPython 3.12 共享库与标准库，以及对应 wheel site 目录（脚本默认路径见 [build-payload.py](harmony/m7a/scripts/build-payload.py)，可通过环境变量 `PY312_STDLIB`、`HARMONYBREW`、`LLVM_READELF` 覆盖）。
   - `harmony/m7a/runtime-extra/`：包含待打包进 HAP 的 `app/repo`（上游模块/任务/素材）与 `app/harmony/python-bridge`（脚本会自动同步最新 `harmony/python-bridge/m7a_bridge/`）。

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

1. **手机适配待真机验证**：已声明 `phone` 并实现 `<600vp` 窄屏悬浮 `HdsTabs` / `miniBar` 与竖屏登录/横屏全屏逻辑，但尚未在手机真机上完成签名与回归测试。
2. **UI 重构后待重跑云游戏任务**：`DAILY` 与 `ROUTINE safe=true` 已在上一版真机跑通；空间化 UI 重构后尚未重跑真实云游戏任务，**`POWER`（消耗开拓力）** 与独立「兑换码」按钮也尚未真机实测。
3. **前台亮屏限制**：虽已支持切后台自动暂停与超过 3 分钟自动停止，系统挂起后仍无法真正后台挂机。
4. **HAP 体积较大**：因内嵌完整 CPython 3.12 + numpy/OpenCV/ONNX Runtime + OCR 模型（未 strip 以保持 64K LOAD 段对齐），约 230+ MiB，后续可继续裁剪无用依赖与非移动模型。
5. **翻译不完整**：暂未打包 `polib`/编译后的 `.mo`，部分底层 Python 日志仍为英文。
6. **上游页面依赖与 ToS 风险**：自动化依赖官方云游戏页面 DOM、Pinia 与云 SDK，页面改版可能导致失效。

---

## 致谢与许可证

- 上游项目：[moesnow/March7thAssistant](https://github.com/moesnow/March7thAssistant)（GPL-3.0）
- 本仓库代码遵循 [GNU General Public License v3.0](LICENSE)。
