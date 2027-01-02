<div align="center">

# AI Girlfriend

**A 3D character companion for Windows, with voice chat, long-term memory, and dedicated modes for work, games, video and study.**

![Version](https://img.shields.io/badge/version-4.22.0-ff6b9d)
![Platform](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)
![Flutter](https://img.shields.io/badge/Flutter-3.24.5-02569B?logo=flutter&logoColor=white)
![License](https://img.shields.io/badge/code-MIT-yellow)

[简体中文](./README.md) | **English**

<a href="https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e2bf89a/docs/demo.mp4"><img src="docs/images/demo.webp" width="820" alt="Demo: conversation, room interactions, New Year's Eve fireworks, switching characters"></a>

[▶ Watch the demo (67 seconds, with sound)](https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e2bf89a/docs/demo.mp4) · [Download](https://github.com/chengfang77777-cell/ai-girlfriend/raw/master/docs/demo.mp4)

</div>

> The interface, characters and default voices are in Chinese. An English interface is not available.

---

## Characters and rooms

The app includes seven characters, each with a distinct personality, voice and 3D room. Room lighting changes with the time of day (day, dusk, night, late night), the weather outside can follow your city, and decorations change for holidays. Click objects on the table to trigger interactions such as drinking, writing or petting the cat.

| | | |
|:---:|:---:|:---:|
| <img src="docs/images/suwan.jpg" width="270"><br>**Su Wan** · gentle senior | <img src="docs/images/xiaoman.jpg" width="270"><br>**Lin Xiaoman** · lively childhood friend | <img src="docs/images/xianing.jpg" width="270"><br>**Xia Ning** · tsundere classmate |
| <img src="docs/images/zhiyi.jpg" width="270"><br>**Shen Zhiyi** · poised older woman | <img src="docs/images/wennian.jpg" width="270"><br>**Wen Nian** · sweet neighbor | <img src="docs/images/ram.jpg" width="270"><br>**Ram** |
| <img src="docs/images/rem.jpg" width="270"><br>**Rem** | | |

You can create custom characters and import `.vrm` models. Imported models do not include a 3D room.

## Features

### Companion modes

| Mode | Description |
|---|---|
| Chat | Text, voice and image conversation. **Does not read your screen** |
| Work | Reads window text locally and uses screenshots only when text is unavailable. Speaks up less often |
| Game | Comments on live gameplay, with dedicated support for Apex Legends, CS2 and VALORANT |
| Watch | Discusses the plot based on what is playing |
| Study | Pomodoro timer, background music and break reminders. The timer keeps running when you switch characters |

### Voice

- Push-to-talk and open-microphone input. Speech can be interrupted at any time.
- Each character has a dedicated voice, with several alternatives.
- Lip movement, expressions and gestures are synchronized with speech.

### Memory and schedule

- Long-term memory: events, preferences and plans are extracted from conversations. Say "记住……" ("remember…") to add an entry manually. Every entry can be viewed, edited or deleted.
- Chat search: questions about past conversations are answered from the original messages.
- Timetable and homework: import from a screenshot, pasted text or an `.ics` file. Reminders are spoken by the character, without system notifications.
- Mood, closeness and daily routine: these affect the character's tone, expressions and activities.

### Display and ambience

- Desktop pet mode with a transparent background. Drag to move, and resize between 2 and 15 cm.
- Full-screen mode and a photo studio.
- Five ambient sounds: rain, fireplace, ocean, café and forest, with volume control and a sleep timer.
- Set your city to match the weather and ambient sound to local conditions.

## Installation

### Download

Requires 64-bit Windows 10 or 11 with the [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/) (included in Windows 11).

1. Download `ai_girlfriend_4.22.0_windows_x64.zip` from [Releases](https://github.com/chengfang77777-cell/ai-girlfriend/releases/latest).
2. Extract it to any folder and run `ai_girlfriend.exe`. Do not run it from inside the archive.
3. The program is not digitally signed. If Windows shows "Windows protected your PC" on first launch, choose More info - Run anyway.

### Build from source

Requirements:

- Windows 10 or 11 with the WebView2 Runtime
- [Flutter 3.24.5](https://docs.flutter.dev/release/archive)
- Visual Studio 2022 with the "Desktop development with C++" workload
- A project path with **only ASCII characters and no spaces**

Build commands:

```powershell
git clone https://github.com/chengfang77777-cell/ai-girlfriend.git
cd ai-girlfriend
Copy-Item lib\core\secrets.dart.template lib\core\secrets.dart
flutter pub get
flutter build windows --release
```

`secrets.dart` is a placeholder required by the build and needs no changes. API keys are entered in the app.

The build output is `build\windows\x64\runner\Release\ai_girlfriend.exe`.

### Initial setup

In 设置 - 模型 (Settings - Models), select a model and enter an API key for 语言 (language), 识图 (vision), 语音 (voice) and 语音输入 (speech input), then use 测试连接 (Test connection) to verify each one. Providers can differ by type. Only the language model is required to start a conversation.

## Supported models

| Type | Providers |
|---|---|
| Language and vision | Alibaba Cloud Model Studio (Qwen, DeepSeek, Kimi), Volcengine Ark (Doubao, DeepSeek, Kimi), Xiaomi MiMo, the official DeepSeek API, and OpenAI-compatible endpoints such as a local Ollama |
| Voice | Qwen, Doubao, Xiaomi MiMo |
| Speech input | Qwen, Paraformer, Doubao, Xiaomi MiMo |

The default option, 自动 (Auto), uses free quota first and switches to the next model when the quota runs out.

> [!IMPORTANT]
> Free-quota data in the app is based on **the author's account**. It does not sync with providers and may not match your account. Refer to your provider's console for actual quotas. To avoid charges, enable "stop when free quota is used up" in Model Studio and select models manually in Settings. Volcengine starts billing as soon as the free quota is used up.

## Shortcuts

| Key | Action |
|---|---|
| Hold `Ctrl` | Talk; release to send. Only the right `Ctrl` works in Game mode. The key can be changed in Settings |
| `Ctrl + M` | Microphone on or off |
| `Ctrl + J` | Collapse or expand the chat |
| `Ctrl + F` | Search the chat |
| `Ctrl + R` | Regenerate the last reply |
| `Ctrl + K` | Switch character |
| `Ctrl + ,` | Settings |
| `F11` | Full screen |

## Privacy

- **The screen is read only while Work, Game or Watch mode is on.** When image recognition is needed, screenshots are sent to the model provider you selected. Apps can be excluded.
- Chat text, voice and images are sent to the providers you selected to generate replies. This project does not operate a server.
- Chats, memories and API keys are stored encrypted on your PC. The encryption key is protected by your Windows account, so the data cannot be opened on another PC or account. Exports exclude API keys by default.
- Game mode uses only screenshots and official read-only game interfaces. It does not read game memory or inject into processes. Game policies may change; review them before use.

## Development

```
lib/
  data/           model APIs, speech, storage, backup
  domain/         companion logic, memory, proactive messages, game state
  presentation/   interface
assets/
  web/            VRM avatar page (three.js + three-vrm)
  scenes/         models, baked light and motions for the seven rooms
  models/         character models (sources in CREDITS.md)
windows/runner/   screen capture, window text, offline OCR, voice detection
tool/             Blender scripts for rooms and motions, checks and probes
test/             automated tests
```

```powershell
flutter analyze
flutter test
Get-ChildItem test\*.cjs | ForEach-Object { node $_.FullName }
```

The front-end script tests need Node.js 18 or later. See [log.md](./log.md) (in Chinese) for the change history. Some scripts in `tool/` contain paths from the author's PC and must be edited before use.

## Credits and license

The code is under the [MIT License](./LICENSE). **Models, motions and audio are not covered by MIT** and are subject to their own terms:

- The original models of **Su Wan, Ram and Rem** are by [Mijuuri](https://hub.vroid.com/en/users/51182197). This project modified their clothing and materials. Redistribution requires credit to the author.
- **Lin Xiaoman and Xia Ning** are based on pixiv's official VRoid sample models. **Shen Zhiyi and Wen Nian** were made in VRoid Studio.
- Some motions come from Mixamo. Ambient sounds come from Freesound, Blanket and Moodist.
- Full lists, in Chinese: [character models](./assets/models/CREDITS.md) and [ambient sounds](./assets/ambience/CREDITS.md).

Ram and Rem are characters from *Re:ZERO -Starting Life in Another World-* and belong to their rights holders. This is an unofficial fan project with no connection to them. Their voices here are original designs, and no voice actor recordings were used.

Built with Flutter, Riverpod, Hive, three.js, @pixiv/three-vrm, Silero VAD, ONNX Runtime and Open-Meteo.
