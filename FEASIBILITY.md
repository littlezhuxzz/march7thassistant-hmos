# March7thAssistant 移植到鸿蒙设备：云游戏自动化可行性报告

**日期**：2026-12-20  
**目标设备**：HUAWEI MatePad Edge，型号 QXS-W10，HarmonyOS 7.0.0.130 / API 26 / aarch64，3120×2080  
**范围**：只做「云·星穹铁道」官方网页版（`https://sr.mihoyo.com/cloud/`）的自动化，不涉及本地客户端、ADB 虚拟屏、锄大地等。  
**边界**：本次只做到登录二维码弹窗，不登录、不输入凭据、不点「开始游戏」、不消耗云游戏时长。

---

## 一句话结论

**可以实现，而且最关键的页面宿主链路已经在你的设备上实测跑通；但它不是“把 Python 工程重新打包”那么简单，目前还没有达到“装上即用的独立鸿蒙 App”。**

- 已证明：**鸿蒙原生 ArkWeb 能打开官方云游戏桌面页**；项目 Android 版里那份 92 KB 的 `bridge.js` 页面适配脚本**可以原样注入并工作**；双向消息、1920×1080 RGBA 帧传输、`captureFrame` 抓帧、模拟鼠标/键盘事件、`canvas.drawImage(video)` 都已在本机拿到实测结果。
- 已证明：**本机 Python 3.12 + 鸿蒙（OHOS）原生 wheel 能把 OCR 跑起来**（ONNX Runtime + RapidOCR 识别真实中文截图成功），因此复用项目共享 Python 任务核心的路线在运行时层面不再是最初担心的“完全不可行”。
- 尚未证明：**登录之后真正进入云游戏的那一段**（WebRTC/H.264 串流、`.game-player` 相关 DOM、真实的 1–5 fps 抓帧、合成键鼠是否被游戏接受）。这是下一阶段必须用你的账号实际验证的。
- 还需小改：共享 Python 核心目前不能原样直接运行。调查中给 `module/game/__init__.py` 补上 OHOS 平台分支（验证时临时把 `sys.platform` 当作 `android`）后，核心模块即可导入；这属于小改动，不是重写。
- 当前最大的工程缺口：**独立 App 内嵌 CPython 尚未跑通**。现在最快可行的是「**ArkWeb 鸿蒙宿主 App + 本机 Python 3.12 辅助服务**」，而不是一个纯 HAP 包打天下。要做成完全独立的 App，估计还需 14–24 人周，并且要先解决 CPython/OCR 的嵌入与性能问题。

---

## 一、已经实测通过的关键环节

这些不是纸面分析，是本次在目标设备上实际构建、安装、运行得到的结果。

### 1. 鸿蒙 ArkWeb 宿主（最核心的验证）

我新建了一个最小 ArkWeb HAP，按要求设置 Windows Chrome UA、打开官方 `/cloud/` 页面，注入项目 Android 版的 `bridge.js`，随后自动执行探针：

- 设备 ArkWeb：**ArkWeb 7.0.0.117 / Chromium 144.0.0.0**；页面标题「云·星穹铁道」，地址 `https://sr.mihoyo.com/cloud/#/`，登录二维码弹窗正常出现。
- 页面框架可读：Vue/Pinia 的 `#app.__vue_app__` 存在；登录弹出前页面正常加载。
- 注入项目原版 `bridge.js`（92,564 字符）后，`window.m7cloud.probe()` 返回 `ok=true, bridgeVersion=2026.12.1, entryState=login, loggedIn=false, desktopUa=true`。
- WebMessagePort 支持字符串和 `ArrayBuffer` 双向传输；**1920×1080 RGBA 帧 8,294,400 字节**从页面 `getImageData` 到宿主收齐约 **100 ms**（页面读取约 31–39 ms；JPEG 兜底编码约 38–42 ms）。
- 用原版 `bridge.js` 的 `captureFrame`，通过一个 20 行左右的 `window.m7frameChannel` 适配层，成功收到「JSON 元数据 + 320×180 RGBA 二进制帧（230,400 字节）」。也就是说**原版桥的抓帧实现基本不需要重写**。
- 在登录页上模拟派发鼠标/键盘事件成功到达页面监听器；用 canvas → `captureStream()` → `<video>` → `drawImage(video)` 测试了「从视频元素抓帧」的整条路径（640×360 视频，`readyState=4`，首像素正确）。

复现材料：

