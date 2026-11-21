# AI 女友（AI Girlfriend VRM Companion）

> 基于 Flutter + Three.js + three-vrm 构建的本地 3D VRM 虚拟伴侣桌面 / 移动应用，集成了实时语音交互、口型同步、长期记忆、情感互动与多模态屏幕陪伴。

---

## 核心特性（v4）

### 1. 3D 虚拟形象与高沉浸交互
- **离线内置 7 套预设 VRM 模型**：已完成贴图分辨率优化与 GLB 无损重建瘦身（共 ~61.1 MB），内置 WebGL 查看器（[assets/web/vrm_viewer.html](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/vrm_viewer.html)）开箱即用。
- **外部 `.vrm` 导入**：支持导入本地 `.vrm` 模型并校检 GLB/VRM 结构合法性（[lib/data/custom_vrm_store.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/custom_vrm_store.dart)）。
- **微表情、口型与全身动作**：
  - 实时 Web Audio 振幅与频段嘴型同步（[assets/web/js/lip-sync.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/lip-sync.js)）
  - 8 维情绪驱动与脸颊绯红着色（[assets/web/js/emotion-driver.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/emotion-driver.js)）
  - 自然眨眼、视线追踪与待机微姿态（[assets/web/js/eye-life.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/eye-life.js)、[assets/web/js/presence.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/presence.js)）
  - 鼠标摸头、戳脸、双人击掌互动与 8 组程序化风景光照随动（[assets/web/js/companion-background.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/companion-background.js)、[assets/web/js/scene-light.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/scene-light.js)）
- **3D 拍照棚**：支持特写 / 半身 / 全身平滑机位切换、8 种表情与预设动作调节、背景合成 PNG 合影导出（[lib/presentation/widgets/photo_studio_overlay.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/photo_studio_overlay.dart)）。

### 2. 多模型后端与全双工语音 / 识图
- **多平台自由搭配**：语言、识图、语音输入（ASR）、语音合成（TTS）各自独立选择模型平台（DeepSeek、火山方舟豆包、小米 MiMo、阿里千问），支持 **自定义 OpenAI 兼容端点**（如本地 Ollama，允许无 API Key）（[lib/data/llm_provider.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/llm_provider.dart)）。
- **原生低延迟音频管线（Windows）**：
  - 接入 **ONNX Runtime + Silero VAD v5** 原生 C-API 帧级人声检测（[windows/runner/silero_vad.cpp](file:///D:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/silero_vad.cpp)），双滞回阈值过滤键盘鼠标敲击，失败自动回退自适应能量检测（[lib/domain/companion/voice_input.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/voice_input.dart)）。
  - 流式 TTS 边写边读，按键说话与开放麦实时按字打断。
- **聊天发图与剪贴板贴图**：支持选图发送与 Windows `Ctrl+V` 直接粘贴 `CF_DIB` 剪贴板截图（[windows/runner/desktop_bridge.cpp](file:///D:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/desktop_bridge.cpp)）；文本模型会自动经由已配置的识图模型转写后再结合上下文作答。
- **控制与检索**：支持流式生成中断（`CancelToken`）、语音重播、重新生成回复与聊天关键词检索。

### 3. 桌面陪伴、记忆系统与环境氛围
- **四种陪伴模式 + 专注陪学**（[lib/domain/companion/companion_mode.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_mode.dart)）：
  - **聊天 / 工作陪伴 / 游戏陪伴 / 看剧陪伴**：Windows 端优先通过 **DXGI Desktop Duplication**（失败自动回退 GDI）捕获桌面活动与视觉屏幕上下文（隐藏自身窗口，游戏场景可隐藏浮窗并支持「喊名字才回」）。
  - **专注陪学**：内置番茄钟与专注音乐面板。
- **离线环境白噪音混音器**：Web Audio API 零音频素材程序化合成细雨、壁炉、海浪、咖啡馆、森林微风 5 条音轨，支持独立音量、总音量与最后 60 秒平滑淡出定时（[assets/web/js/ambient-noise.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/ambient-noise.js)）。
- **长期记忆、亲密度里程碑与现实感知**：
  - 200 条事实现实记忆容量，超过 24 条自动启用 `basic`/`pinned` 常驻 + 中文 2-gram/词 IDF 相似度按需召回（[lib/domain/companion/memory_service.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/memory_service.dart)）。
  - 5 阶亲密度成长徽章 + 交互式月度日记日历（[lib/domain/companion/mood_service.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/mood_service.dart)、[lib/presentation/pages/memory_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/memory_page.dart)）。
  - 支持 AI 生成角色专属作息表（[lib/domain/companion/daily_life.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/daily_life.dart)）、公历与 2025–2030 农历重要节日识别、可选城市 Open-Meteo 免 Key 缓存天气（[lib/domain/companion/world_context.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/world_context.dart)），以及生日/纪念日粒子祝福。
- **轻量白名单工具执行**：仅放行 `set_timer`、`add_reminder`、`change_background`、`switch_mode`、`toggle_white_noise` 五项本地安全指令（[lib/domain/companion/companion_tools.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_tools.dart)）。

### 4. 本地隐私安全与迁移
- **Hive AES-256 加密与 Windows DPAPI 密钥托管**（[lib/data/hive_cipher_store.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/hive_cipher_store.dart)）：本地全部设置、消息与长期记忆 Box 使用 AES-256 加密存储，主密钥由 Windows `CryptProtectData` 按当前登录用户保护。
- **本地 Loopback HTTP 收口**：仅监听 `127.0.0.1` 随机端口、流式传输、校验规范路径防止目录穿越，严格限定 CORS 头。
- **JSON 数据备份与恢复**：一键导出/合并导入角色、对话、记忆与档案，默认自动剥离所有 API Key（[lib/data/backup_service.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/backup_service.dart)）。

---

## 快速构建与测试

### 环境要求
- Flutter 3.2+（Windows 需 Visual Studio C++ 桌面开发工具链）
- Node.js 18+（用于运行 `test/*.cjs` 前端脚本测试）

### 常用命令
```powershell
# 获取依赖并代码分析
flutter pub get
flutter analyze lib test

# 运行全部 Dart / Widget 单元测试
flutter test --reporter=compact

# 运行全部 WebView 前端脚本测试（Node 内置 test runner）
foreach ($f in Get-ChildItem test\*.cjs) { node $f.FullName }

# 构建 Windows Release 正式版
flutter build windows --release
```

首次启动请在应用右上角「设置」中填入所需平台 API Key（或配置本地 Ollama 等 OpenAI 兼容端点）。
