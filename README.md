<div align="center">

# AI 女友 · AI Girlfriend

**Windows 桌面 3D 角色陪伴应用。支持语音对话、长期记忆，以及工作、游戏、看剧和学习四种陪伴模式。**

![Version](https://img.shields.io/badge/version-4.22.0-ff6b9d)
![Platform](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)
![Flutter](https://img.shields.io/badge/Flutter-3.24.5-02569B?logo=flutter&logoColor=white)
![License](https://img.shields.io/badge/code-MIT-yellow)

**简体中文** | [English](./README_EN.md)

<a href="https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e2bf89a/docs/demo.mp4"><img src="docs/images/demo.webp" width="820" alt="实机演示：对话、房间互动、跨年烟花、切换角色"></a>

[▶ 观看实机演示（67 秒，有声）](https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e2bf89a/docs/demo.mp4) · [下载](https://github.com/chengfang77777-cell/ai-girlfriend/raw/master/docs/demo.mp4)

</div>

---

## 角色与房间

内置七个角色，各有独立的性格、音色和 3D 房间。房间光线随时间在白天、黄昏、夜晚、深夜之间变化，窗外天气可与所在城市同步，节日期间自动更换布置。点击桌面物品可触发喝水、写字、摸猫等互动。

| | | |
|:---:|:---:|:---:|
| <img src="docs/images/suwan.jpg" width="270"><br>**苏晚** · 温柔学姐 | <img src="docs/images/xiaoman.jpg" width="270"><br>**林小满** · 活泼青梅 | <img src="docs/images/xianing.jpg" width="270"><br>**夏柠** · 傲娇同桌 |
| <img src="docs/images/zhiyi.jpg" width="270"><br>**沈知意** · 知性御姐 | <img src="docs/images/wennian.jpg" width="270"><br>**温念** · 治愈邻家 | <img src="docs/images/ram.jpg" width="270"><br>**拉姆** |
| <img src="docs/images/rem.jpg" width="270"><br>**蕾姆** | | |

支持自定义角色设定和导入 `.vrm` 模型。导入的模型不含 3D 房间。

## 功能

### 陪伴模式

| 模式 | 说明 |
|---|---|
| 聊天 | 文字、语音和图片对话，**不读取屏幕** |
| 工作陪伴 | 优先在本机读取窗口文字，无法读取时使用截图；减少主动发言 |
| 游戏陪伴 | 根据游戏画面实时交流，针对 Apex 英雄、CS2、无畏契约做了专门适配 |
| 看剧陪伴 | 根据播放画面讨论剧情 |
| 专注陪学 | 番茄钟、背景音乐和休息提醒，切换角色时计时不中断 |

### 语音

- 支持按键说话和开放麦，朗读过程中可随时打断。
- 每个角色有专属音色，并提供多个备选。
- 口型、表情和动作与语音同步。

### 记忆与日程

- 长期记忆：自动整理对话中的事件、喜好和约定，也可以用“记住……”手动添加。所有条目均可查看、编辑和删除。
- 聊天检索：回答涉及往事的问题时，会检索历史聊天原文。
- 课表与作业：支持截图识别、粘贴文字和导入 `.ics`，由角色语音提醒，不使用系统通知。
- 心情、亲密度与作息：影响角色的语气、表情和活动状态。

### 显示与环境

- 桌宠模式：透明背景，可拖动，可在 2～15 厘米之间调整大小。
- 全屏模式和拍照棚。
- 五种白噪音：雨声、壁炉、海浪、咖啡馆、森林，支持音量调节和定时关闭。
- 设置所在城市后，窗外天气和环境音与当地天气同步。

## 安装

### 直接使用

需要 64 位 Windows 10 或 11，并安装 [WebView2 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)（Windows 11 自带）。

1. 在 [Releases](https://github.com/chengfang77777-cell/ai-girlfriend/releases/latest) 下载 `ai_girlfriend_4.22.0_windows_x64.zip`。
2. 解压到任意文件夹，运行 `ai_girlfriend.exe`。请先解压，不要在压缩包内直接运行。
3. 程序没有数字签名，首次运行时 Windows 可能提示“已保护你的电脑”，点击「更多信息 - 仍要运行」。

### 从源码构建

环境要求：

- Windows 10 或 11，并安装 WebView2 运行时
- [Flutter 3.24.5](https://docs.flutter.dev/release/archive)
- Visual Studio 2022，勾选“使用 C++ 的桌面开发”
- 项目路径**不含中文和空格**

构建命令：

```powershell
git clone https://github.com/chengfang77777-cell/ai-girlfriend.git
cd ai-girlfriend
Copy-Item lib\core\secrets.dart.template lib\core\secrets.dart
flutter pub get
flutter build windows --release
```

`secrets.dart` 是编译所需的占位文件，无需修改。API Key 在应用内填写。

构建产物位于 `build\windows\x64\runner\Release\ai_girlfriend.exe`。

### 首次配置

在「设置 - 模型」中，为语言、识图、语音和语音输入分别选择模型并填写 API Key，再用「测试连接」验证。四类模型可以来自不同平台，配置语言模型后即可开始对话。

## 支持的模型

| 类型 | 平台 |
|---|---|
| 语言、识图 | 阿里云百炼（千问、DeepSeek、Kimi）、火山方舟（豆包、DeepSeek、Kimi）、小米 MiMo、DeepSeek 官方，以及 OpenAI 兼容接口（如本地 Ollama） |
| 语音 | 千问、豆包、小米 MiMo |
| 语音输入 | 千问、Paraformer、豆包、小米 MiMo |

默认选项「自动」优先使用免费额度，用完后切换到下一个模型。

> [!IMPORTANT]
> 应用内的免费额度数据依据**作者账号**整理，不与平台同步，可能与你的账号不一致。实际额度以平台控制台为准。为避免产生费用，请在百炼开启「免费额度用完即停」，并在设置中手动选择模型。火山引擎在额度用完后会直接计费。

## 快捷键

| 按键 | 功能 |
|---|---|
| 按住 `Ctrl` | 说话，松开发送。游戏陪伴中仅右 `Ctrl` 有效，可在设置中更改 |
| `Ctrl + M` | 打开或关闭麦克风 |
| `Ctrl + J` | 收起或展开聊天 |
| `Ctrl + F` | 搜索聊天记录 |
| `Ctrl + R` | 重新生成上一条回复 |
| `Ctrl + K` | 切换角色 |
| `Ctrl + ,` | 设置 |
| `F11` | 全屏 |

## 隐私

- **仅在开启工作、游戏或看剧陪伴后读取屏幕。** 需要识图时，截图会发送至所选的模型平台。可设置排除的应用。
- 聊天内容、语音和图片会发送至所选平台，用于生成回复。本项目不设服务器。
- 聊天记录、记忆和 API Key 加密保存在本机，加密密钥受 Windows 账户保护，无法在其他电脑或账户中打开。导出数据时默认不含 API Key。
- 游戏陪伴仅使用截图和游戏官方提供的只读接口，不读取内存，不注入进程。各游戏的规定可能变化，请自行评估后使用。

## 开发

```
lib/
  data/           模型接口、语音、存储、备份
  domain/         陪伴逻辑、记忆、主动搭话、游戏状态
  presentation/   界面
assets/
  web/            VRM 形象页面（three.js + three-vrm）
  scenes/         七个房间的模型、光照贴图和动作
  models/         角色模型（来源见 CREDITS.md）
windows/runner/   截屏、读窗口文字、离线 OCR、人声检测
tool/             房间与动作的 Blender 脚本、检查和实机探针
test/             自动测试
```

```powershell
flutter analyze
flutter test
Get-ChildItem test\*.cjs | ForEach-Object { node $_.FullName }
```

前端脚本测试需要 Node.js 18 或更高版本。更新记录见 [log.md](./log.md)。`tool/` 中的部分脚本包含作者本机的路径，使用前需修改。

## 致谢与许可

代码采用 [MIT 许可](./LICENSE)。**模型、动作和音频不适用 MIT 许可**，分别遵循各自的条款：

- **苏晚、拉姆、蕾姆**的原模型由 [Mijuuri](https://hub.vroid.com/en/users/51182197) 制作，本项目修改了服装和材质。再次分发时必须署名。
- **林小满、夏柠**基于 pixiv 的 VRoid 官方样例模型修改，**沈知意、温念**使用 VRoid Studio 制作。
- 部分动作来自 Mixamo，环境音来自 Freesound、Blanket 和 Moodist。
- 完整清单：[角色模型](./assets/models/CREDITS.md)、[环境音](./assets/ambience/CREDITS.md)。

拉姆和蕾姆是《Re:从零开始的异世界生活》的角色，版权归原作方所有。本项目为非官方爱好者作品，与原作方无关。两个角色的声音均为原创设计，未使用配音演员的录音。

使用的开源项目：Flutter、Riverpod、Hive、three.js、@pixiv/three-vrm、Silero VAD、ONNX Runtime、Open-Meteo。
