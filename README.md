<div align="center">

# 💗 AI 女友（AI Girlfriend VRM Companion）

> 基于 Flutter + Three.js + three-vrm 构建的本地 3D VRM 虚拟伴侣桌面 / 移动应用，集成了流式语音交互、共振峰口型同步、长期记忆、性格差异化陪伴、低延迟多帧陪玩、工作原生读字与 Apex / LOL / CS2 / Dota 2 实时游戏状态感知。

![Flutter](https://img.shields.io/badge/Flutter-3.2%2B-02569B?logo=flutter&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Android%20%7C%20Web-blue)
![Language](https://img.shields.io/badge/Dart-3.2%2B-0175C2)
![License](https://img.shields.io/badge/License-MIT-yellow)

**English README**: [README_EN.md](./README_EN.md)

</div>

---

## 核心特性（v3.3 游戏模式增强）

### 1. 游戏陪伴深度增强与低延迟多模态感知
- **单跳多帧因果直看（`directGameVision`）**：对话模型本身支持看图时（如 DeepSeek V4.1 Flash、豆包 Seed Evolving、小米 MiMo v2.6 Flash），游戏与看剧模式直接通过本地 DXGI 3 帧内存环形缓冲（零云端费用、自动去重与 12 秒淘汰）一次连发最近 2~3 帧画面，砍掉“先转二手摘要再聊天”的 3~5 秒二次延迟并看懂动作因果（[lib/domain/companion/screen_sense.dart](lib/domain/companion/screen_sense.dart)、[lib/domain/companion/companion_controller.dart](lib/domain/companion/companion_controller.dart)）。
- **时效隔离防串台**：游戏/看剧屏幕日志窗口收窄至 **90 秒**（最多 4 条），附带相对时间标记（`刚刚` / `X秒前`）与按当前前台应用隔离，杜绝跨时段旧画面串台（[lib/domain/companion/screen_journal.dart](lib/domain/companion/screen_journal.dart)）。
- **Apex 英雄专属 HUD 实时状态机（100% EAC 反作弊安全）**（[windows/runner/native_perception.cpp](windows/runner/native_perception.cpp)、[lib/domain/companion/game_state/apex_hud_tracker.dart](lib/domain/companion/game_state/apex_hud_tracker.dart)）：
  - 全程纯外置 DXGI 显存帧读取，**不碰游戏进程内存或注入**；自动识别 `1920×1200`（16:10）与 16:9 原生/黑边有效视口。
  - **左下角像素级解析（`<2ms`）**：精准读取自身血量百分比、白/蓝/紫/红/金进化甲颜色与余量、倒地红条（带多行血条结构校验防大厅误报）。
  - **右上角与中上方 2x 放大本地 WinRT 离线 OCR**（哈希变化触发，优先 `en-US` 兼容中文）：提取 `SQUADS LEFT / PLAYERS LEFT / KILLS / ASSISTS / DAMAGE`、击杀播报及 `YOU ARE THE APEX CHAMPIONS` / `SQUAD ELIMINATED` / `ROUND RING CLOSING` 横幅。
  - **高光与危机即时触发**：监测到**碎甲**、**残血（<35%）**、**倒地**、**击杀**、**伤害暴涨**、**决赛圈（≤3 队）**、**吃鸡/淘汰**时（带防刷屏冷却），绕过静默倒计时立刻携带精准战况数值与最近 2 帧开口提醒。
- **主流竞技游戏官方只读 GSI 适配**（[lib/domain/companion/game_state/official_gsi_adapters.dart](lib/domain/companion/game_state/official_gsi_adapters.dart)）：
  - **英雄联盟（LOL）**：自动轮询 Riot 官方本机只读接口 `https://127.0.0.1:2999/liveclientdata/allgamedata`（英雄、血量、KDA、击杀/阵亡、大小龙事件）。
  - **CS2 / Dota 2**：内置本机回环 HTTP 只读监听器（`127.0.0.1:39127`），设置页支持一键复制官方 `gamestate_integration_aigirlfriend.cfg` 并实时预览识别到的战况读数。

### 2. 工作模式原生文本感知（去截屏化、`<150ms`）
- **Windows UI Automation + 剪贴板 + WinRT 离线 OCR**（[windows/runner/native_perception.cpp](windows/runner/native_perception.cpp)、[lib/domain/companion/work_context_sense.dart](lib/domain/companion/work_context_sense.dart)）：
  - UI 线程通过 `IUIAutomation` 直接读取编辑器/文档焦点正文、选中文本与浏览器当前 URL，结合序列号守卫读取剪贴板新片段；
  - 后台常驻 MTA 线程缓存系统内置 `Windows.Media.Ocr`（`zh-Hans-CN` / `en-US`），对自绘终端与 IDE 画面做约 100ms 离线 OCR 兜底，不卡主界面。
  - **自动脱敏与智能分流**：严格跳过 `blockedApps` 隐私应用，自动脱敏常见 API Key、JWT、Bearer Token、密码及长十六进制密钥；读到清晰原文时直接跳过云端截屏，仅在 Photoshop/Figma/Blender 等视觉设计软件、用户明确询问配色排版或本机读不出正文时才回退上传截图。

### 3. 3D 虚拟形象、鲜明人设与拟真视听交互
- **7 位鲜明预设角色 + 差异化话多系数**（[lib/data/preset_characters.dart](lib/data/preset_characters.dart)）：
  - 覆盖温柔学姐（苏晚）、活泼青梅（林小满）、傲娇同桌（夏柠）、知性御姐（沈知意）、治愈邻家（温念）、拉姆、蕾姆 7 套离线瘦身 VRM 模型（~61.1 MB），支持外部 `.vrm` 导入（[lib/data/custom_vrm_store.dart](lib/data/custom_vrm_store.dart)）与微信聊天记录语气模仿。
  - 按性格绑定主动搭话系数（如邻家小妹「温念」`0.65` 最爱粘人话多、青梅「林小满」`0.72` 元气吐槽、御姐「沈知意」`1.15` 沉稳犀利），并在设置页提供 **10 ~ 300 秒双端主动开口区间拖动条**（与少/适中/多三档联动）。
- **拟真口型、表情与丝滑动作切换**：
  - **四频段共振峰 + 擦音抑制口型同步**（[assets/web/js/lip-sync.js](assets/web/js/lip-sync.js)）精确区分 `ou/oh/aa/ee/ih`。
  - **8 维复合表情驱动与 ±3% 微呼吸**（[assets/web/js/emotion-driver.js](assets/web/js/emotion-driver.js)）、自然眨眼与视线追踪（[assets/web/js/eye-life.js](assets/web/js/eye-life.js)、[assets/web/js/presence.js](assets/web/js/presence.js)）。
  - **五次方 `smootherstep` + 等能量交叉淡入动作回落**（[assets/web/vrm_viewer.html](assets/web/vrm_viewer.html)、[assets/web/js/gesture-library.js](assets/web/js/gesture-library.js)），摸头、戳脸、击掌与 8 组场景光照随动，以及 **3D 拍照棚** PNG 合影导出（[lib/presentation/widgets/photo_studio_overlay.dart](lib/presentation/widgets/photo_studio_overlay.dart)）。

### 4. 多模型语音管线、实景白噪音与长期记忆
- **多平台自由组合**：语言、识图、语音输入（ASR）、语音合成（TTS）各自独立选型（DeepSeek、火山方舟豆包、小米 MiMo、阿里千问、智谱），支持 **自定义 OpenAI 兼容端点**（如本地 Ollama，允许无 API Key）（[lib/data/llm_provider.dart](lib/data/llm_provider.dart)）。
- **流式防卡顿语音播放与稳健录音**：
  - `SpeechFeed` 子句凑句 + `playPcm` 650ms 初始缓冲 / 300ms 欠载智能重缓冲，消除播报中途卡顿（[lib/domain/voice_provider.dart](lib/domain/voice_provider.dart)）；按键说话与开放麦自适应能量 `EnergyVad` 完整收音，静音麦克风自动弹窗诊断提醒（[lib/domain/companion/voice_input.dart](lib/domain/companion/voice_input.dart)）。
  - 支持聊天发图、`Ctrl+V` 剪贴板贴图、流式中断（`CancelToken`）、语音重播、重新生成与记录检索。
- **四种陪伴模式 + 专注陪学 + 原生实景白噪音**：
  - 支持 **聊天 / 工作陪伴 / 游戏陪伴 / 看剧陪伴**（三类看屏模式均支持 3~300 秒自定义截屏间隔）与内置番茄钟的 **专注陪学**。
  - **Flutter 原生多轨实景白噪音混音器**（[lib/data/ambient_audio_mixer.dart](lib/data/ambient_audio_mixer.dart)）：内置 5 首 CC0 / Public Domain 无缝循环实景立体声录音（细雨、壁炉、海浪、咖啡馆、森林微风，`assets/web/audio/*.mp3`），跨子页面与隐藏浮窗不断音，支持独立音量与定时 60 秒淡出。
- **长期记忆、情感成长与轻量安全工具**：
  - 200 条长期事实记忆 + 中文 2-gram/IDF 按需召回（[lib/domain/companion/memory_service.dart](lib/domain/companion/memory_service.dart)）、5 阶亲密度成长与月度日记日历（[lib/presentation/pages/memory_page.dart](lib/presentation/pages/memory_page.dart)）、AI 定制角色作息、农历/公历节日与 Open-Meteo 免 Key 天气（[lib/domain/companion/world_context.dart](lib/domain/companion/world_context.dart)）。
  - 白名单本地工具仅放行 `set_timer`、`add_reminder`、`change_background`、`switch_mode`、`toggle_white_noise`（[lib/domain/companion/companion_tools.dart](lib/domain/companion/companion_tools.dart)）。

### 5. 本地隐私安全与数据备份
- **Hive AES-256 加密 + Windows DPAPI 托管**（[lib/data/hive_cipher_store.dart](lib/data/hive_cipher_store.dart)）：本地设置、密钥、聊天记录与记忆全部 AES-256 加密，主密钥由 Windows `CryptProtectData` 按当前系统用户保护。
- **Loopback 本地服务收口**：内置资产与 GSI 监听严格限定 `127.0.0.1` 回环接口与路径防穿越校验。
- **JSON 备份与恢复**：一键导出/合并导入角色、对话、记忆与档案，导出默认自动剥离全部 API Key（[lib/data/backup_service.dart](lib/data/backup_service.dart)）。

---

## 快速构建与测试

### 环境要求
- Flutter 3.2+（推荐 3.24.5+；Windows 需安装 Visual Studio 2022 及「使用 C++ 的桌面开发」与 Windows 10/11 SDK）
- Node.js 18+（运行 `test/*.cjs` WebView 前端脚本测试）
- ⚠️ 项目请放置在 **纯 ASCII 路径** 下（如 `D:\ai_girlfriend`），避免 Windows 着色器编译器路径异常。

### 常用命令
```powershell
# 获取依赖并静态分析
flutter pub get
flutter analyze lib test

# 运行全部 Dart / Widget 单元测试（421 项）
flutter test --reporter=compact

# 运行全部 WebView 前端脚本测试（108 项）
node --test test\*.cjs

# 构建 Windows Release 正式版
flutter build windows --release
```

首次启动请在应用右上角「设置」中填入所需平台 API Key（或配置本地 Ollama 等 OpenAI 兼容端点）；所有密钥均通过 UI 配置并加密存放于本机，无需修改源码。

---

## 致谢与许可

- 框架与渲染：Flutter、Riverpod、Hive、three.js、@pixiv/three-vrm、audioplayers、shelf
- 3D 与白噪音素材：内置 VRM 模型源自 VRoid Hub、VRMA 动作源自 Mixamo；5 组实景环境音源自 Moodist（Pixabay/CC0）与 Blanket（Public Domain/CC0）
- 本项目代码采用 [MIT License](./LICENSE) 开源；内置 3D 模型与动作素材版权归原作者所有，商用前请自行核对各平台授权条款。