- 探针 HAP 源码：[poc/arkweb-probe/entry/src/main/ets/pages/Index.ets](poc/arkweb-probe/entry/src/main/ets/pages/Index.ets)
- 完整运行日志（第 4 轮，含 `bridge.js` 注入与 `captureFrame`）：[analysis/evidence/arkweb-probe/run4-bridge-captureframe.log](analysis/evidence/arkweb-probe/run4-bridge-captureframe.log)
- 截图：[analysis/evidence/arkweb-probe/screenshot-1797758612719.png](analysis/evidence/arkweb-probe/screenshot-1797758612719.png)

> 说明：为验证而临时使用了现有的 `com.dshremote.app` 调试签名身份（项目里未安装此应用），验证完成后已卸载，不会替换你已有的应用。正式开发需要用自己的 bundle 和签名。

### 2. 浏览器级对照实验（第 4 个并行调查）

用海泰浏览器（Chromium 132，通过本机 CDP 9222）做了对照，确认了以下事实，也暴露了限制：

- 四级浏览器 API（JS 注入、合成键鼠、canvas 抓帧、CDP 可信输入/截图）都可用；**合成事件 `isTrusted=false`**，在登录页能被页面监听器收到，但游戏层尚未验证；CDP 可信输入约 15–28 ms，`uitest` 约 0.4 s。
- 页面登录阶段没有 `.game-player`、`video`、`canvas`，Pinia 的 store 列表为空；静态扫描显示云 SDK 是 **WebRTC** 架构（`RTCPeerConnection`、`RTCDataChannel`、WebSocket），登录阶段没有 MSE/SourceBuffer 代码。
- 浏览器标签页一旦不可见，rAF 停止、计时器降频，CDP 截图会挂起；**被别的窗口遮挡但仍在前台时还可以继续渲染**。所以不能把「浏览器后台标签页」当作宿主，必须用能保持前台可见的 HAP（或始终置顶）。
- 浏览器 relay 扩展（browser-relay）当前环境没有连接，所以走 CDP 只是验证手段，不是可交付的产品路径。

详见 [analysis/device-poc.md](analysis/device-poc.md)。

### 3. Python 与 OCR 运行时

在项目最初的分析里，「没有 Chaquopy 等价物、OCR 原生依赖只有 cp312 wheel」是最大的风险。本次把它推进了一步：

- 通过 harmonybrew 安装了 **Python 3.12.16**；从鸿蒙 PC 开发者 PyPI 镜像（`https://pypi.cnb.cool/OpenHarmonyPCDeveloper/pypi/-/packages/simple`）取得 cp312 的 `ohos_aarch64` wheel 并手动解包。
- 把 `*.cpython-312-aarch64-linux-ohos.so` 复制成同目录的无后缀 `.so` 后，以下模块均能导入：**numpy 2.5.4、Pillow 12.3.0、OpenCV 5.0.0、ONNX Runtime 1.28.0、pyclipper 1.4.0、shapely 2.1.2**；`rapidocr 3.8.1`（纯 Python）可以运行。
- `ncnn` 的 cp312 轮子目前加载失败（缺 `__emutls_get_address` 符号），但 **ONNX 路线可走**，不是硬阻塞；`psutil` 需要很小的平台判断适配。
- 真实 OCR：对一张真实的本机中文截图（3120×2080）识别出 92 行文字，内容正确。

**但性能是问题**：当前 RapidOCR/ONNX 配置下，1920×1080 图块热身之后约 **15 秒**一次；调查中一张较小的静态截图约 3.6 秒一次；600×300 图块约 **3.9 秒**，首次初始化约 4 秒。分辨率/文本密度不同，耗时差异很大；对于需要频繁 OCR 的交互式任务，整屏 1080p 这个速度偏慢。正式做之前必须：按任务只裁剪必要区域、调整模型/线程数，或改用系统 OCR（Core Vision Kit）/ncnn 等更快后端，并用真实游戏帧重新测量。详见 [poc/runtime/py312/RESULTS.md](poc/runtime/py312/RESULTS.md) 与 [analysis/python-runtime.md](analysis/python-runtime.md)。

---

## 二、项目本身的移植面

现有项目 Android 版的「网页版」已经是一套很成熟的实现，可以拆成三层：

