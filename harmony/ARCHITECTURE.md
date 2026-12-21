# 独立 HAP 架构（进行中）

目标：一个完全独立的鸿蒙 HAP，内嵌 CPython 与 OCR，ArkWeb 加载官方云·星穹铁道网页并执行日常/实训/清体力等云游戏自动化；UI 按手机/平板自适应。用户明确不接受「HAP + 外部 Python 服务」作为最终形态。

## 组件

```text
┌──────────────────────── 一个 HarmonyOS HAP 进程 ─────────────────────────┐
│ ArkUI 页面（自适应手机/平板）                                              │
│   状态 / 任务按钮 / 日志 / 登录提示                                        │
│        │ 控制：本机 HTTP 或 NAPI                                          │
│        ▼                                                                  │
│ 内嵌 CPython 3.12（pthread，NAPI 启动，libpython 在 HAP libs 内）          │
│   └─ harmony/python-bridge/run_cloud.py                                   │
│        ├─ 共享 March7thAssistant 任务/OCR/输入逻辑                          │
│        └─ 本机 HTTP 调用 ArkWeb 宿主                                       │
│                 │ 127.0.0.1:hostPort（token）                              │
│                 ▼                                                         │
│ ArkTS ArkWeb 宿主（host-lab）                                              │
│   ├─ Web 组件：官方页面 + bridge.js + WebMessagePort 帧通道                │
│   ├─ HTTP Host API：/status /probe /eval /capture ...                     │
│   └─ 控制器：/eval 转 window.m7cloud.mouse/key; /capture 转 captureFrame   │
└───────────────────────────────────────────────────────────────────────────┘
```

- **页面侧**：直接复用 `repo/Android/app/src/main/assets/webcloud/bridge.js`。ArkWeb 上已证明可注入、`probe()` 可用、WebMessagePort ArrayBuffer 可用、`captureFrame` 可用。开发期间在 Chromium 132 上已经验证登录后的真实游戏阶段；ArkWeb 版本在完整 HAP 里再复测一次。
- **宿主**：ArkTS 重写 Android `WebCloudHost` 的必要部分，但为了 Python 侧最小改动，对 Python 暴露本机 HTTP API（与 macOS `tools/macos/webview_host/main.swift` 的 HTTP 设计类似）。协议见 `harmony/HOST-PROTOCOL.md`。
- **Python**：CPython 3.12.16 + 来自 OpenHarmony PC PyPI 镜像的 cp312 OHOS wheels（numpy/Pillow/OpenCV/onnxruntime/pyclipper/shapely/rapidocr）。`android_task.py` 的任务编排思想与 `android_cloud.py` 控制器尽量复用；不走 PySide6/Chaquopy/Selenium。
- **OCR**：RapidOCR（ONNX Runtime）。宿主侧验证的耗时：真实游戏 1920×1080 帧约 9.9 秒、11 行；需要裁剪/调参/换模型或后续系统 OCR。这是当前最大的性能风险。
- **嵌入运行时**：`poc/embed-probe` 先证明 libpython 在 HAP 中加载、运行、OCR；最终并入正式工程。libpython 来自 `~/.harmonybrew/Cellar/python@3.12/3.12.16_2`。HAP 原生库目录可放 `.so`，第一次启动时把 stdlib/site-packages 解压到应用沙箱；具体方案由 embed 探针确认。
- **控制接口**：最终 UI 如何启动/停止 Python 与任务，待 `harmony/python-bridge` 的控制接口定稿后确定。优先：ArkTS 通过本机 HTTP 调用 Python 控制服务；启动 Python 用 NAPI。

## 开发与验证阶段

1. ✅ 可行性：ArkWeb 登录页 + bridge + 帧传输（`poc/arkweb-probe`）。
2. ✅ 登录后的真实游戏阶段（Chromium 132 + 海泰浏览器 CDP，`poc/login-session/RESULTS.md`）：`entryState=game_running`、1080p WebRTC 视频、bridge 抓真实帧、Esc 合成键打开游戏菜单、stopGame 返回大厅。ArkWeb 登录后阶段仍需复测。
3. ⏳ `poc/embed-probe`：libpython 嵌入 + OCR。
4. ⏳ `harmony/host-lab`：ArkWeb 宿主 + 本机 HTTP API。
5. ⏳ `harmony/python-bridge`：共享云控制器 + HTTP host 适配 + 任务入口。
6. ⏳ 合并为正式 HAP（自适应 UI、启动/停止、日志、登录提示、错误处理）。
7. ⏳ 真机登录后端到端跑日常/实训/清体力；如遇 OCR 性能/准确率问题迭代。
8. ⏳ 手机尺寸界面适配；最终签名/bundle 需用户华为开发者账号与手机 UDID（或先沿用现有调试身份）。

## 关键约束

- 应用必须保持前台、亮屏；离开前台需暂停并释放输入，不能做后台 24 小时挂机。
- 云游戏时长由用户账号承担；登录必须由用户本人在 HAP 页面完成（扫码/验证码）。
- 使用项目 GPL-3.0 代码需遵守 GPL；页面内桥依赖官方页面内部结构，改版会失效；自动化存在 ToS/账号风险。
- 最终 HAP 不能依赖 `sys.platform='android'` 之类的临时黑魔法；平台分支要在自己的适配层实现。
