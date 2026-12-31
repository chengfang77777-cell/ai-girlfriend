<div align="center">

# 💗 AI Girlfriend

**A 3D companion who lives on your Windows desktop. She has her own room, talks, listens, remembers you, and keeps you company while you work, play, watch or study.**

![Version](https://img.shields.io/badge/version-4.20.2-ff6b9d)
![Platform](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4)
![Flutter](https://img.shields.io/badge/Flutter-3.24.5-02569B?logo=flutter&logoColor=white)
![License](https://img.shields.io/badge/code-MIT-yellow)

[简体中文](./README.md) | **English**

<a href="https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e3b49cf/docs/demo.mp4"><img src="docs/images/demo.webp" width="820" alt="Demo: chatting, petting the cat, New Year's Eve fireworks, switching characters"></a>

[▶ Watch the full demo (67 seconds, with sound)](https://fastly.jsdelivr.net/gh/chengfang77777-cell/ai-girlfriend@e3b49cf/docs/demo.mp4) · [Download](https://github.com/chengfang77777-cell/ai-girlfriend/raw/master/docs/demo.mp4)

</div>

> The app's interface, the characters and their default voices are in Chinese. There is no English interface yet.

---

## Seven characters, seven rooms

Each character has her own personality, voice and home. The light in the room follows the time of day (day, dusk, night, late night), rain and snow follow the weather, and the room is decorated for holidays. Click something on the table and she will take a sip, write a few lines or pet the cat.

| | | |
|:---:|:---:|:---:|
| <img src="docs/images/suwan.jpg" width="270"><br>**Su Wan** · gentle senior | <img src="docs/images/xiaoman.jpg" width="270"><br>**Lin Xiaoman** · lively childhood friend | <img src="docs/images/xianing.jpg" width="270"><br>**Xia Ning** · tsundere classmate |
| <img src="docs/images/zhiyi.jpg" width="270"><br>**Shen Zhiyi** · poised older woman | <img src="docs/images/wennian.jpg" width="270"><br>**Wen Nian** · sweet neighbor | <img src="docs/images/ram.jpg" width="270"><br>**Ram** |
| <img src="docs/images/rem.jpg" width="270"><br>**Rem** | | |

You can also write your own character and import your own `.vrm` avatar. Imported avatars don't come with a 3D room.

## What she can do

**Keep you company**

| Mode | What happens |
|---|---|
| Chat | Text, voice and pictures. **She does not see your screen** |
| Work | Reads window text on your PC first and takes a screenshot only when that fails. She knows what you are busy with and tries not to interrupt |
| Game | Watches the game with you, with dedicated rules for Apex Legends, CS2 and VALORANT |
| Watch | Watches shows with you and talks about the plot |
| Study | Pomodoro timer, background music and break reminders |

**Talk and listen**

- Hold `Ctrl` to talk, or leave the microphone open and just chat. You can interrupt her mid-sentence.
- Each of the seven characters has her own voice, with a few recordings to choose from.
- Lips, expressions and gestures follow what she says.

**Remember you**

- Long-term memory for things you told her, your preferences and your plans. Say "记住……" ("remember…") to save something on the spot. You can view, edit or delete any memory.
- Old chats: ask what that shop you mentioned was called and she will look up the exact words.
- Timetable and homework: use a picture, pasted text or an `.ics` file. She reminds you herself, without system notifications.
- Mood, closeness and a daily routine: she gets sleepy, happy and sometimes a little grumpy.

**Set the mood**

- Five ambient sounds: rain on the window, fireplace, ocean, café and forest, with volume control and a sleep timer.
- Enter your city and the weather outside her window, including its sound, follows the real weather.
- Mini window, transparent desktop pet, full screen and a photo studio.

## Getting started

There is no 4.x installer at the moment, so you need to build the app yourself. Version 2.5 under [Releases](https://github.com/chengfang77777-cell/ai-girlfriend/releases) is old and lacks most of the features above.

**You need**

- Windows 10 or 11 with the [WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/) (included in Windows 11)
- [Flutter 3.24.5](https://docs.flutter.dev/release/archive)
- Visual Studio 2022 with the "Desktop development with C++" workload
- A project path with **only ASCII characters and no spaces**

**Build**

```powershell
git clone https://github.com/chengfang77777-cell/ai-girlfriend.git
cd ai-girlfriend
Copy-Item lib\core\secrets.dart.template lib\core\secrets.dart
flutter pub get
flutter build windows --release
```

`secrets.dart` is only a placeholder the build needs. Leave it as it is and enter your keys in the app.

The app is at `build\windows\x64\runner\Release\ai_girlfriend.exe`.

**First launch**

Open 设置 (Settings), choose a model and enter an API key for each of 语言 (language), 识图 (vision), 语音 (voice) and 语音输入 (speech input), then click 测试连接 (Test connection). Each can use a different provider, and one provider is enough to start chatting.

## Supported models

| Used for | Providers |
|---|---|
| Language and vision | Alibaba Cloud Model Studio (Qwen, DeepSeek, Kimi), Volcengine Ark (Doubao, DeepSeek, Kimi), Xiaomi MiMo, the official DeepSeek API, and any OpenAI-compatible endpoint such as a local Ollama |
| Voice | Qwen, Doubao, Xiaomi MiMo |
| Speech input | Qwen, Paraformer, Doubao, Xiaomi MiMo |

The default option, 自动 (Auto), uses free quota first and switches to the next model when it runs out.

> [!IMPORTANT]
> The free-quota table in the app was checked against **the author's own account**. It does not sync with the providers, and your account is probably different. To avoid charges, rely on your provider's console, turn on "stop when free quota is used up" in Model Studio, and pick models by hand in Settings. Volcengine charges you as soon as the free quota is gone.

## Shortcuts

| Key | Action |
|---|---|
| Hold `Ctrl` | Talk; release to send. In Game mode only the right `Ctrl` works, because the left one is often crouch. You can change the key in Settings |
| `Ctrl + M` | Microphone on or off |
| `Ctrl + J` | Collapse or expand the chat |
| `Ctrl + F` | Search the chat |
| `Ctrl + R` | Regenerate the last reply |
| `Ctrl + K` | Switch character |
| `Ctrl + ,` | Settings |
| `F11` | Full screen |

## Privacy

- **She sees your screen only after you start Work, Game or Watch mode.** When a picture is needed, the screenshot goes to the model provider you chose. You can list apps she must not look at.
- Chat text, voice and pictures you send go to the providers you chose, to generate replies. This project has no server of its own.
- Chats, memories and API keys are stored encrypted on your PC. The key is protected by your Windows account, so the data can't be opened on another PC or account. Backups leave out API keys by default.
- Game mode uses only screenshots and the read-only interfaces the games provide. It does not read game memory or inject anything. Game rules can change, so decide for yourself whether to use it.

## Development

```
lib/
  data/           model APIs, speech, storage, backup
  domain/         companion logic, memory, proactive talk, game state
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

The front-end script tests need Node.js 18 or later. [log.md](./log.md) (in Chinese) records what changed in each version and why. Some scripts in `tool/` contain paths from the author's PC, so edit them before use.

## Credits and license

The code is under the [MIT License](./LICENSE). **Models, motions and audio are not covered by MIT** and have their own terms:

- The original models of **Su Wan, Ram and Rem** are by [Mijuuri](https://hub.vroid.com/en/users/51182197). This project changed their clothes and textures. You must credit the author if you redistribute them.
- **Lin Xiaoman and Xia Ning** are based on pixiv's official VRoid sample models. **Shen Zhiyi and Wen Nian** were made in VRoid Studio.
- Some motions come from Mixamo. Ambient sounds come from Freesound, Blanket and Moodist.
- Full lists, in Chinese: [character models](./assets/models/CREDITS.md) and [ambient sounds](./assets/ambience/CREDITS.md).

Ram and Rem are characters from *Re:ZERO -Starting Life in Another World-* and belong to their rights holders. This is an unofficial fan project with no connection to them. Their voices here are original designs, and no voice actor recordings were used.

Built with Flutter, Riverpod, Hive, three.js, @pixiv/three-vrm, Silero VAD, ONNX Runtime and Open-Meteo.
