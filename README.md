<div align="center">

# 💗 AI 女友 · AI Girlfriend

**住在你 Windows 桌面上的 3D 陪伴：有自己的房间，会说话、会听、记得你，也能陪你工作、打游戏、看剧和学习。**

![Version](https://img.shields.io/badge/version-4.20.2-ff6b9d)
![Platform](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)
![Flutter](https://img.shields.io/badge/Flutter-3.24.5-02569B?logo=flutter&logoColor=white)
![License](https://img.shields.io/badge/code-MIT-yellow)

**简体中文** | [English](./README_EN.md)

<a href="https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e2bf89a/docs/demo.mp4"><img src="docs/images/demo.webp" width="820" alt="实机演示：和她聊天、摸猫、跨年烟花、换角色"></a>

[▶ 看完整实机演示（67 秒，有声音）](https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e2bf89a/docs/demo.mp4) · [下载](https://github.com/chengfang77777-cell/ai-girlfriend/raw/master/docs/demo.mp4)

</div>

---

## 七个角色，七个房间

每个人都有自己的性格、声音和住处。房间会跟着时间换光线（白天、黄昏、夜晚、深夜），跟着天气下雨下雪，过节时会布置起来。点一下桌上的东西，她会去喝一口、写两笔，或者摸摸猫。

| | | |
|:---:|:---:|:---:|
| <img src="docs/images/suwan.jpg" width="270"><br>**苏晚** · 温柔学姐 | <img src="docs/images/xiaoman.jpg" width="270"><br>**林小满** · 活泼青梅 | <img src="docs/images/xianing.jpg" width="270"><br>**夏柠** · 傲娇同桌 |
| <img src="docs/images/zhiyi.jpg" width="270"><br>**沈知意** · 知性御姐 | <img src="docs/images/wennian.jpg" width="270"><br>**温念** · 治愈邻家 | <img src="docs/images/ram.jpg" width="270"><br>**拉姆** |
| <img src="docs/images/rem.jpg" width="270"><br>**蕾姆** | | |

也可以自己写人设、导入自己的 `.vrm` 形象（导入的形象没有配套的 3D 房间）。

## 她能做什么

**陪着你**

| 模式 | 做什么 |
|---|---|
| 聊天 | 文字、语音、发图片。**不看屏幕** |
| 工作陪伴 | 优先在本机读窗口文字，读不到时才截图；知道你在忙什么，不乱插嘴 |
| 游戏陪伴 | 看画面陪你打，内置 Apex 英雄、CS2、无畏契约的专门规则 |
| 看剧陪伴 | 一起看，聊剧情 |
| 专注陪学 | 番茄钟、背景音乐，到点提醒休息 |

**说话和听话**

- 按住 `Ctrl` 说话，或者开着麦克风直接聊，说到一半可以打断她。
- 七个角色各有专属音色，每人备了几段录音可以换。
- 说话时口型、表情和动作跟着走。

**记得你**

- 长期记忆：你说过的事、喜好和约定。说“记住……”会当场记下，也能随时查看、修改、删除。
- 翻旧聊天：问“上次说的那家店叫什么”，她会去找原话。
- 课表和作业：拍照、粘贴文字或导入 `.ics`，到点由她开口提醒，不弹系统通知。
- 心情、亲密度和作息：她会困，会高兴，也会有点小脾气。

**氛围**

- 五种白噪音：窗外雨声、壁炉柴火、海浪、咖啡馆、森林，可调音量、可定时关。
- 填了所在城市后，窗外的天气跟着真实天气走，声音也会跟着变。
- 桌面小窗、透明桌宠、全屏、照相棚。

## 开始使用

目前没有 4.x 的安装包，需要自己构建。[Releases](https://github.com/chengfang77777-cell/ai-girlfriend/releases) 里的 2.5 是旧版本，没有上面大部分功能。

**需要准备**

- Windows 10 或 11，装有 [WebView2 运行时](https://developer.microsoft.com/microsoft-edge/webview2/)（Windows 11 自带）
- [Flutter 3.24.5](https://docs.flutter.dev/release/archive)
- Visual Studio 2022，勾选“使用 C++ 的桌面开发”
- 项目放在**不含中文和空格**的路径下

**构建**

```powershell
git clone https://github.com/chengfang77777-cell/ai-girlfriend.git
cd ai-girlfriend
Copy-Item lib\core\secrets.dart.template lib\core\secrets.dart
flutter pub get
flutter build windows --release
```

`secrets.dart` 只是编译时要有的占位文件，不用改；密钥在应用里填。

程序在 `build\windows\x64\runner\Release\ai_girlfriend.exe`。

**第一次打开**

进「设置」，给语言、识图、语音、语音输入分别选模型并填上密钥，点「测试连接」确认能用。四类可以用不同平台，只填一家也能先聊起来。

## 支持的模型

| 用途 | 平台 |
|---|---|
| 语言、识图 | 阿里云百炼（千问、DeepSeek、Kimi）、火山方舟（豆包、DeepSeek、Kimi）、小米 MiMo、DeepSeek 官方，以及任何 OpenAI 兼容接口（如本地 Ollama） |
| 语音 | 千问、豆包、小米 MiMo |
| 语音输入 | 千问、Paraformer、豆包、小米 MiMo |

默认的「自动」会先用免费额度，用完再换下一个。

> [!IMPORTANT]
> 应用里的免费额度表是按**作者自己的账号**核对的，不会和平台同步，你的账号多半不一样。担心扣费的话，请以平台控制台为准，在百炼打开「免费额度用完即停」，并在设置里手动选模型。火山引擎用完额度会直接扣费。

## 快捷键

| 按键 | 作用 |
|---|---|
| 按住 `Ctrl` | 说话，松开发送（游戏陪伴里左 `Ctrl` 常用来下蹲，只认右边的；可在设置里改） |
| `Ctrl + M` | 开关麦克风 |
| `Ctrl + J` | 收起或展开聊天 |
| `Ctrl + F` | 搜索聊天记录 |
| `Ctrl + R` | 重新生成上一句 |
| `Ctrl + K` | 切换角色 |
| `Ctrl + ,` | 设置 |
| `F11` | 全屏 |

## 隐私

- **只有你点了工作、游戏或看剧陪伴，才会看屏幕**，需要识图时截图会发给你选的模型平台。可以设置不看的应用。
- 聊天内容、语音和发出的图片会发给你选的平台，用来生成回复。本项目没有自己的服务器。
- 聊天记录、记忆和密钥加密存在本机，钥匙由 Windows 账户保护，换电脑或换账户打不开。导出备份时默认不含密钥。
- 游戏陪伴只用截图和游戏官方提供的只读接口，不读内存、不注入。各游戏的规定可能变化，请自行判断是否使用。

## 开发

```
lib/
  data/           模型接口、语音、存储、备份
  domain/         陪伴逻辑、记忆、主动说话、游戏状态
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

前端脚本测试需要 Node.js 18 以上。每一版改了什么、为什么这么改，都在 [log.md](./log.md)；`tool/` 里部分脚本写的是作者电脑上的路径，用之前要改。

## 致谢与许可

代码采用 [MIT 许可](./LICENSE)。**模型、动作和声音不在 MIT 范围内**，各有各的条款：

- **苏晚、拉姆、蕾姆**的原模型由 [Mijuuri](https://hub.vroid.com/en/users/51182197) 制作，本项目改过衣服和质感。再次分发时必须署名。
- **林小满、夏柠**改自 pixiv 的 VRoid 官方样例模型；**沈知意、温念**用 VRoid Studio 制作。
- 部分动作来自 Mixamo，环境声来自 Freesound、Blanket 和 Moodist。
- 完整清单：[角色模型](./assets/models/CREDITS.md)、[环境声](./assets/ambience/CREDITS.md)。

拉姆和蕾姆是《Re:从零开始的异世界生活》的角色，版权归原作方所有。本项目是非官方的爱好者作品，与原作方无关；两人的声音是原创设计的，没有使用配音演员的录音。

用到的开源项目：Flutter、Riverpod、Hive、three.js、@pixiv/three-vrm、Silero VAD、ONNX Runtime、Open-Meteo。
