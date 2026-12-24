<div align="center">

# 💗 AI Girlfriend (AI Girlfriend VRM Companion)

> A local-first 3D VRM AI companion for Windows & Android built with Flutter, Three.js, and `@pixiv/three-vrm` — featuring streaming voice interaction, formant lip-sync, long-term memory, distinct character personas, low-latency multi-frame gaming companionship, native work-text perception, and EAC-safe Apex Legends HUD / official GSI integration.

![Flutter](https://img.shields.io/badge/Flutter-3.2%2B-02569B?logo=flutter&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20Android%20%7C%20Web-blue)
![Language](https://img.shields.io/badge/Dart-3.2%2B-0175C2)
![License](https://img.shields.io/badge/License-MIT-yellow)

**中文文档**: [README.md](./README.md)

</div>

---

## ✨ Highlights (v3.3 — Game Mode & Low-Latency Perception Upgrade)

### 1. Enhanced Gaming Companionship & Low-Latency Multimodal Perception
- **Single-Hop Multi-Frame Direct Vision (`directGameVision`)**: When the active chat model natively supports vision (e.g., DeepSeek V4.1 Flash, Doubao Seed Evolving, Xiaomi MiMo v2.6 Flash), Game and Watch modes maintain a local 3-frame DXGI in-memory ring buffer (zero cloud cost, deduplicated, 12s TTL) and attach the latest 2–3 chronological frames in a single call — cutting 3–5s of two-hop describe-then-chat latency while giving causal awareness of what just happened ([lib/domain/companion/screen_sense.dart](lib/domain/companion/screen_sense.dart), [lib/domain/companion/companion_controller.dart](lib/domain/companion/companion_controller.dart)).
- **Fresh, App-Isolated Screen Journal**: In Game and Watch modes, screen journal context tightens to **90 seconds** (up to 4 entries) with relative timestamps (`just now` / `Xs ago`) and active-app isolation so stale windows never bleed into live match banter ([lib/domain/companion/screen_journal.dart](lib/domain/companion/screen_journal.dart)).
- **Apex Legends Dedicated HUD State Machine (100% EAC-Safe)** ([windows/runner/native_perception.cpp](windows/runner/native_perception.cpp), [lib/domain/companion/game_state/apex_hud_tracker.dart](lib/domain/companion/game_state/apex_hud_tracker.dart)):
  - Pure external DXGI Desktop Duplication frame analysis — **zero process memory reads, zero hooks, zero DLL injection**; automatically detects both native **16:10 (`1920×1200`)** and **16:9** (native or letterboxed) game viewports.
  - **Sub-2ms Bottom-Left Pixel Analysis**: Accurately reads player HP%, Evo Shield tier (`white / blue / purple / red / gold`) & percentage, and knocked-down state with multi-row structural validation to prevent lobby false positives.
  - **Hash-Gated Local WinRT Offline OCR (`en-US`, 2x Upscaled)**: Parses top-right `SQUADS LEFT / PLAYERS LEFT / KILLS / ASSISTS / DAMAGE`, kill feed (`KNOCKED DOWN / ELIMINATED`), and center banners (`YOU ARE THE APEX CHAMPIONS`, `SQUAD ELIMINATED`, `ROUND RING CLOSING`).
  - **Instant Event Reactions (with Anti-Spam Cooldowns)**: Detects **shield broken**, **low HP (<35%)**, **knocked down**, **kills**, **damage spikes**, **final ring (≤3 squads)**, **win**, and **squad elimination**, bypassing silence timers to react immediately with structured match telemetry + recent frames.
- **Official Read-Only Game State Integration (GSI)** ([lib/domain/companion/game_state/official_gsi_adapters.dart](lib/domain/companion/game_state/official_gsi_adapters.dart)):
  - **League of Legends**: Polls Riot's official local read-only endpoint `https://127.0.0.1:2999/liveclientdata/allgamedata` (champion, HP%, KDA, kill/death, Dragon/Baron events).
  - **CS2 & Dota 2**: Built-in loopback-only HTTP GSI listener (`127.0.0.1:39127`) with one-click copy of official `gamestate_integration_aigirlfriend.cfg` and live status preview right in Settings.

### 2. Screenshot-Free Work Mode (`<150ms` Native Text & Offline OCR)
- **Windows UI Automation + Clipboard + WinRT `Windows.Media.Ocr`** ([windows/runner/native_perception.cpp](windows/runner/native_perception.cpp), [lib/domain/companion/work_context_sense.dart](lib/domain/companion/work_context_sense.dart)):
  - Reads focused editor/document text, text selections, and browser URLs directly via `IUIAutomation`, plus sequence-guarded clipboard updates;
  - Persistent background MTA worker thread caches Windows built-in `Windows.Media.Ocr` (`zh-Hans-CN` & `en-US`) for ~100ms offline OCR fallback on custom-rendered IDEs and terminals without blocking the UI thread.
  - **Secret Redaction & Smart Routing**: Respects `blockedApps` privacy lists and automatically scrubs API keys, JWTs, Bearer tokens, passwords, and 32+ char hex secrets; skips blurry cloud screenshots whenever clean native text is available, automatically falling back to screenshots only for visual/design apps (Photoshop, Figma, Blender, etc.) or explicit visual questions.

### 3. 3D VRM Avatars, Distinct Personas & Expressive Audio-Visual Polish
- **7 Distinct Preset Characters with Per-Character Chattiness** ([lib/data/preset_characters.dart](lib/data/preset_characters.dart)):
  - 7 bundled, GLB-optimized offline VRM avatars (~61.1 MB total): Gentle Senpai (*Su Wan*), Cheerful Childhood Friend (*Lin Xiaoman*), Tsundere Deskmate (*Xia Ning*), Elegant Onee-san (*Shen Zhiyi*), Healing Neighbor (*Wen Nian*), Ram, and Rem — plus external `.vrm` import ([lib/data/custom_vrm_store.dart](lib/data/custom_vrm_store.dart)) and WeChat chat-log tone mimicry.
  - Each preset has a distinct speaking style and proactive chattiness multiplier (e.g., lively neighbor *Wen Nian* `0.65`, childhood friend *Lin Xiaoman* `0.72`, composed *Shen Zhiyi* `1.15`), paired with a **10–300s proactive interval `RangeSlider`** in Settings.
- **Natural Lip-Sync, Layered Emotions & Smooth Motion Blending**:
  - **4-Band Speech Formant + Sibilant Lip-Sync** ([assets/web/js/lip-sync.js](assets/web/js/lip-sync.js)) separating `ou / oh / aa / ee / ih` visemes cleanly.
  - **8 Layered Emotions with ±3% Micro-Breathing & Blush** ([assets/web/js/emotion-driver.js](assets/web/js/emotion-driver.js)), natural double-blink and gaze tracking ([assets/web/js/eye-life.js](assets/web/js/eye-life.js), [assets/web/js/presence.js](assets/web/js/presence.js)).
  - **Quintic `smootherstep` + Equal-Power Crossfade Idle Return** ([assets/web/vrm_viewer.html](assets/web/vrm_viewer.html), [assets/web/js/gesture-library.js](assets/web/js/gesture-library.js)), head-pat / cheek-poke / high-five interactions, 8 dynamic particle backgrounds with synchronized scene lighting, and a **3D Photo Studio** PNG exporter ([lib/presentation/widgets/photo_studio_overlay.dart](lib/presentation/widgets/photo_studio_overlay.dart)).

### 4. Multi-Provider Voice/LLM Pipeline, Native Ambient Audio & Memory
- **Mix-and-Match AI Backends**: Independently choose providers for Chat, Vision, TTS, and ASR across **DeepSeek**, **Volcano Engine Ark / Doubao**, **Xiaomi MiMo**, **Alibaba DashScope (Qwen)**, **Zhipu**, or **custom OpenAI-compatible endpoints** (including local Ollama with optional empty API key) ([lib/data/llm_provider.dart](lib/data/llm_provider.dart)).
- **Anti-Stutter Streaming TTS & Reliable Voice Input**:
  - Clause-coalescing `SpeechFeed` + `playPcm` 650ms initial cushion & 300ms underrun re-buffering eliminates mid-sentence audio stutter ([lib/domain/voice_provider.dart](lib/domain/voice_provider.dart)); adaptive `EnergyVad` handles push-to-talk and open-mic interruption cleanly with muted-microphone diagnostics ([lib/domain/companion/voice_input.dart](lib/domain/companion/voice_input.dart)).
  - Supports image attachments, Windows `Ctrl+V` `CF_DIB` clipboard paste, streaming cancellation (`CancelToken`), replay, regenerate, and chat search.
- **Four Companion Modes + Study Pomodoro + Native Field-Recording Ambient Mixer**:
  - **Chat / Work / Game / Watch** modes (each screen-aware mode offers a 3–300s capture interval slider) plus **Study Companion** Pomodoro focus timer.
  - **Native Flutter Multi-Track Ambient Audio Mixer** ([lib/data/ambient_audio_mixer.dart](lib/data/ambient_audio_mixer.dart)): 5 bundled CC0 / Public Domain seamless stereo field recordings (Rain, Fireplace, Ocean, Cafe, Forest — `assets/web/audio/*.mp3`) played natively via `audioplayers` so audio stays alive across subpages and hidden pet/game windows, with independent volume and 60s sleep fade-out.
- **Long-Term Memory, Closeness Milestones & Safe Local Tools**:
  - 200-fact long-term memory with Chinese 2-gram/IDF retrieval ([lib/domain/companion/memory_service.dart](lib/domain/companion/memory_service.dart)), 5-tier closeness badges & monthly diary calendar ([lib/presentation/pages/memory_page.dart](lib/presentation/pages/memory_page.dart)), AI-generated daily routines, solar/lunar holiday awareness & keyless Open-Meteo city weather ([lib/domain/companion/world_context.dart](lib/domain/companion/world_context.dart)).
  - Strictly allowlisted local tool execution: `set_timer`, `add_reminder`, `change_background`, `switch_mode`, `toggle_white_noise` ([lib/domain/companion/companion_tools.dart](lib/domain/companion/companion_tools.dart)).

### 5. Local-First Privacy & Security
- **Hive AES-256 Encryption + Windows DPAPI Key Custody** ([lib/data/hive_cipher_store.dart](lib/data/hive_cipher_store.dart)): All local settings, API keys, chat history, and memories are AES-256 encrypted, with the master key protected per Windows user via `CryptProtectData`.
- **Loopback-Only Local Services**: Asset serving and GSI endpoints bind strictly to `127.0.0.1` with canonical path-traversal guards.
- **JSON Backup & Restore**: Export/merge characters, chats, memories, and profile with all API keys stripped by default ([lib/data/backup_service.dart](lib/data/backup_service.dart)).

---

## 🚀 Local Setup & Build

### Prerequisites

| Dependency | Version | Purpose |
| --- | --- | --- |
| [Flutter SDK](https://docs.flutter.dev/get-started/install) | ≥ 3.2.0 (3.24.5+ recommended) | Core framework |
| [Visual Studio 2022](https://visualstudio.microsoft.com/downloads/) | "Desktop development with C++" + Windows 10/11 SDK | Windows native bridge (DXGI, UI Automation, WinRT OCR, DPAPI) |
| [Node.js](https://nodejs.org/) | ≥ 18 | Run `test/*.cjs` WebView JS test suite |
| [Android Studio](https://developer.android.com/studio) | Latest stable | Build Android APK (optional) |

> ⚠️ **ASCII Path Requirement**: Keep the repository under a **pure ASCII path** (e.g., `D:\ai_girlfriend`) on Windows to prevent Flutter `impellerc` shader compilation errors on non-ASCII paths.

### Quick Commands

```powershell
# 1. Install dependencies & run static analysis
flutter pub get
flutter analyze lib test

# 2. Run all Dart / Widget unit tests (421 tests)
flutter test --reporter=compact

# 3. Run all WebView JS unit tests (108 tests)
node --test test\*.cjs

# 4. Run on Windows desktop
flutter run -d windows

# 5. Build release binaries
flutter build windows --release
# Output: build/windows/x64/runner/Release/ai_girlfriend.exe

flutter build apk --release --split-per-abi
```

> 🔑 **API Key Configuration**: All API keys are configured directly inside the app (**Settings** page) and encrypted locally via Hive AES-256 + Windows DPAPI. No source edits or hardcoded keys are required (`lib/core/secrets.dart` is optional and `.gitignore`-excluded).

---

## 📁 Project Structure

```text
lib/
├── main.dart                           # Entry point & encrypted Hive initialization
├── core/                               # Constants, theme, emotion mapping, backgrounds
├── data/                               # LLM/TTS/ASR APIs, ApiKeys, HiveCipherStore, AmbientAudioMixer, DesktopBridge
├── domain/
│   ├── companion/                      # CompanionController, ScreenSense, ScreenJournal, WorkContextSense,
│   │   ├── game_state/                 # ApexHudTracker, LolLiveClientAdapter, ValveGsiServer, GameStateService
│   │   └── ...                         # ProactivePolicy, MemoryService, MoodService, DailyLife, WorldContext, Tools
│   └── ...                             # Riverpod providers (character, chat, voice, background)
├── models/                             # Character, Message, CharacterNames
└── presentation/
    ├── pages/                          # Splash, Home, Character List/Create, Memory, Settings
    └── widgets/                        # 3D AvatarDisplay, AmbientNoisePanel, PhotoStudioOverlay, StudyPanel, ModelKeyCard

windows/runner/
├── desktop_bridge.h / .cpp             # DXGI capture, WinMM mic, DPAPI, tray, pet window, clipboard
└── native_perception.h / .cpp          # IUIAutomation, WinRT Windows.Media.Ocr worker, EAC-safe Apex HUD analyzer

assets/
├── models/                             # 7 optimized offline VRM models (*.vrm)
├── animations/                         # 10 VRMA motion clips (*.vrma)
├── web/                                # three.js / three-vrm viewer, lip-sync, emotion-driver, gesture-library
└── web/audio/                          # 5 seamless CC0/Public Domain stereo ambient loops (*.mp3)
```

---

## 📦 Bundled Assets & Credits

### VRM Models (`assets/models/`)

| Model | Character | Source |
| --- | --- | --- |
| `senpai.vrm` | Gentle Senpai (*Su Wan*) | [VRoid Hub](https://hub.vroid.com/en) |
| `genki.vrm` | Cheerful Childhood Friend (*Lin Xiaoman*) | [VRoid Hub](https://hub.vroid.com/en) |
| `tsundere.vrm` | Tsundere Deskmate (*Xia Ning*) | [VRoid Hub](https://hub.vroid.com/en) |
| `oneesan.vrm` | Elegant Onee-san (*Shen Zhiyi*) | [VRoid Hub](https://hub.vroid.com/en) |
| `iyashi.vrm` | Healing Neighbor (*Wen Nian*) | [VRoid Hub](https://hub.vroid.com/en) |
| `ram.vrm` | Ram | [VRoid Hub](https://hub.vroid.com/en) |
| `rem.vrm` | Rem | [VRoid Hub](https://hub.vroid.com/en) |

### VRMA Animations & Ambient Audio
- **VRMA Clips (`assets/animations/`)**: 10 motion clips from [Mixamo](https://www.mixamo.com/).
- **Ambient Field Recordings (`assets/web/audio/`)**: 5 seamless stereo MP3 loops (`rain.mp3`, `fireplace.mp3`, `ocean.mp3`, `cafe.mp3`, `forest.mp3`) derived from CC0 / Public Domain recordings curated by Moodist (Pixabay/CC0) and Blanket (Public Domain/CC0).

### Open-Source Frameworks & Services
- [Flutter](https://flutter.dev/), [Riverpod](https://riverpod.dev/), [Hive](https://docs.hivedb.dev/), [three.js](https://threejs.org/), [@pixiv/three-vrm](https://github.com/pixiv/three-vrm), [audioplayers](https://pub.dev/packages/audioplayers), [shelf](https://pub.dev/packages/shelf)
- Supported AI platforms: DeepSeek, Volcano Engine Ark / Doubao, Xiaomi MiMo, Alibaba DashScope (Qwen), Zhipu, and OpenAI-compatible local servers (Ollama / LM Studio)

---

## 📄 License

Code in this repository is licensed under the [MIT License](./LICENSE).

**Asset Licensing Note**: Bundled VRM models and VRMA animations belong to their respective creators on VRoid Hub and Mixamo and are **not** covered by the MIT license. Please review and comply with each asset platform's terms before commercial use.

---

## 📬 Contact

- Repository: [https://github.com/chengfang77777-cell/ai-girlfriend](https://github.com/chengfang77777-cell/ai-girlfriend)
- Issues & PRs: [Issue Tracker](https://github.com/chengfang77777-cell/ai-girlfriend/issues)