| 层 | 现有实现 | 移植方式 | 复用度 |
|---|---|---|---|
| 页面适配 | `assets/webcloud/bridge.js`（2,908 行） | 直接复用，已在 ArkWeb 验证 | 很高 |
| 宿主机 | Android `WebCloudHost.kt`（3,268 行） | 用 ArkTS 重写 WebView 生命周期、桥、帧、输入、Cookie；对应 13 个宿主接口 | 重写 |
| 任务核心 | Python，Android 打包约 173 个文件 / 55.4k 行 | 尽量原样复用；替换 Chaquopy 调用和平台路径 | 高（前提是运行时） |

也就是说，**这个项目的云游戏自动化本身就不是“重做任务逻辑”，而是“换一个 WebView 宿主 + 保住 Python 运行时”**。真正的工作量集中在宿主重写、运行时接入和 OCR 性能，而不是每个月都重写一遍任务脚本。

不可直接继承的 Android 部分：Compose UI、前台服务/唤醒锁、Chaquopy 的 Python 调用、`WebView.dispatchKeyEvent` 的原生键盘注入。特别是键盘：ArkWeb 没有公开的等价原生按键接口，必须改为页面内的 DOM/SDK 键盘事件（项目 macOS 版已有同类实现可参考）。

---

## 三、路线对比与推荐

| 路线 | 形态 | 预计工作量（MVP） | 评价 |
|---|---|---:|---|
| **A：ArkWeb 宿主 + 独立 App 内嵌 CPython** | 真正独立的鸿蒙 App | 14–24 人周 | 方向正确，但 CPython 嵌入、原生 OCR 依赖都还没验证，风险最高 |
| **B：ArkWeb + 用 ArkTS 重写任务核心** | 独立 App | 30–60 人周 | 不推荐；等于重写几万行任务/OCR/模板逻辑，且失去 Python 回归测试 |
| **C1-本机：ArkWeb 宿主 + 同设备 Python 3.12 辅助服务** | HAP + 本机常驻/手动启动的 Python 服务 | 约 3–6 人周（极简个人版，估计）；7–12 人周（较完整） | **推荐先做**；运行时和 OCR 已分别验证，复用项目 Python 核心最多 |
| **C2：海泰浏览器 CDP + 本机 Python** | 无 HAP，依赖浏览器调试端口 | 6–12 人周 | 验证可行，但 CDP 非正式 API、标签页必须活跃、产品风险高；只适合临时验证 |
| **D：直接在鸿蒙跑桌面 Python 云游戏模式** | 无 HAP | 2–4 人周验证 | 需要 Chrome for Testing + chromedriver，目前无证据可成立；不推荐 |

### 推荐：先走 C1-本机，而不是一上来做 A

理由：

1. 本次已经证明 **ArkWeb 宿主**和 **Python 3.12 + ONNX OCR** 两端都可用，中间只差一层本机通信（WebSocket/HTTP）和把 Android 的 `WebHost` 调用改为 RPC。
2. C1 不要求把 CPython 塞进 HAP，也不要求 AppGallery 规则/沙箱内执行解释器，风险低很多；对个人自用工具来说，“HAP 负责画面和输入，本机 Python 负责决策”完全够用。
3. 等 C1 真正跑通登录后的日常/清体力，再决定是否值得花 14–24 人周做完全独立 App；到那时也能拿到真实帧率/OCR 准确率数据来做决策。

**极简个人版的目标形态**：

```text
鸿蒙 HAP（ArkWeb 页面 + bridge.js + 本地 WebSocket 服务）
        │ 127.0.0.1，JSON 控制 + RGBA/JPEG 帧
        ▼
本机 Python 3.12 服务（复用 android_cloud.py / webcloud_input.py / tasks）
        │
        ▼
官方云游戏页面（WebRTC 视频） + ONNX OCR + 模板匹配
```

不需要桌面 PySide6 GUI；配置、任务选择、日志可以先走命令行或简单页面。等能稳定跑日常/实训/清体力，再补 UI。

### 后续可选的独立化路线（A）

如果最终必须「一个 HAP 装上就能用」，需要再解决：

- CPython 运行时如何在 HAP 沙箱内启动并加载 numpy/OpenCV/ONNX；或
- 用 ArkTS 重写任务核心 + 系统 Core Vision Kit OCR（工作量大，不推荐）；或
- 把 OCR/图像匹配做成原生 C++ 服务，Python 只保留任务编排。

这部分的准确成本，要等 C1 跑通并确认真正需要 OCR 的任务面之后再评估；当前 14–24 人周是保守范围。

---

## 四、尚未验证的关键点（按风险排序）

1. **登录后的游戏阶段**：`.game-player`、`.game-player__video`、`.game-player__event-layer`、Pinia store 是否与 Android 版一致；真实 WebRTC H.264 视频在 ArkWeb 中是否正常播放；`captureFrame` 真实帧率和清晰度；合成键鼠是否被游戏层接受。**这是下一个必须做的实验，必须用你的账号登录并消耗少量云游戏时长。**
2. **OCR 性能**：当前 1080p 整屏 15 秒/次太慢；需要裁剪、模型/线程调优，或改用 Core Vision Kit。系统 OCR 的离线可用性、延迟、准确率也还没测。
3. **键盘**：ArkWeb 内必须用页面内 DOM/SDK 键盘；项目 macOS 版有先例，但游戏层是否接受合成键盘事件还没实测。鼠标/相对鼠标/DOM 事件在登录页已验证，游戏层同样待验证。
4. **前后台**：HAP 离开前台几秒后会被挂起，`setWindowKeepScreenOn` 只在前后台时有效；HAP 必须保持前台可见。不能做成锁屏/后台 24 小时挂机。
5. **独立 App**：App 内嵌 CPython 尚未验证；C1 需要本机 Python 服务先启动，尚不能双击 HAP 自动拉起。
6. **合法性/风险**：代码许可证是 GPL-3.0（分发需遵守）；用脚本自动化云游戏可能违反米哈游用户协议并带来账号处罚风险（项目自己的桌面端免责声明也引用了《公平游戏宣言》）；页面改版会导致所有平台一起失效。这属于个人自用工具，不适合公开分发或商业化。

---

## 五、建议的下一步

**先做 C1-本机的最小闭环，用真实账号验证一次日常/清体力。** 需要你确认两件事：

1. 第一版是否接受「**HAP + 本机 Python 3.12 辅助服务**」这种形态？还是必须一开始就做“完全独立、双击即用”的 HAP？
2. 是否允许我们做**登录后的端到端实机测试**？需要你在设备上扫码登录一次，并消耗少量云游戏时长（只测日常/实训/清体力中的一个任务）。

如果两条都同意，建议下一阶段按这个顺序：

- 在探针工程上补全 ArkWeb 宿主：`bridge.js` 注入、帧/输入 WebSocket、登录状态/开始游戏/退出；
- 把 `android_task.py` 的 13 个宿主接口替换为 WebSocket RPC，复用 `android_cloud.py` 与任务配置；
- 用 Python 3.12 + OHOS wheels 跑通 OCR 初始化和一个任务的 OCR；
- 真实登录，先测「日常」，再测「清体力」，记录帧率、OCR 耗时、失败点；
- 根据真实数据决定是否投入独立 HAP 化。

---

## 六、本次交付物

- **本报告**：[FEASIBILITY.md](FEASIBILITY.md)
- 安卓网页版/云游戏架构与移植面分析（873 行）：[analysis/android-webcloud-architecture.md](analysis/android-webcloud-architecture.md)
- HarmonyOS 平台能力与限制（363 行，含 ArkWeb/输入/OCR/后台/权限及引用）：[analysis/harmonyos-capabilities.md](analysis/harmonyos-capabilities.md)
- 设备实测（浏览器与 hdc/uitest、合成输入、抓帧、后台行为）：[analysis/device-poc.md](analysis/device-poc.md)
- Python 运行时与依赖测试：[analysis/python-runtime.md](analysis/python-runtime.md)（由并行调查整理）；本轮 Python 3.12 + OCR 实测补充：[poc/runtime/py312/RESULTS.md](poc/runtime/py312/RESULTS.md)
- ArkWeb 探针 HAP 源码：[poc/arkweb-probe](poc/arkweb-probe) 及证据日志：[analysis/evidence/arkweb-probe](analysis/evidence/arkweb-probe)

---

## 附：本次在本机做的环境变更

- 通过 harmonybrew 安装了 `python@3.12`（Python 3.12.16）；
- 在 `poc/runtime/py312/site` 下放置了手工解包的 cp312 OHOS 运行时/OCR 依赖（不修改系统 Python 和项目仓库）；
- 临时安装的探针 App（`com.dshremote.app` 调试身份）已卸载；
- 海泰浏览器已恢复至测试前状态（保留其原有的“扩展程序”“百度一下”两个标签页），华为浏览器恢复前台；DSH 会话页面未受影响。
