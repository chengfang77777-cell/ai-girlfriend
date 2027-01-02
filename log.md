# ai_girlfriend_vrm 变更日志

## 2026-08-29

### 1. 密钥泄露排查（只读审计，未改动任何 Git 内容）

- 发现：两个远程仓库均为公开仓库（GitHub `chengfang77777-cell/ai-girlfriend`、Gitee `chengfang77777/aigirlfriend`），master 分支源码中存在两处硬编码 API Key：
  - `lib/data/storage_service.dart`（DeepSeek Key）
  - `lib/data/tts_service_web.dart`（MiMo TTS Key）
- 另发现：GitHub 仓库中 `build/app/outputs/flutter-apk/app-release.apk` 以 Git LFS 指针形式入库（本体约 161MB），AOT 产物内的字符串常量存在二次泄露面；Gitee 侧无该 APK（免费仓库不支持 LFS）。
- 本地 `lib/core/secrets.dart` 已被 `.gitignore` 忽略，且从未进入任何提交历史（`git log --all` 无记录），此部分无泄露。
- 处置：用户已在控制台吊销全部在用 Key；远程历史清理（filter-repo / BFG + force push）与 LFS 中的旧 APK 删除尚未执行，待用户确认后进行。

### 2. 新增功能：设置页支持自定义 MiMo TTS API Key

- `lib/core/constants.dart`：新增 `mimoApiKeyKey = 'mimo_api_key'`。
- `lib/data/storage_service.dart`：新增 `mimoApiKey` 读取访问器，并在 `init()` 中按 DeepSeek Key 的同款逻辑回填内置默认值。
- `lib/data/tts_service.dart`（桌面/移动端）与 `lib/data/tts_service_web.dart`（Web 端）：
  - 移除编译期常量 Key，改为运行时解析，优先级为「运行时注入 `apiKeyOverride` > 设置页保存的用户 Key > `secrets.dart` 内置 Key」。
  - 新增 `hasApiKey` 访问器；未配置密钥时直接返回空（Web 端回退到 Web Speech API），并输出提示日志。
- `lib/presentation/pages/settings_page.dart`：
  - 抽出通用组件 `_buildApiKeyCard`（标题/图标/输入框/显隐切换/保存/配置状态点/说明文案）。
  - 在「DeepSeek API Key」卡片下方新增「MiMo TTS API Key」卡片，保存后立即写入 Hive 并对后续 TTS 请求生效。
  - 修复原卡片输入时配置状态点不刷新的问题（`onChanged` 触发 `setState`）。

### 自检结果

- `flutter analyze`：19 条 info/warning，**0 error**；新增文件无告警（剩余告警均为既有代码）。
- `flutter build windows --debug`：构建成功，产物 `build\windows\x64\runner\Debug\ai_girlfriend.exe`（输出中 "Nuget is not installed" 为环境提示，不影响构建结果）。

### 3. 清空内置密钥（方案 A）

- `lib/core/secrets.dart` 中 `deepseekApiKey` / `mimoApiKey` 均置为空字符串，代码库内不再保留任何密钥明文。
- 影响：应用不再携带内置兜底 Key，密钥 100% 由设置页输入并存入本地 Hive。
- 注意：已安装过旧版本的应用，其 Hive 中仍残留已吊销的旧 Key，需用户在设置页清空后重新填入新 Key（卸载重装或清数据亦可）。
- 复检：`flutter analyze` 仍为 19 条 info/warning、0 error，与改动前一致。

### 4. 角色列表预设卡片底部溢出修复

- 现象：角色管理页预设角色横排列表底部出现黄黑 overflow 指示条（"BOTTOM OVERFLOWED BY 5-8 PIXELS"）。
- 根因：[lib/presentation/pages/character_list_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/character_list_page.dart) 用 `SizedBox(height: 220)` 强制约束横向 ListView 高度，在系统文字放大或标签换行时卡片自然高度超过 220，触发溢出。
- 修复：将固定高度从 `220` 调为 `250`，留出富余空间以适配文字缩放与标签换行。
- 复检：`flutter build windows --debug` 构建成功，产物 `build\windows\x64\runner\Debug\ai_girlfriend.exe`。

### 5. 新增小米 MiMo 对话模型（可替换 DeepSeek）

- 新增 [lib/data/llm_provider.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/llm_provider.dart)：声明式供应商配置（id / 名称 / baseUrl / 模型名 / 认证头类型 / 生成长度参数名），内置 `LlmProvider.deepseek` 与 `LlmProvider.mimo` 两个常量，并提供 `fromId` 回退。
- [lib/core/constants.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/core/constants.dart)：新增 `mimoBaseUrl`、`mimoChatModel = 'mimo-v2.5-pro'`、`llmProviderKey`。
- [lib/data/deepseek_api.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/deepseek_api.dart)：改为配置驱动，新增可选参数 `provider`（默认 DeepSeek，向后兼容）；`_buildApiUrl` 用 `provider.baseUrl`，`_buildRequestBody` 用 `provider.model` 并按供应商选择 `max_tokens` / `max_completion_tokens`，`_buildHeaders` 按供应商选择 `Authorization: Bearer` / `api-key`。**提示词构建与回复后处理（system prompt、上下文窗口、情绪/动作修正、括号清理、JSON 解析）完全复用同一份代码，两个供应商行为一致。**
- [lib/domain/chat_provider.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/chat_provider.dart)：新增 `llmProviderProvider`；原 `deepseekApiProvider` 更名为 `llmApiProvider`，按当前供应商取对应 Key（MiMo 复用 TTS 的 MiMo Key，DeepSeek 用 DeepSeek Key）。
- [lib/presentation/pages/home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)：同步新 provider 名，未配置 Key 时的提示文案随供应商动态变化。
- [lib/presentation/pages/settings_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)：新增「对话模型」选择卡片（DeepSeek / 小米 MiMo，单选并写入 Hive）；MiMo Key 说明改为「用于语音合成与 MiMo 对话模型」；关于页「AI 模型」显示当前供应商与模型名。
- 模型选型依据：官方文档 [模型列表](https://mimo.mi.com/docs/zh-CN/quick-start/summary/model)（2026-07-15 更新）与 [首次调用 API](https://mimo.mi.com/docs/zh-CN/quick-start/summary/first-api-call)（2026-07-16 更新）——V2 系列（mimo-v2-pro / flash）已于 2026-06-30 下线，当前文本模型为 `mimo-v2.5-pro`（推理/长文本）与 `mimo-v2.5`（全模态）；OpenAI 兼容 base_url 为 `https://api.xiaomimimo.com/v1`，认证头为 `api-key`。

### 自检结果（本轮）

- `flutter analyze`：19 条 info/warning，**0 error**（与改动前基线一致）。
- `flutter test test/llm_provider_test.dart`：3 项全部通过（DeepSeek/MiMo 配置值、`fromId` 回退逻辑）。
- `flutter build windows --debug`：构建成功，产物 `build\windows\x64\runner\Debug\ai_girlfriend.exe`。

### 6. 修复「对话模型无法切换到 MiMo」

- 现象：设置页点选「小米 MiMo」后选中态立刻弹回 DeepSeek，实际调用仍是 DeepSeek。
- 根因：`llmProviderProvider` 原本是普通 `Provider`，其结果**只计算一次并永久缓存**。虽然 `onChanged` 已把选择写入 Hive，但重建时 `ref.read` 拿到的仍是缓存中的 `deepseek`。（音色选择能正常切换，是因为它每次 build 直接用 `storage.getSetting` 实时读 Hive，未经过 Provider 缓存。）
- 修复：
  - [lib/domain/chat_provider.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/chat_provider.dart)：`llmProviderProvider` 由 `Provider` 改为 `StateProvider`，初始值仍从本地存储读取。
  - [lib/presentation/pages/settings_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)：改用 `ref.watch` 监听供应商状态；`onChanged` 中 `await` 写入 Hive 后同步更新 `ref.read(llmProviderProvider.notifier).state`，使 `llmApiProvider` 与 `chatNotifierProvider` 自动重建，切换即时生效且重启后保持。
- 复检：`flutter analyze` 19 条 info/warning、0 error；`flutter build windows --debug` 构建成功。

### 7. MiMo 默认模型降配 + 清除聊天记录功能

- 模型降配：`AppConstants.mimoChatModel` 由 `mimo-v2.5-pro` 改为 `mimo-v2.5`（性价比更高），`LlmProvider.mimo` 的说明文案同步更新；单元测试断言同步为 `mimo-v2.5`。需要更强推理时，只需把该常量改回 `mimo-v2.5-pro`。
- [lib/data/storage_service.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/storage_service.dart)：新增 `clearAllMessages()`，清空 messages Box 与内存缓存。
- [lib/domain/chat_provider.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/chat_provider.dart)：`ChatNotifier` 新增 `clearChat(characterId)` 与 `clearAllChats()`。
- [lib/presentation/widgets/character_card.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/character_card.dart)：新增 `onClearChat` 回调与「清除聊天记录」菜单项（带二次确认对话框）；菜单显示条件由「非预设角色」改为「提供了任一操作」，因此**预设角色也支持清除聊天记录**。
- [lib/presentation/pages/character_list_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/character_list_page.dart)：预设角色与自定义角色卡片均接入 `onClearChat`，清完后刷新消息并弹出提示。
- [lib/presentation/pages/settings_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)：关于卡片下方新增红色「清除所有聊天记录」入口，点击弹出二次确认（`AlertDialog`，取消 / 确定清除），确认后清空全部角色记录并刷新。

### 自检结果（本轮）

- `flutter analyze`：19 条 info/warning，**0 error**（与基线一致）。
- `flutter test test/llm_provider_test.dart`：3 项全部通过（DeepSeek 配置、MiMo 配置含新模型名 `mimo-v2.5`、`fromId` 回退）。
- `flutter build windows --debug`：构建成功，产物 `build\windows\x64\runner\Debug\ai_girlfriend.exe`。

### 8. 聊天页（每个角色界面）新增清除聊天记录按钮

- [lib/presentation/pages/home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)：AppBar `actions` 最左侧新增「清除聊天记录」圆形按钮（`Icons.delete_sweep_outlined`，未选择角色时置灰不可点，样式与切换角色/设置按钮一致）。
- 点击后弹出二次确认，文案明确「仅清除该角色的对话，其他角色的记录不受影响」；确认后调用 `ChatNotifier.clearChat(character.id)` 只清当前角色，刷新消息列表并提示。
- 与已有入口的关系：角色管理页卡片菜单的「清除聊天记录」（针对选中角色）与设置页的「清除所有聊天记录」（全部角色）保持不变，三个入口各有分工。

### 自检结果（本轮）

- `flutter analyze`：19 条 info/warning，**0 error**（与基线一致，新增代码无告警）。
- `flutter build windows --debug`：构建成功，产物 `build\windows\x64\runner\Debug\ai_girlfriend.exe`。

### 9. Release 构建（Windows + Android）

使用 SDK：`D:\AIcursorclaude\flutter3245`（与 `android/local.properties` 中的 `flutter.sdk` 一致）。

- `flutter build windows --release` → `build\windows\x64\runner\Release\ai_girlfriend.exe`，构建成功。
- `flutter build apk --release --split-per-abi` → 三个分包，均构建成功：
  - `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`（约 130.8MB，主流手机用这个）
  - `build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk`（约 128.4MB，老款 32 位机型）
  - `build\app\outputs\flutter-apk\app-x86_64-release.apk`（约 131.9MB，模拟器/个别平板）

注意事项：

1. APK 体积大（约 130MB）是因为 assets 内含 VRM 模型与 WebView 前端资源。**分发走 GitHub Releases（免费单文件上限 2GB），不要用 Git 仓库托管**——Gitee 免费仓库不支持 LFS 且有单文件 100MB 限制，且历史上已有 APK 误入 Git 的教训。
2. 当前 release 使用 debug 签名（`android/app/build.gradle` 中 `signingConfig = signingConfigs.debug`），可正常安装自用，上架应用商店前需配置正式签名。
3. 由于内置密钥已清空（`secrets.dart` 为空），**新安装的应用首次使用必须在「设置」中填入 DeepSeek / MiMo API Key**，否则发消息会提示去设置页配置。
4. 构建产物均位于 `build/` 目录，已被 `.gitignore` 排除，不会被提交。

### 10. Git 提交与发布（用户授权执行）

**执行前备份**：`D:\AIcursorclaude\ai_girlfriend_vrm_backup_20260829.bundle`（`git bundle create --all`，237.9MB，含全部 refs，可用于回滚）。

**步骤与结果**：

1. `git fetch --all` 拉取远程最新，发现 GitHub 有 2 个本地没有的提交（`f29b86c Update README.md`、`e9ece1b github--version_1.0`），先整合再推送，避免覆盖。
2. 工作区改动提交为 `0daf614 version_2`（含删除旧 APK、新增 `llm_provider.dart` / `log.md` / `llm_provider_test.dart`）。
3. `git merge -X ours github/master` 合并 GitHub 独有提交（`.gitattributes` / `README.md` / `README_EN.md` 的更新）。
4. `git-filter-repo --invert-paths --path build/app/outputs/flutter-apk/app-release.apk --force`：把 161MB 的 APK（LFS 指针）从**全部提交历史**中彻底移除。15 个 commit 被重写，新 HEAD `503a840`。
5. 校验：`git log --all -- <apk 路径>` 为空、`git ls-files` 无 .apk、工作区无该文件。
6. Force push 到两个远程（本地 `dev_cf` → 远程 `master`）：
   - GitHub：`f29b86c...503a840 forced update`
   - Gitee：`6f6e6cc...503a840 forced update`
   - 两个远程 master 现均为 `503a8401c34e3868a79f2d935a69d826d23a355e`
7. `git lfs prune` 清理本地 LFS 中已无引用的旧 APK 对象（161MB）。

**网络处理**：GitHub 的 SSH（22 端口）被网络层掐断，改用 HTTPS + `gh` 凭据临时认证完成 fetch/push，未修改全局 git config。

**发布**：GitHub Release `version_2` 已创建并上传三个 APK
<https://github.com/chengfang77777-cell/ai-girlfriend/releases/tag/version_2>

### 待办

- GitHub 服务端 Git LFS 中仍存有那个 161MB 的旧 APK 对象（历史引用已清除，本地副本已 prune）。若 LFS 存储/流量配额紧张，需在 GitHub 仓库 Settings 的 Git LFS 管理界面手动删除该对象。
- 历史提交中仍残留两处**已吊销**的 API Key 明文（`storage_service.dart`、`tts_service_web.dart` 的旧版本）。密钥已在控制台吊销，风险已解除；如需从历史中一并抹除，可再跑一次 `git-filter-repo --replace-text` 并重新 force push（需再重写一次历史）。
- 当前 release 使用 debug 签名，上架应用商店前需配置正式签名。
- 本机 log.md 的本次记录尚未提交，下次提交时一并推送。

## 2026-10-11 10:28:00

### 11. Git 规范与忽略策略升级（.gitattributes & .gitignore）

- **背景与根因**：
  - Windows 环境下修改代码频发 `LF will be replaced by CRLF` 告警，跨平台换行符未统一。
  - 项目包含数十个 VRM 模型与 VRMA 动作等大文件资产，缺乏显式 `binary` 声明，存在意外换行符损坏或文本 diff 性能损耗风险。
  - 本地生成了 `.codebuddy/` 等 AI 工具目录，且新增本地包 `packages/webview_windows` 后的子模块构建目录（`build/`、`.dart_tool/`）未被递归忽略。
- **改动成果**：
  - 更新 [.gitattributes](file:///d:/AIcursorclaude/ai_girlfriend_vrm/.gitattributes)：全局启用 `* text=auto`；跨平台源码与文本文件（Dart、JS、C++、CMake、Python、HTML 等）统一 `eol=lf`；Windows 批处理保持 `eol=crlf`；VRM、VRMA、GLB、PNG、WAV、TTF、APK、DLL 等资产显式声明为 `binary`。
  - 更新 [.gitignore](file:///d:/AIcursorclaude/ai_girlfriend_vrm/.gitignore)：保留既有全部规则；补全 AI/现代编辑器目录（`.codebuddy/`、`.cursor/`、`.windsurf/`）；补全 Visual Studio 深度忽略（`.vs/`、`*.vcxproj.user`）；改用递归规则（`build/`、`**/build/`、`**/.dart_tool/`）覆盖子包；补全 Python 缓存（`__pycache__/` 等）、Node 依赖（`node_modules/`）及 Android 签名凭据兜底（`key.properties`、`*.keystore`、`*.jks`、`*.aab`、`local.properties`）。
- **自检与验证**：
  - `git check-ignore -v` 实测：`.codebuddy/`、`.vs/`、`packages/webview_windows/.dart_tool/` 均精准命中。
  - `git check-attr -a` 实测：VRM/VRMA 文件正确识别为 `binary: set`，Dart/C++ 正确生效 `eol: lf`。

### 12. 移动端体验对齐与 Android Release 构建（2026-10-11 10:37:00）

- **背景与改动**：
  - 为了让手机端与 Windows 版功能表现完全一致，在 [lib/presentation/widgets/avatar_display.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/avatar_display.dart) 中补齐移动端支持：
    - `startHighFive()` 补齐移动端 `_mobileCtrl` 处理，支持通过 `runJavaScriptReturningResult` 触发击掌互动。
    - 移动端 WebView 初始化 `loadRequest` URL 增加 `background` 与 `motion` 查询参数，确保首帧即呈现指定背景与动态。
- **构建结果**：
  - 使用 Flutter SDK `D:\AIcursorclaude\flutter3245` 执行 `flutter build apk --release --split-per-abi` 构建成功：
    - [app-arm64-v8a-release.apk](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk)：131.0 MB（主流 Android 手机使用）
    - [app-armeabi-v7a-release.apk](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk)：128.6 MB（32 位老款机型）
    - [app-x86_64-release.apk](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/app/outputs/flutter-apk/app-x86_64-release.apk)：132.1 MB（模拟器/部分平板）
- **自检验证**：
  - `flutter test test/high_five_control_test.dart`：8 项测试全部通过。
  - `assembleRelease` 编译耗时 92.6s，产物完整落盘。

### 13. 中英双语文档同步与二进制产物入库安全审计（2026-10-11 10:40:00）

- **成果**：
  - 更新 [README.md](file:///d:/AIcursorclaude/ai_girlfriend_vrm/README.md) 与 [README_EN.md](file:///d:/AIcursorclaude/ai_girlfriend_vrm/README_EN.md)：
    - 功能特性全面覆盖：DeepSeek + 小米 MiMo 双大模型切换、专注伴读模式与静音机制、伴读音乐/白噪音、击掌互动（High-Five）、8 组动态粒子伴读背景、单角色/全局聊天记录清空。
    - 发布说明补充：补充分架构 APK（ARM64 / ARMv7 / x86_64）编译指南与规范，明确二进制包走 GitHub Releases 发布。
  - **Git 仓库二进制安全审计**：
    - `git check-ignore -v` 验证确认：`build/app/outputs/flutter-apk/*.apk` 与 `build/windows/x64/runner/Release/*.exe` 100% 命中 `.gitignore` 的 `build/` 与 `*.apk` 规则。
    - `git status` 与 `git ls-files` 验证确认：当前 Git 工作区与暂存区没有任何 `.apk` 或 `.exe` 文件，推送到远程仓库时**绝对不会包含任何二进制安装包**，彻底杜绝仓库臃肿或触发 Gitee 100MB 限制。

### 14. 产物精简：仅保留主流架构 arm64-v8a 安装包（2026-10-11 10:44:00）

- **成果**：
  - 严格遵循系统安全删除规范，使用回收站安全删除机制将 `app-armeabi-v7a-release.apk` 与 `app-x86_64-release.apk`（含 sha1 校验文件）移入 Windows 系统回收站。
  - 当前 `build/app/outputs/flutter-apk/` 目录下仅保留现代 Android 手机专属的 [app-arm64-v8a-release.apk](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk)（131.0 MB）。

### 15. 手机端学习伴读功能解除平台限制与重新编译（2026-10-11 10:58:00）

- **排错根因**：
  - [lib/presentation/pages/home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart) 顶栏的「陪我学习」入口此前遗留了 `if (Platform.isWindows && character != null)` 判定，击掌控制组件同样遗留了 `Platform.isWindows`，导致在 Android 手机端这两项功能被硬编码隐藏。
- **改动成果**：
  - 彻底移除 `Platform.isWindows` 限制，使伴读模式、白噪音音乐与击掌互动在移动端与 Windows 端完全统一呈现。
  - 适配移动端手势提示文案为「单指拖动转身 · 双指缩放」。
### 16. GitHub Releases 发布与双端远程同步完成（2026-10-11 11:35:00）

- **双端产物打包**：
  - Windows Release 最新构建完成，并将完整运行时打包为绿色免安装压缩包 `ai_girlfriend_windows_x64.zip`（125.7 MB）。
  - 手机端最新构建包 [app-arm64-v8a-release.apk](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk)（131.2 MB）。
- **远程代码与标签同步**：
  - 成功将本地最新提交（`bc0518c`）推送到 GitHub 与 Gitee 远程主分支（`github/master`、`origin/master`）。
  - 版本标签 `version_2.5` 已同步推送到两个远程仓库。
- **GitHub Release 发布成功**：
  - 发布页面：<https://github.com/chengfang77777-cell/ai-girlfriend/releases/tag/version_2.5>
  - 成功上传资产：
    1. `app-arm64-v8a-release.apk`（手机版）
    2. `ai_girlfriend_windows_x64.zip`（电脑绿色版）

## 2026-11-10 18:24

### 17. 项目目录瘦身（4065.7 MB → 883.2 MB，释放 3182.5 MB）

- **背景**：项目已复制到 `D:\AIClaude\ai_girlfriend_vrm`（原目录 `D:\AIcursorclaude\ai_girlfriend_vrm` 仍在）。`build/` 里的 CMake 缓存仍指向旧路径，属于既冗余又失效的中间产物。
- **移入回收站的内容**（全部被 `.gitignore` 忽略、未被 Git 跟踪，范围不超过 `flutter clean` 会清掉的东西）：
  - `build/app/intermediates`、`build/app/outputs/apk`（三个架构 APK 的重复副本）
  - `build/windows/x64` 下除 `runner/Release` 以外的全部内容（Debug 产物、插件中间库、CMake 文件），以及 `build/windows/app.so`
  - `build/test_cache`、`build/unit_test_assets`、`build/flutter_assets`、`build/native_assets`、三个 Android 插件中间目录、`build/.last_build_id`
  - `build/wheel-fix-source-20260920`（9 月 20 日的源码快照，已被 9-27 和 10-11 的提交覆盖）
  - `.dart_tool/flutter_build`、`windows/flutter/ephemeral`（下次构建自动重新生成）
- **保留**：可直接运行的 `build/windows/x64/runner/Release`、`build/ai_girlfriend_windows_x64.zip`、`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`、`build/verification`（文档引用的验证截图）、`.git`、全部源码与资源。
- **自检**：Release 目录清理前后均为 53 个文件、198975225 字节；`git status` 干净；`flutter analyze --no-pub`（Flutter 3.24.5）32 条 info/warning、0 error。清理后没有重新跑构建，下次 `flutter build` 会重新生成约 1 GB 缓存。
- **顺带发现（未改动）**：`AppConstants.mimoChatModel = 'mimo-v2.5'` 对应的模型已于 2026-10-21 下线（官方模型列表 2026-10-19 更新），当前文本模型为 `mimo-v2.6-pro` / `mimo-v2.6-flash`，MiMo 对话需要换模型名才能继续用。

## 2026-11-11

### 18. 桌面陪伴改造（仅 Windows）：看屏幕、主动搭话、语音输入、桌宠小窗、长期记忆

- **P0 修基线**：MiMo 对话模型改为 `mimo-v2.6-flash`，请求体带 `thinking: {type: disabled}`（v2.6 默认开深度思考）；`LlmProvider` 新增 `supportsVision` / `disableThinking`。
- **原生桥** `windows/runner/desktop_bridge.{h,cpp}`（通道 `ai_girlfriend/desktop`）：前台窗口与全屏判断、空闲时间、整屏截图转 JPEG（GDI+，自己的窗口涂灰）、桌宠小窗、显示/隐藏、托盘、按键说话轮询（`GetAsyncKeyState`，不装钩子、不注入）、麦克风（waveIn 16 kHz）。没有新增任何 pub 依赖。
- **Dart 层** `lib/domain/companion/`：`screen_sense`（状态判断 + 按节奏看图写屏幕日志，画面没变不重复看）、`proactive_policy`（本地规则挑时机）、`companion_controller`（总控：全屏时隐藏窗口、主动开口、托盘、语音）、`voice_input`（按键说话、开放麦断句、MiMo ASR）、`memory_service`（摘要 + 事实 + 日记）、`companion_settings`。`deepseek_api.dart` 新增 `proactiveMessage` / `describeScreen` / `completeText`，聊天可带截图；响应统一按 UTF-8 解码。
- **界面**：主页接入总控（麦克风按钮、状态提示、桌宠小窗布局）；设置页新增「桌面陪伴」分区。「看屏幕」默认关闭，需手动打开；全屏应用在前台时窗口自动隐藏、只留声音。
- **接口依据**（2026-11-10 核对 MiMo 官方文档）：图片理解用 `image_url` + Base64 Data URL；语音识别 `mimo-v2.5-asr` 用 `input_audio` + `asr_options`；价格 flash 输入 ¥1 / 输出 ¥2 每百万 Token，ASR ¥0.5/小时。
- **自检**：`flutter analyze` 0 error；`flutter test` 172 项全过（原 98 + 新 74）；实机探针 `tool/windows_companion_probe.dart` PASS（截图 1280x720、小窗 340x500 并能还原、窗口隐藏时语音能播完、托盘、麦克风采到 7 块数据）。
- **未验证 / 待办**：没有用真实 API Key 跑过看图、主动开口和语音识别，接口格式只对照了文档；探针里麦克风音量为 0..1（接近静音），需确认默认录音设备；桌宠小窗是带背景的小窗口，没有做透明抠像；回复没有做流式。
- **过程失误**：排查探针收尾的异常时误执行了一次 `git stash`，随即 `git stash pop` 恢复，暂存栈已清空，HEAD 仍是 `0e005e2`，未提交、未推送。

### 19. 桌面陪伴收尾（2026-11-11 14:48）

- **修掉一个既有问题**：探针收尾时的 `StateError: Cannot use "ref" after the widget was disposed` 来自 `home_page.dart` 的 `dispose()` 里调用 `ref.read`（改造前就有，只在主页被卸载时触发，会让后面的清理代码被跳过）。改为在 `initState` 里先取好 `VoiceNotifier`。
- **防御性修正**：`CompanionController` 释放后不再 `notifyListeners`；`Autostart` 在单元测试环境（`FLUTTER_TEST`）下不碰注册表。
- **新增界面测试** `test/companion_ui_test.dart`：桌宠小窗在 340x500 下不溢出、三个按钮可用、能切回大窗口；大窗口出现麦克风按钮和状态提示；设置页「桌面陪伴」分区在 390 / 1440 宽度下不溢出、开关能改并保存设置。
- **文档**：按用户要求，README 暂不更新，等最终版做出来、用户发话再写（中途加过一节，已原样撤回，两份 README 与仓库版本一致）。README 里的 MiMo 模型名仍是旧的 `mimo-v2.5`，届时一并改。
- **自检**：`flutter analyze` 0 error、32 条 info/warning（与改造前基线相同，没有新增）；`flutter test` 176 项全过；`flutter build windows --release` 成功；启动 Release 版冒烟检查，主页、形象、聊天记录正常，顶栏出现麦克风按钮。
- **发现的既有问题（未改）**：关闭窗口后进程要 7~8 秒才退出，退出码 `0xC000041D`（原生回调里的异常）。用 `build/ai_girlfriend_windows_x64.zip` 里的 version_2.5 对比，旧版同样如此（6.8 秒、同一退出码），不是这次引入的；这几秒内重新打开应用可能因为 Hive 文件还被占用而出问题。
- **体积**：开发过程中重新生成了构建缓存，目录当前约 2.27 GB（其中 `build/` 1.46 GB、`.dart_tool` 0.16 GB、`windows/flutter/ephemeral` 0.24 GB）；不再开发时可以按第 17 条的范围再清一次，保留 `runner/Release` 即可运行。

## 2026-11-12 00:58

### 20. 千问流式语音、工作陪伴 / 游戏陪伴、iOS 风玻璃界面（仅 Windows）

- **语音慢的根因**：原来每句话都走 `mimo-v2.5-tts-voiceclone`，MiMo 官方文档写明克隆/设计音色“低延迟流式暂未上线”，要等整段推理完才返回；对话也不是流式，整段回复写完才开始合成。
- **千问语音**（阿里云百炼 `qwen-audio-3.1-tts-flash`，协议按官方《Qwen-Audio-TTS WebSocket API》《声音设计 API 参考》实现）：新增 `lib/data/qwen_tts.dart`、`lib/data/voice_profiles.dart`。WebSocket 流式合成、连接复用（握手实测 0.6~4 秒，是出声慢的主要来源）；对话改为流式（`DeepSeekApi.sendMessage` 的 `onReplyDelta` / `onMeta`，`StreamedReplyParser` 增量取 reply），发消息的同时就开好合成任务，边写边读；音频以 MP3 分块经本地服务器转给播放器，口型同步方式不变。没填百炼 Key 时仍走 MiMo。
- **角色音色**：7 个预设角色各写了声音描述和 3 句会说的话，用“声音设计”接口生成专属音色（免费）；自定义角色用自己的声音描述。音色 ID 按“角色 ID + 描述”的哈希前缀在账号里查找或创建，本机缓存；设置页可试听、重新生成。实测各音色整体语速 4.0~5.1 字/秒，逗号停顿 0.3~0.5 秒、句末 0.4~0.7 秒；`sad / angry / surprised` 三种情绪在句首加情感标签（实测不会被念出来）。提示词里回复 JSON 改为 `emotion → action → reply` 的顺序，并要求按口语断句。
- **实测（本机，2026-11-11）**：整句直接合成，首次出声 2.9 秒（含找回音色），连接复用后 2.0 秒；从发消息到她出声 2.9~3.1 秒（DeepSeek 首字 1.0~1.5 秒）。费用按实测 Token 折合约 0.3 元 / 万汉字。改造前的 MiMo 链路没有留基线数据。
- **陪伴模式**：新增 `companion_mode.dart`（聊天 / 工作陪伴 / 游戏陪伴）。只有后两种才截图上传；聊天模式下不截图，窗口标题和应用名也不进提示词。模式只存在内存里，每次启动回到聊天。工作陪伴约 60 秒看一次、话最少；游戏陪伴约 20 秒看一次、进入 3 秒后藏窗口、每句话都附截图、不因没被搭理而退避。对话模型不能看图（DeepSeek）时进不去并提示。设置页的“看屏幕”开关改为说明文字。
- **界面**：新增 `lib/presentation/widgets/glass.dart`（模糊 30 + 提饱和 1.6 + 半透明白 + 边缘高光）。主页改为形象铺满窗口，顶部浮动导航带模式切换，右侧玻璃聊天面板可收起，左下状态条常驻显示是否在看屏幕；形象随面板自动让位（viewer 新增 `setStageInset`）。配色整体改为中性灰白底 + 石墨色主调 + 玫瑰色点缀，开关用系统绿；普通页面共用一层柔光背景，卡片半透明。
- **顺手修的既有问题**：本地服务器端口由系统随机分配，分到浏览器内核禁用的端口（实际遇到 6000）时页面被拦、形象永远加载不出来；现在遇到就换一个。
- **自检**：`flutter analyze` 0 error（32 条既有 info/warning，无新增）；`flutter test` 197 项全过；8 个 `.cjs` 脚本测试通过；`flutter build windows --release` 成功；实机探针 `tool/windows_voice_ui_probe.dart` PASS，并截图核对了主页、收起聊天、设置、角色列表四个界面。
- **没验证 / 没做**：工作陪伴、游戏陪伴没有在真机上带真实看图模型跑过（探针运行时对话模型选的是 DeepSeek，且不上传真实屏幕），只有单元测试；音色像不像真人需要用户自己听；播放器起播仍占 0.6~1 秒，可以再压；桌宠小窗的透明抠像、关闭窗口后进程拖 7~8 秒才退出（既有问题）未动；README 按用户要求仍未更新。

## 2026-11-12 02:05

### 21. 语音放缓变自然、开放麦说满两秒才打断、聊天背景全部重绘

- **语音急促的根因**：2026-11-11 生成的那批音色，去掉停顿后的发音速度是 5.2~8.5 字/秒（日常说话约 5~6），句子内部说得太赶；整体语速 3.2~5.2 字/秒看着正常，是被停顿拉平的。
- **改法**（声音描述全部换成用户给的原文）：`voice_profiles.dart` 每个角色拆成「音色设定」+「语气与节奏」，再接通用自然度后缀，三段一起交给声音设计接口；语速倍率统一 1.0（原来青梅、拉姆是 1.05）。合成每句话时把「语气与节奏 + 自然度后缀」作为 `instruction` 带上——官方文档《实时语音合成 · 指令控制》写明 `qwen-audio-3.1-tts-flash` 的系统、复刻、设计音色都支持。自定义角色的声音描述后面同样接上自然度后缀（描述最多留 400 字）。
- **实测**（`tool/voice_tune_probe.dart`，7 个角色各 3 句，2026-11-12）：新音色带指令时发音速度 4.3~6.2 字/秒、整体 2.8~5.0 字/秒；同一音色不带指令是 4.8~6.8 / 3.1~5.5，指令确实让节奏更松。指令 119~135 字，没有被念出来，也没有报错。应用内实测整句朗读首次出声 2.4 秒、连接复用后 1.2 秒，没有因为加指令变慢。
- **账号里的旧音色**：描述变了，音色名前缀跟着变，7 个新音色已建好；昨天那 7 个旧音色还留在百炼账号里（不占费用，额度 1000 个），没有删。
- **开放麦**（`voice_input.dart`）：她说话时听到你的声音不再立刻打断，要连续说满 2 秒（`VoiceInput.bargeInMs`，中间短暂换气算在内）才打断；没说满就停下的短句，如果她还在说，就当作随口应声丢掉（发出去的话她会马上改口回应，等于还是被打断）。她没在说话时和以前一样，一开口就算数；按键说话仍是按下即打断。`EnergyVad` 新增 `voicedMs`。
- **聊天背景**（`assets/web/js/companion-background.js` 重写绘制部分，8 张的 ID、名称、对外接口都不变）：星空（银河、新月、远山）、樱花（花枝、花树、落瓣）、房间（窗外晚霞、落地灯、串灯）、光晕（流动的彩色光场）、草地（蓝天白云、山坡、摆动的草）、黄昏（海上落日、波光）、冰雪（明暗分面的雪山、松树、飘雪）、夜空（极光、湖面、萤火）。`backgrounds.dart` 的描述和设置页色块同步更新。
- **流畅度的做法**：景物只在换背景或窗口尺寸变化时画一次存成底图（景深虚化也只在这时做）；每帧只把底图贴上去，再画几张预先做好的贴图，不做模糊、不建渐变（流星那一条除外）。拖动窗口改尺寸时先拉伸旧画面，停下 140 毫秒后再重画。实时层要用的云、极光贴图在烘焙时就做好，避免切换后第一帧现做。
- **刷新上限 30 → 60 帧**：本机两块屏幕是 200 Hz 和 239 Hz，页面每 5 毫秒一帧，背景却只有约 28 帧，飘落物会显得一顿一顿；实时层一次只花约 0.1 毫秒脚本时间，所以提到 60。对应的脚本测试和旧探针的预算一并改了。
- **实测**（Profile 构建，`tool/windows_voice_ui_probe.dart` 带 `PROBE_BACKGROUNDS=1`，每张 4 秒）：8 张背景下页面帧间隔平均 5.0、p95 5.1 毫秒，最大 15.1 毫秒，没有超过 25 毫秒的帧；实时层每次 0.07~0.15 毫秒、每秒 50 次；重画一张底图的脚本时间 0.2~2.9 毫秒。Flutter 侧 4 秒只采到约 8 帧（纹理刷新不走这项统计），光栅 p95 ≤ 1.7 毫秒，数据量小，只能说明没有发现问题。GPU 占用没有测。
- **深色背景上的玻璃**：星空、黄昏、夜空三张偏暗，顶栏和面板的深色文字对比不够；`BackgroundConfig` 新增 `dark`，这三张上玻璃改用更实的白（`Glass.barOnDark` / `panelOnDark`）。
- **自检**：`flutter analyze` 0 error（32 条既有 info/warning）；`flutter test` 201 项全过；`.cjs` 脚本测试 69 项全过；`flutter build windows --release` 成功（02:01）；实机探针 PASS，8 张背景都截图看过。
- **过程失误**：第一次跑界面探针时没有关掉陪伴总控，探针用的是真实聊天记录，她在 01:51 主动说了一句（“看你在那儿蹦蹦跳跳的…”），这句话被写进了温柔学姐的聊天记录，并多调用了一次对话模型。之后探针一律不启动总控。教训：在真实数据上跑的探针，先关掉一切会自己发消息的东西。
- **没验证**：新音色好不好听、两秒打断的手感，都需要用户自己试；开放麦的打断逻辑只有单元测试，没有用真实麦克风跑过。对话模型选小米 MiMo 时，这次实测首字 6.3 秒（单次），比昨天 DeepSeek 的 1.0~1.5 秒慢很多，出声慢主要卡在这里而不是语音。

## 2026-11-12 08:35

### 22. 识图模型对比实测（还没改代码，方案待确认）

- **做了什么**：把智谱、火山方舟两个新密钥存进应用设置（键名 `zhipu_api_key`、`ark_api_key`，只在 Hive 里，没有写进任何文件）；按官方文档核对了模型名和调用方式；用 7 张 1280×720、JPEG 质量 70 的图（和应用截图的规格一样）实测。游戏图 4 张来自 Steam 商店官方截图（Dota 2、PUBG、星露谷、文明 6），电脑屏幕 3 张是自己渲染的页面（代码编辑器报错、B 站热门、阿里云文档），没有用真实屏幕。
- **官方文档核对结果**（2026-11-12）：
  - 智谱：`glm-4.6v-flash`，`https://open.bigmodel.cn/api/paas/v4/chat/completions`，免费，`thinking: {type: disabled}` 可关思考。
  - 火山方舟：`doubao-seed-evolving`、`doubao-seed-2-1-lite-260915`、`doubao-seed-2-1-turbo-260628`，`https://ark.cn-beijing.volces.com/api/v3/chat/completions`，默认开深度思考，同样用 `thinking.type=disabled` 关。价格（元/百万 token，输入/输出）：Evolving 6/30，2.1-lite 0.8/2.7，2.1-turbo 3/15。
  - DeepSeek：现在只有 `deepseek-flash`（V4.1 Flash，**支持图像理解**）和 `deepseek-v4-pro`。应用里写的 `deepseek-chat` 实测会被路由到 `deepseek-flash` 且不带思考，所以应用其实已经在用 V4.1 Flash，只是代码里把它标成了“不能看图”。图片最多折算 1024 token。
  - 豆包语音合成 2.0：`https://openspeech.bytedance.com/api/v3/tts/unidirectional`（另有 WebSocket 双向流式），请求头 `X-Api-Key` + `X-Api-Resource-Id: seed-tts-2.0`，语气指令放 `additions.context_texts`。**方舟的 ark 密钥在这里无效**（实测 401 `Invalid X-Api-Key`）：豆包语音是另一个产品，要在豆包语音控制台单独建 API Key。
- **实测结果**（08:13~08:30，非高峰时段；“一句话记录”是应用每次截图真正发的请求，每个模型 21 次；“细节”是让模型尽量列出画面信息、限 900 token，对照 133 条人工核对过的事实）：

| 模型 | 一句话记录耗时（中位 / 90% / 最慢） | 失败 | 细节命中 | 游戏 | 电脑屏幕 | 每张图成本 |
|---|---|---|---|---|---|---|
| GLM-4.6V-Flash | 3.3 / 8.1 / 15.5 秒 | 3 次限流（429） | 77% | 51/64 | 51/69 | 免费 |
| Doubao-Seed-Evolving | 3.3 / 4.8 / 5.1 秒 | 0 | 90% | 60/64 | 60/69 | 约 ¥0.0093 |
| Doubao-Seed-2.1-lite | 3.2 / 3.5 / 5.2 秒 | 0 | 96% | 61/64 | 67/69 | 约 ¥0.0012 |
| Doubao-Seed-2.1-turbo | 4.6 / 5.8 / 7.4 秒 | 0 | 95% | 60/64 | 66/69 | 约 ¥0.0047 |
| DeepSeek V4.1 Flash | 1.9 / 2.5 / 3.2 秒 | 1 次连接中断 | 88% | 57/64 | 60/69 | 约 ¥0.0008~0.0016 |
| 小米 MiMo v2.6 flash（现用） | 3.8 / 6.2 / 7.1 秒 | 2 次连接超时 | 88% | 58/64 | 59/69 | 未核价 |

  - Evolving 的电脑屏幕分偏低是因为它把代码逐行抄完后 900 token 用光了，没轮到状态栏，不是没看清。
  - 不给窗口标题时，没有一个模型认出那张 PUBG 截图；Evolving、2.1-turbo、DeepSeek 各自笃定地报了别的游戏名，2.1-lite 和 GLM 只说是射击游戏。应用里每次都带窗口标题，影响不大。
  - 语言模型首字延迟（同一段角色设定，各 9 次，中位 / 最慢）：DeepSeek 1.1 / 1.5 秒，2.1-lite 1.5 / 2.4，Evolving 1.8 / 3.9，MiMo 1.9 / 7.0，2.1-turbo 2.7 / 3.7。
- **结论**：四个里 Doubao-Seed-2.1-lite 最合适（最细、最稳、便宜）；要更快就用 DeepSeek V4.1 Flash。GLM-4.6V-Flash 免费但慢的时候很慢、会限流、细节最少。
- **没做 / 没验证**：代码一行没改；豆包语音没有可用密钥，没能合成出声音；只测了一个时段，高峰期延迟可能更高；回答质量只按事实命中和抽读判断，没有做盲评。
- **测试脚本**在本次会话的临时目录里（`vision_test/probe.py`、`facts.py`），没有放进仓库。

## 2026-11-13 01:25

### 23. 语言 / 识图 / 语音模型分开配置，截图间隔可调，百炼音色改用新描述，接入豆包语音（未验证）

- **模型与密钥分开**：新增 `lib/data/api_keys.dart`，密钥按“用途 + 平台”各存一格（`apikey.<chat|vision|tts|asr>.<平台>`）。这一格没填时依次沿用：别的用途里同一家平台的密钥 → 分开存放之前的旧设置，所以旧密钥不用重填。设置页原来的“对话模型 + 三张密钥卡片”换成四张排版一样的卡片（`lib/presentation/widgets/model_key_card.dart`）：语言模型、识图模型、语音模型、语音输入。每张是模型下拉框 + 该平台的密钥框 + 状态行 + 保存；语言和识图多一个“测试连接”。换模型时自动带出那家平台的密钥；保存密钥后不用重启就生效（`apiKeysVersionProvider`）。
- **模型目录**（`lib/data/llm_provider.dart`）：语言模型 = DeepSeek V4.1 Flash（模型名改成官方现名 `deepseek-flash`，标为能看图，请求里关思考）、Doubao-Seed-Evolving、小米 MiMo；识图模型 = Doubao-Seed-2.1-lite（默认）、DeepSeek V4.1 Flash、Doubao-Seed-2.1-turbo、Doubao-Seed-Evolving、GLM-4.6V-Flash、小米 MiMo。没选过识图模型时按这个顺序挑第一个有密钥的。
- **识图独立**（`companion_controller.dart`、`screen_sense.dart`）：定时截图只发给识图模型，由它写成一句话记录。语言模型和识图模型不是同一个时，聊天不再带截图：你问到屏幕（或游戏陪伴里每句话）时，如果最近 3 秒（没提到屏幕时 8 秒）内没看过，就让识图模型现看一眼、写两三句带关键数字的记录（`describeScreen(detailed: true)`），最多等 6 秒。两个模型选同一个时和以前一样直接带截图。工作陪伴、游戏陪伴不再要求语言模型能看图，改为要求识图模型填了密钥。
- **截图间隔可调**（`companion_settings.dart`）：工作陪伴、游戏陪伴各一个滑块，3~300 秒，默认 60 / 20 秒；间隔比 5 秒短时，后台节拍跟着缩短。画面没变化时仍不上传。滑块下面按所选识图模型的标价估算每小时花费。
- **百炼音色**（`voice_profiles.dart`）：7 个预设角色的声音描述和前缀（wenrou、qingmei、aojiao、yujie、linjia、lamu、leimu）换成用户 2026-11-12 给的原文，单条直接用、不再拼接。合成时不再带 `instruction`（原来那段“语气与节奏”正是这次要去掉的动态剧本）。本机记下声音描述的指纹，前缀不变但描述改了时会重新生成并删掉旧音色。自定义角色 = 自己的描述（最多 300 字）+ 一段只有正面发声习惯的柔和基底。
- **台词柔化**（新文件 `lib/data/spoken_text.dart`）：念之前把感叹号换掉——前面是“呀、呢、吧、啦”这类语气词时换成“～”，否则换成句号；已有句末标点时直接去掉。“～”不再被过滤。角色提示词里加了一句“语气放轻、少用感叹号、句尾可带语气词”。
- **语音引擎可切换**：抽出 `lib/data/speech_engine.dart`（`SpeechEngine` / `SpeechSession`），千问和豆包都实现它，`VoiceNotifier` 按设置里选的引擎走。
- **豆包语音**（新文件 `lib/data/doubao_tts.dart`，**没有用真实接口验证过**）：按官方文档实现了单向流式合成（`/api/v3/tts/unidirectional`，按句发请求、MP3 接成一条流）、音色设计（`/api/v3/tts/voice_design`）和音色查询。音色设计必须占用控制台里的音色槽位（S_ 开头的 ID，接口不能自己申请），所以设置里加了“音色槽位 ID”输入框；没有槽位时用官方 2.0 音色顶上（按名字挑的，没试听过）。
- **豆包密钥的结论**：用户先后给的两把密钥都是火山方舟的（第二把是 2026-09-17 之后的新格式，能调通方舟对话接口），豆包语音接口一律返回 401 `Invalid X-Api-Key`（试了 5 种请求头写法、2 个接口）。方舟的模型清单和文档里都没有语音合成入口。需要在豆包语音控制台的「API 管理」里另建密钥。那把放错位置的密钥已从语音那一格删掉。
- **实测**：
  - 走应用自己的代码调真实接口（`tool/model_split_probe_test.dart`，2 张测试图）：6 个识图模型、3 个语言模型都调通；GLM-4.6V-Flash 4 次里被限流 3 次。这个时段整体偏慢：2.1-lite 一句话记录 4.8~5.5 秒（昨天早上约 3 秒），DeepSeek 2.9~3.4 秒。
  - 新音色（`tool/voice_tune_probe.dart`，7 个角色各 5 句）：去掉停顿的语速 4.5~7.0 字/秒，治愈邻家最快（6.2~7.0）。和昨天的旧音色比（同样的 3 句台词）：平均响度 -17.9 → -18.9 dB，3 kHz 以上能量占比 12.3% → 10.9%，频谱重心 769 → 701 Hz；7 个里 5 个高频占比下降，知性御姐和治愈邻家反而略升。这些只是“硬不硬”的间接指标，变化不大，最终要靠耳朵听。
  - 实机探针（Profile 构建）：整句朗读首次出声 3.9 秒、第二句 2.2 秒（昨天 2.4 / 1.2 秒，只测了一次，同一时段识图也慢了一倍，不能确定是新音色的原因）；MiMo 聊天首字 3.3 秒；识图测试图 4.2 秒。
- **自检**：`flutter analyze` 0 error（32 条既有 info/warning）；`flutter test` 230 项全过（新增 `api_keys_test.dart`、`doubao_tts_test.dart`，以及识图分离、截图间隔、台词柔化的用例）；`.cjs` 脚本测试 69 项全过；`flutter build windows --release` 成功（01:13）；实机探针 PASS，设置页新卡片截图看过。
- **过程中的问题**：界面探针有两次失败，原因是窗口在运行中被最小化（截图里只剩标题栏），界面不再刷新；确认没有残留进程后重跑通过。多行补丁又一次用 bash 内联写崩了，改回先写成文件再运行。
- **没验证**：豆包语音整条链路；新音色是否真的不再“咄咄逼人”（要听）；截图间隔滑块没在真实应用里截图看过（探针不启动陪伴，那个分区不显示），只有组件测试；工作陪伴、游戏陪伴仍没有在真实屏幕上跑过；高峰时段的延迟。

## 2026-11-13 01:59

### 24. 全面排查：豆包语音密钥实测、语音对话分段耗时、最小化时的开放麦（只加了探针，应用代码还没改）

- **豆包语音密钥**（用户这次给的，和应用设置里“语音模型 · 豆包”那一格已填的是同一把，新版控制台 API Key，`X-Api-Key` 鉴权）：
  - 语音合成 2.0（`seed-tts-2.0`）可用；`doubao_tts.dart` 里 7 个预设角色用的 2.0 音色 + 默认音色逐个实测都能出声。用 curl 测时中文正文要写进 UTF-8 文件再发（命令行直接带中文会被转码，接口返回 200 但没有音频）。
  - 流式语音识别（`/api/v3/sauc/bigmodel_async`）返回 403 `requested resource not granted`：2.0 / 1.0、小时版 / 并发版都没开通。
  - 音色设计要在控制台买“音色槽位”（`speaker_id`），账号里没有，所以豆包目前只能用官方 2.0 音色。
- **分段耗时**（探针 `tool/voice_latency_probe_test.dart`，走应用自己的代码；`tool/windows_voice_bg_probe.dart`，真实应用 + 真实 WebView 播放，把合成的人声按 100 毫秒一块替换进麦克风数据流，聊天数据用临时副本）。从“你说完”到“她出声”共 **5.9~11.2 秒**：
  - 本地断句（静音 0.9 秒判停）0.6~0.8 秒；
  - MiMo 语音识别 1.9~3.1 秒（每次都新建连接，并调用 3 次 reg.exe 读代理设置）；
  - DeepSeek 写完整句回复 1.6~2.6 秒（首字约 1.5 秒）；
  - 豆包合成第一块音频 0.95~2.8 秒（按整句切、每次可能重新握手：直连 TLS 约 0.5 秒，连接空闲 15 秒就被 Dart 关掉；`warmUp()` 是空的，`VoiceNotifier.warmUp()` 全项目没有调用处）；
  - WebView 用 `<audio>` 拉 MP3 流起播 0.4~2.1 秒。
  - 对照：千问语音第一块音频 2.4~3.3 秒，比豆包慢。
- **最小化**：窗口最小化后 WebView 仍是 `visible`，麦克风每秒 10 块照常到 Dart，识别、回复、播放都正常——不是“后台被挂起”。实测查出的是**丢话**：
  - 识别还没出结果时接着说的下一句，整句被丢掉（`VoiceInput._onChunk` 在 `_transcribing` 时直接 return）；
  - 她还在“想 / 准备声音”、并没出声时，你说的短句（不到 2 秒）被当成“随口应声”丢掉；
  - 识别失败、网络错误只弹 SnackBar，窗口最小化时看不到。
  - 整轮要 6~11 秒，这段时间她一直算“忙”，最小化时又看不到状态，很容易在这段时间里开口，于是表现为“后台识别不出来”。
- **其他问题**：豆包没有槽位时每次回复都显示“第一次用这个声音，正在为她准备专属音色…”（`cachedVoice` 恒为 null）；“此刻的情况”（含精确到分钟的时间）放在历史消息前面，导致模型的前缀缓存每分钟失效；`settings.hive` 里 7 段 MiMo 参考音频共约 4 MB。
- **设备**：默认录音 / 播放设备都是无线耳机 MCHOSE V9 Turbo+，测试时耳机麦克风是全静音（RMS≈1），所以没法用“外放 → 麦克风”做声学回环，改用数据注入；耳机麦克风真实说话时的音量还没测到（开放麦的人声门限是 RMS 500）。
- **新增探针**（都不写真实聊天记录、不打印密钥）：`tool/voice_latency_probe_test.dart`、`tool/windows_voice_bg_probe.dart`、`tool/settings_dump_test.dart`。
- **没做**：应用代码一行没改，修复方案待用户确认。

## 2026-11-13 10:22

### 25. 语音对话提速与“不丢话”：豆包流式识别、PCM 起播、千问音色后台迭代两次

- **结果**（真实应用 + 真实 WebView 播放，`tool/windows_voice_bg_probe.dart`，前台 / 最小化 / 最小化 20 秒后各一轮）：从“你说完”到“她出声”，千问语音 **2.8~4.0 秒**、豆包语音 3.5~4.5 秒（偶发 7 秒那次是 DeepSeek 首字 4.3 秒）；改之前是 5.9~11.2 秒。识别在你说完后 0.6~1.0 秒拿到最终文字（原来 2.5~3.8 秒）。“她在准备回复时插一句”“识别途中接着说下一句”两轮都不再丢话。最小化下表现和前台一样。
- **语音识别换成豆包流式识别 2.0**（新文件 `lib/data/doubao_asr.dart`，协议按官方《实时语音识别》《大模型流式语音识别 API》，用真实接口验证）：只在你开口时才连 `wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async`（资源 `volc.seedasr.sauc.duration`），边说边送 200 毫秒一包的音频；服务端静音判停 600 毫秒，本地也安静满 200 毫秒就收尾，不再等本地 0.9 秒。实测说完后 0.35~0.43 秒出最终结果（MiMo 整段识别 1.7~2.2 秒）。豆包出错时这句话自动交给 MiMo 再识别一次，连续失败 3 次后这次运行里直接用 MiMo（`lib/data/speech_recognizer.dart` 的 `FallbackRecognizer`）。设置页「语音输入」可以在豆包 / MiMo 之间选（`asr_engine`），没选过时有豆包语音密钥就用豆包。
- **MiMo 识别挪到 data 层**（`lib/data/mimo_asr.dart`，`voice_input.dart` 继续导出，引用处不用改），并改成复用同一条连接，不再每句话新建连接、调三次 reg.exe 读代理。
- **开放麦不丢话**（`voice_input.dart` 重写 `VoiceInput`）：每句话一个识别会话，结果按说话先后交付；识别没出结果时你接着说的照样录；她还没出声（在想、在准备声音）时你说的话识别出内容就发出去（顶掉那条还没念的回复），只是“嗯”“好的”这类应声就不发；她正在出声时你说不满两秒的短句不打断她，识别后是应声就丢、不是就等她说完再补发；说满两秒照旧打断。流式识别时很短的一句（“等一下”）也交给识别服务判断（杂音它会返回空）。“她在说话”改成只看声音是否真的在播（`speakingStatus`），准备声音的那段不再算。边说边出的文字显示在状态条（“正在听你说：…”）。
- **起播提速**：千问、豆包都改为输出 24 kHz PCM；`vrm_viewer.html` 新增 `playSpeechPcm`，用 Web Audio 把每块音频直接排队播放（口型分析器照旧），收到第一块约 10 毫秒就出声；原来 `<audio>` 拉 MP3 流要缓冲 0.4~2.1 秒。千问 PCM 用真实接口确认过（时长与字数吻合）。
- **豆包语音合成**（`doubao_tts.dart`）：连接保活 55 秒（原来 Dart 默认 15 秒就断，下一句要重新握手）；`warmUp()` 改为真正预热（发一个不计费的请求把连接留在池里），她开始准备回复时就预热；第一段写到逗号、够 6 个字就先念；同一段回复的几次请求带同一个 `section_id`，语气连贯；没有空槽位时不再每次都提示“第一次用这个声音”。音色设计（按千问同一段声音描述、同一句预览台词，提示词上限 200 字，预设角色都在 115 字以内）代码已就绪，**还需要控制台里的音色槽位 ID（S_ 开头）**：接口没法用 API Key 列出槽位（只有 AK/SK 签名的 OpenAPI 能列）。
- **千问音色默认在后台迭代两次**（`qwen_tts.dart`）：新生成的音色先用上，后台按同一段描述再生成两次，换成第三次的，30 秒后删掉中间的；之前已经有的音色（用户自己挑过的，没有 `iterations` 记录）不动；手动“重新生成”只生成一次；中途退出下次接着迭代。设置页在迭代时会说明。
- **提示词顺序**（`deepseek_api.dart`）：“此刻的情况”（时间、屏幕记录、记忆）挪到历史之后、这句话之前；历史超过 30 条时按 10 条一档往前裁（保留 20~29 条），连续十来轮开头不变，模型的前缀缓存能命中。
- **最小化时能看到出错**：窗口最小化或藏起来时，提示改从托盘图标弹通知（`desktop_bridge.cpp` 新增 `notify`，`NIIF_RESPECT_QUIET_TIME`，全屏游戏 / 勿扰时不出声）。
- **诊断日志**（`lib/data/voice_log.dart`）：`文档/ai_girlfriend_logs/voice.log`，超过 1 MB 轮换一份。记每句话开口时她的状态、时长、峰值音量、识别耗时和处理方式（发出 / 应声不发 / 等她说完再发 / 识别为空 / 识别失败），以及语言模型首字、第一块音频、开始出声、播完的时间。不记录密钥。
- **顺手修的问题**：豆包识别在握手途中连接被断开（`HttpException`）、或连接没建好就被取消时，会漏出未处理的异步错误（测试里偶发失败查出来的）。
- **自检**：`flutter analyze` 0 error（32 条既有 info/warning，无新增）；`flutter test` 249 项全过（新增 `doubao_asr_test.dart` 协议测试、`history_window_test.dart`，以及不丢话、应声、流式收尾、识别回退、千问迭代、豆包首句切分等用例）；`.cjs` 脚本测试 69 项全过；实机探针 PASS（千问 / 豆包各跑一遍）；`flutter build windows --release` 成功（10:25）。
- **没验证 / 没做**：豆包音色设计（等槽位 ID）；耳机麦克风真人说话的音量（探针用的是注入数据，开放麦人声门限仍是 RMS 500，日志里会记每句的峰值音量）；一次 0.6 秒的“等一下”被识别服务返回空文字（单独复测三种发送节奏都能识别，日志会记下这种情况）。

## 2026-11-13 14:24

### 26. 游戏时藏不藏听开关；问到屏幕某块时看高清图；7 个人设重写；新增 31 个身体动作并逐帧查穿模

- **打游戏时藏起来**：开着「游戏陪伴」时，隐藏逻辑没看「打游戏或全屏时藏起来」开关，关了开关照样藏（`companion_controller.dart` 的 `_syncWindow`）。现在游戏陪伴也听这个开关；中途打开就藏、关掉立刻回来；托盘菜单、按钮提示、进入游戏陪伴时的那句话跟着开关变。新增测试。
- **问到屏幕上某块地方**（用户选了“只看一次”的方案）：原来识图模型不知道你问了什么、截图压到 1280 宽、结果写进屏幕日志还截到 160 字。现在：
  - 你的话像在指屏幕时（新增“右下角、左边、窗口、弹窗、按钮、第几行、写着……”等说法），按模型会看的像素上限截高清图：DeepSeek 官方《图像理解》写明大图缩到约 1300×1300 总像素（`detail` 默认原图）；豆包 2.1-lite / turbo 按方舟《图片理解》默认只看 2257920 像素，超过时带 `detail: xhigh`（最多 9031680 像素）；没查到上限的按 2560×1600 封顶。原生截图加了 `maxPixels` 参数（`desktop_bridge.cpp`）。
  - 语言模型和识图模型是同一个（你现在的设置，都是 DeepSeek）时，高清图直接附在这句话里，并告诉她这次先找到你说的那块、文字数字照原样说、可以说到 150 字；分开时识图模型带着你的原话看原分辨率图（`DeepSeekApi.lookCloser`），回答原样交给语言模型，不截短。
  - 真实接口对比（合成的 2560×1600 截图，不截你的屏幕，`tool/vision_region_probe_test.dart`）：状态栏 12 像素小字“行 12，列 51”，旧做法读成“第 5 列”，新做法读对；11 像素的一行说明，旧做法整句编错，新做法同模型基本读对、豆包 2.1-lite 一字不差。
- **人设重写**（`preset_characters.dart`、`character.dart`）：7 个预设角色各写了身份、和你的关系、性格里具体的优点和小毛病、日常、说话习惯、你难过时 / 你提别的女生时怎么反应、语气参考；预设角色有了自己的名字（苏晚、林小满、夏柠、沈知意、温念，拉姆、蕾姆不变），蕾姆不再叫“主人”；原来 16、17 岁的几位改成成年（19 岁）。共用规则改成原则：先接住你的话、别句句反问、推荐就直接给一个具体的、少用被说烂的句子、情绪轻重跟着事情走。声音描述没动。真实接口对比（DeepSeek，每个角色 9 句同样的话，`tool/persona_probe_test.dart`）：改之前 3 个角色都说“刚洗完澡窝着刷手机，你呢”、4 个都“是不是该请我吃好的”、5 条回复照搬示例“又不吃？想气死我”、问推荐电影几乎都反问类型；改之后各说各的生活细节、直接推荐具体电影、没有照搬示例。
- **新增 31 个身体动作**（`assets/web/js/gesture-library.js`）：点头、歪头、叹气、困得点头、凑近、挥手、指你、竖大拇指、摇手指、招手、比心、托下巴想、捂嘴笑、嘘、戳脸颊、揉眼睛、捂脸、别头发、敬礼、拍胸口、握拳加油、双手合十、害羞、叉腰、抱臂、摊手、吓一跳、伸懒腰、鞠躬、哼扭头、兴奋。
  - 不用固定角度：加载模型时从她自己的网格上找出下巴底、嘴前、脸颊、眼前、刘海前、耳侧、头顶、胸前、胸下、肚子、腰侧这些表面点，手放在表面外面留间隙，两节骨骼解析 IK 算上臂前臂，手的朝向按“手指指向 + 掌心朝向”给，一部分扭转分给前臂。解完再用她的网格检查手有没有扎进脸或身体，扎进去就把目标往外挪重解（最多 6 次）。所以 7 个身材不同的模型、以后换的模型都能对上。
  - 动作没管的骨骼停在待机动作 0 秒的姿势（上胸带呼吸），播完回待机正好接上；原来的补轨道方式会把整段待机压进一两秒，胯和腿来回扭近 20 度。
  - 手上挂了摆动骨骼碰撞体（手掌球、指尖球、前臂胶囊），只给头发和裙子：手伸到旁边时把它们推开。
  - 她说话时（待机中）头和脖子带几度的轻微摆动，只动头颈，不碰手。
  - 语言模型按回复的意思挑动作（提示词按“认同 / 思考 / 开心 / 害羞 / 不满 / 难过 / 吃惊 / 见面道别 / 其他”分组列出）；漏给时按明确的说法补（你说“比个心”“鞠个躬”，她说“让我想想”“放心吧”“晚安”……）。陪学模式提示词改为优先用点头、思考、加油、竖拇指这类安静动作。
- **穿模检查**（`tool/motion_lab/`：本地小服务 + 实验页，在内置浏览器里跑真实模型）：按应用里一样的方式回放（0.6 秒淡入、播完淡回待机），每帧在 CPU 上做蒙皮，看手和前臂的每个顶点离最近的身体 / 脸 / 衣服 / 头发 / 另一只手的三角面在里侧还是外侧，7 个模型 × 31 个动作 + 原有 9 个动作文件全查，和纯待机对比（袖子本来就贴着身体、手指本来就挨着裙子，这些不算）。
  - 结果：托下巴、捂嘴笑、嘘、揉眼睛、拍胸口、叉腰、双手合十这些碰脸、碰身体的动作，7 个模型上都不再扎进脸和身体（改之前：揉眼睛拳头扎进脸 3 厘米、拍胸口前臂压进胸口 164 个点、托下巴前臂压进胸口 109 个点；现在和纯待机持平，托下巴的拇指只剩 0.4 厘米）。逐张看过正面 / 侧面 / 脸部对照图（学姐、御姐、邻家带物理）。
  - 判断为可以接受、没再改的：动作开头结尾 0.2 秒内宽袖子滑过胯部（原有动作文件也一样）；本来就要两手相碰的动作（双手合十、害羞交握、抱臂、兴奋）有手和手、袖子和袖子的接触，治愈邻家的大灯笼袖最多，画面上是袖子挨在一起；头发、拉姆蕾姆的蓬蓬裙这类摆动的部分，检查时不带物理所以会报，实际运行时由手部碰撞体推开。
  - 原有动作文件：打哈欠、生气、感谢在开头结尾手会压进大腿 / 胯部（几百个点），画面上不明显，没改。
- **自检**：`flutter analyze` 没有新增问题（10 条既有 info/warning）；`flutter test` 262 项全过（新增 `gesture_actions_test.dart`：Dart 能接受的动作和 JS 里定义的一一对应、提示词列全了、漏给动作时的补法；`screen_image_detail_test.dart`；游戏陪伴听开关、问屏幕截高清图等用例）；`.cjs` 脚本测试 69 项全过；`flutter build windows --release` 成功（含原生截图改动）；在内置浏览器里直接打开 `vrm_viewer.html`，`triggerAction` 能播程序化动作（第一次触发托下巴约 90 毫秒开始），她说话时头部摆动约 4 度。
- **没验证**：动作只在浏览器里用同一个页面验证过，没在打包后的应用里跑；识图只用合成截图测过（没有截你的真实屏幕）；人设只看了单轮回复，长对话里的效果要你实际聊了才知道。

## 2026-11-13 19:28

### 27. 退出游戏陪伴后她不再说游戏画面；身体动作按小维尼的做法重做（逐帧按关节角度算、全身联动）

- **切回聊天还蹦游戏里的东西**（用户反馈）：屏幕日志退出陪伴时本来就清了，查真实记录（临时副本）找到的是另外几处：长期记忆把一次性的屏幕内容记成了“关于你的事实”（Steam 余额、开着资源监视器、在 B 站看 CS 视频、视频卡黑屏……），普通聊天时照样放进提示词；聊天记录不带时间，她分不清上午打游戏说的话是 4 小时前的事；主动开口的要求里写着“接着屏幕上我正在做的事说”，普通聊天也用这句；她最近主动说过的话（列给她“别重复”）切模式后还留着游戏里的句子。改了：
  - 看不到屏幕时（普通聊天，或陪伴暂停）告诉她“现在看不到我的屏幕，记录里以前看着屏幕说的都是当时的事，我没提就别再说，也别猜我在干什么”；主动开口的要求按能不能看屏幕分两套（`companion_controller.dart`、`deepseek_api.dart`）。
  - 上一次说话隔了半小时以上，“此刻的情况”里写“我们上一次说话是约 4 小时前”；历史消息之间隔了半小时以上的地方插一句“（这之间隔了约 4 小时）”（只取决于历史本身，不影响前缀缓存）。
  - 整理长期记忆时，屏幕上一时看到的东西（比分、余额、开着的窗口、卡顿、正在看的视频）不进事实，已有的这类删掉，摘要只概括在做什么（`memory_service.dart`）。现有记忆里的那几条会在下次整理（再聊约 24 条）时按新规则去掉，没有直接改你的数据。
  - 切换陪伴方式时清空她最近主动说过的话。
  - 新增测试 3 个；真实接口探针 `tool/chat_mode_probe_test.dart`（拿真实聊天记录的临时副本回到某个时刻，看普通聊天下她主动开口、回“哈喽”会不会又说起游戏）。

- **动作过程穿模、骨骼别扭**（用户反馈）：原因是每个程序化动作从第 0 秒起就已经在目标姿势上，从待机到目标的整个伸手过程全靠播放器 0.6 秒的淡入在两个姿势之间逐骨骼混合，中途手会先往前伸、掌心朝上再折回来，手腕翻一下，前臂穿过腰和胸；身体其他部位定住不动，所以很僵。之前的检查也只看了动作定住时的画面。小维尼（桌宠）的 71 个动作同样是代码做的，流畅是因为做法不同：每一帧按“往下、往前、弯肘、拧”这些关节角度算，全身一起动。按这个做法重写了 `assets/web/js/gesture-library.js`：
  - 每个动作改成“时间 → 姿势”的函数（和 `pet_clips.py` 一样有 ramp / env / wave / pulse / bump），按 30 帧/秒逐帧算；第一帧和最后一帧都是待机 0 秒的姿势，开头先在待机姿势停 0.2 秒等淡入做完，播放器进出只用 0.2 秒淡入淡出（`vrm_viewer.html` 的 `GESTURE_FADE`）。
  - 碰脸、碰身体的目标照旧按她自己的网格找表面、解析 IK 解出手臂，再精确换算成关节角度（上臂往下 / 往前 / 拧、弯肘、前臂转、手腕三个方向）；伸手、收手在关节角度里插值：上臂往前抬和弯肘先走，往里拧后到、往外拧先到，手腕最后；碰脸碰身体时先停在表面外几厘米，手腕转到位才贴上去，收手时先离开表面再放下。每一帧按当时的身体姿势重新解，头动了碰脸的手跟着走。
  - 全身联动：头、颈、胸、上胸、腰、胯、肩跟着动作走，每个动作再带一点胯和腰的轻晃、上胸呼吸；胯转的时候两条大腿反着转回去，脚不挪。
  - 两只手叠在一起的动作（抱臂、哼、鞠躬）错开先后：里面那只先到、最后走，外面那只从前面压上来、先走。
  - 手速：伸手收手放慢，手速峰值从重写后第一版的 1.3~4.4 米/秒降到 0.7~2.3 米/秒（淡入时待机拖住手、淡入结束时手猛追上去，是开头加 0.2 秒停顿的原因）。
- **检查**（实验台 `tool/motion_lab/`，模拟应用里的淡入淡出，全程逐帧蒙皮，7 个模型 × 31 个动作）：碰脸、碰身体被标出的从重写后第一轮检查的 69 条（深于 1 厘米的 57 条）降到 23 条（17 条），剩下的多数是垂着的袖子贴着腰、和纯待机一样深，只是点数多一些；新增的真实接触是御姐胸很宽，鞠躬、害羞、兴奋时前臂蹭到胸侧约 2 厘米；碰脸的只剩揉眼睛的拇指、托下巴的拇指约 1 厘米以内。两手相碰的动作（抱臂、合十、鞠躬、害羞）里袖子挨着袖子，治愈邻家的大灯笼袖最明显。头发、拉姆蕾姆的蓬蓬裙不带物理会被标出，实际运行时由手部碰撞体推开。逐张看过学姐、御姐、治愈邻家的伸手和收手过程（正面 + 侧面）。
- **自检**：`flutter analyze lib test tool` 10 条既有问题，没有新增；`flutter test` 265 项全过；`.cjs` 脚本测试 69 项全过；`flutter build windows --release` 成功。在浏览器里直接打开 `vrm_viewer.html`，`triggerAction` 播拍胸口、抱臂：触发后 60~90 毫秒开始，播完回待机，开头结尾手的位置连续、没有跳变；生成一个动作 11~83 毫秒。
- **没验证**：没在打包后的应用里看过新动作；切回聊天后的效果只用探针在真实记录上跑过一次（当时的长期记忆还是旧的）。

## 2026-11-14 11:55

### 28. 动作换成真人动作捕捉（Mixamo），按每个模型的身材修正

- **为什么换**：用户反馈第 27 条重做的程序化动作还是不自然，要求接近完美。代码算出来的动作缺预备、回弹、停住时的微动、肩胛和身体的跟随，天花板在那儿；用户从 Mixamo 下了 15 个动作，放在 `D:\AIClaude\mixamo_motions\`（不进 git）。
- **转换**：`tool/mixamo_to_vrma.py` 在 Blender 后台跑（`D:\blender\blender.exe -b --python tool/mixamo_to_vrma.py -- <FBX 或目录> <输出目录>`，用本机装的 VRM 插件 4.5.0），把 Mixamo 骨骼一一对应到 VRM 1.0 标准人形骨骼（身体 22 根 + 手指 30 根），导出 .vrma。.vrma 存的是标准人形骨骼相对 T 姿势的旋转，应用里由 three-vrm 重定向到当前模型，7 个模型共用一份。先用一个踢腿动作（`Mma Kick.fbx`，放在项目根目录，没进应用）验证整条流程。13 个放进 `assets/animations/mx_*.vrma`（Clapping、Shaking Head No 和原有文件重复，没用）。
- **在应用里怎么播**（`assets/web/js/gesture-library.js` 新增 `M` 和 `buildMocapClip`）：
  - 截取有用的一段（去掉开头结尾的空站和过长部分：生气 19 秒只取交叉抱臂的 6 秒，打哈欠去掉前面东张西望，吓一跳去掉之后转身往后看的两秒）。
  - 开头在待机姿势停 0.2 秒，再在关节角度里过渡到动作第一帧，结尾同样过渡回待机；过渡用第 27 条的关节角度插值。新加两条规则：胳膊从肩膀以下举过肩时走斜前方、手肘先弯（不再中途摆成 T 字或直直平伸）；两只手挨着的姿势（抱臂、拍手）进出时错开，压在外面的那只后到先走。
  - 手要贴住的地方按她的身材吸过去：托下巴（原片托到喉咙）、飞吻捂嘴、感谢按胸口。
  - 手和前臂扎进脸、身体、胯、大腿、裙子的帧往外推（动捕演员的胳膊贴着自己身体垂下来，动漫模型胯宽、裙子蓬，照搬下来手插在腿里），方向取扎进去的点所在表面的法线，每帧最多推三次，推的量按时间平滑；过渡段也一起查。扎进去多深的计算改成每根骨骼在自己静止坐标里建格子表，查一次从遍历全身顶点变成只查附近格子。
  - 生成是异步的，每 12 毫秒让出一次主线程；模型加载完、问候做完以后，趁她站着待机在后台把所有动作一个个先生成好（说话、做动作时暂停，换模型作废重来），同一个动作正在生成时不重复生成。
- **动作对应**：真人动作替换了 点头、托下巴想、摊手、笑、欢呼、指一下、鞠躬、吓一跳、敬礼、挥手；新增 连连点头（agree）、飞吻（blow_kiss）、边说边比划（explain）。原有的 打招呼、感谢、生气、打哈欠、鼓掌、摇头 也改走同一套处理（截取、过渡、推开），空闲时随机插入的打哈欠也是。比心、嘘、戳脸颊、别头发、揉眼睛、捂脸、拍胸口、合十、害羞、叉腰、抱臂、伸懒腰、哼、兴奋、歪头、叹气、困、凑近、竖拇指、摇手指、招手 Mixamo 里没有，保留第 27 条的程序化版本。提示词、Dart 的动作白名单、漏给动作时的补法（“飞个吻”“对对对”）跟着改；页面要复制的动作文件列表加了 13 个。
- **检查**（实验台，7 个模型 × 19 个真人动作，全程逐帧蒙皮）：第一轮手和前臂插进胯、大腿的很多（鞠躬 600~700 个点、托下巴、挥手、打哈欠 400~500 个点，纯待机是 18~135）；加上推开和过渡段检查后，鞠躬、点头、笑、飞吻、摊手、敬礼、摇头、打哈欠、连连点头身体方面都和纯待机持平或更少。剩下：生气交叉抱臂时两边袖子互相陷进去约 3 厘米、鼓掌两手挨在一起（治愈邻家的大袖子最明显），画面上看是正常的抱臂和拍手；托下巴、打哈欠的手碰脸约 1 厘米。逐张看过学姐、御姐、治愈邻家的过程图。
- **自检**：`flutter test` 266 项全过（新增：真人动作用到的文件都在、都会复制给页面）；`.cjs` 69 项全过；`flutter analyze lib test tool` 10 条既有问题；`flutter build windows --release` 成功。在浏览器里打开应用的 `vrm_viewer.html`：后台预生成在问候后约 12 秒内做完，之后 点头、托下巴、飞吻、生气、边说边比划 触发即开始（0~5 毫秒），无报错；后台生成期间画面帧间隔中位 17 毫秒、99% 在 43 毫秒内，只有开始时分析模型那一下 96 毫秒。
- **没验证**：没在打包后的应用里亲眼看；动作的帧间隔是在浏览器后台标签里量的（应用窗口在前台时只会更好）。

## 2026-11-14 12:25

### 29. 全面检修（只读排查，应用代码一行没改，方案等用户挑）

- **做了什么**：通读对话、记忆、主动搭话、语音输入输出、主页、形象组件、`vrm_viewer.html` 和表情 / 口型脚本；跑了 `flutter analyze lib test tool`（10 条既有问题）、`flutter test`（266 项全过）、`.cjs`（69 项全过）；在内置浏览器里用实验台服务打开 `vrm_viewer.html` 验证了两处；统计了 `voice.log`（11-13 10:25 ~ 11-14 12:15，只取数字，不看聊天原文）。
- **实测到的**：
  - 连续两次 `loadModel`（快速切换角色）后场景里有两个模型叠在一起。
  - 光照过曝：环境光 2.5 + 平行光 2.0 / 1.5 再加 ACES 色调映射，肤色、瞳色、衣服颜色被洗白；临时改成环境光 0.9、平行光 2.2 / 0.6、材质不做色调映射后颜色正常（只改了页面内存，没改文件）。
  - 眨眼公式是固定 4 秒一轮（3.8 秒、4.0 秒各一下），像节拍器。
  - 模型表情里没有 shy / blush，害羞现在只是淡淡的笑。
  - `voice.log`：语言模型首字中位 1.0 秒、90% 在 4.3 秒内、最慢 12.8 秒；第一块音频中位 1.6 秒；麦克风峰值音量中位 1549（门限 500）；164 句语音里 34 句（中位 7 个字）是“她还在说，等她说完再发”，真打断只有 1 次；203 次朗读里合成失败 4 次。
- **只从代码确认、没在应用里跑的**：A1、A2、A4~A9、A12、C6 的“藏起来还在渲染”。
- **方案编号**（用户按编号挑，下次接手对照这里）：
  - A 确认的问题：A1 自己发的话要等她回复完才显示、发送失败没有重发；A2 关键词改表情 / 动作误判（“牛奶”→鼓掌、“不要太累”→摇头、“麻烦你”→难过），说话中途还会二次触发动作；A3 快速切角色模型叠在一起、换角色不释放显存；A4 页面任何脚本报错都盖成“加载失败”、超时没有重试按钮；A5 密钥错误要重试 4 次、6 秒多才提示；A6 `isSending` 是布尔，语音插话时被提前清掉；A7 自定义角色名带引号时拼出的脚本坏掉；A8 模型 / 动作 / three 库“已存在就不覆盖”，同名更新不生效；A9 工作陪伴里“这个 / 怎么样 / 怎么办 / 哪个”都算在问屏幕；A10 语音合成失败那句就哑了，没有自动重试；A11 退出拖 7~8 秒（既有问题，要先定位）；A12 小项（括号不闭合后半句不念、物理预热 1000 步、`randomPose` 等死代码）。
  - B 陪伴感：B1 “关于你”（名字、称呼、生日、纪念日）；B2 记住你说过要发生的事、到时候主动问；B3 打开应用她先开口、早安晚安饭点；B4 心情和亲密度；B5 她自己的作息表；B6 文字边写边显示、长回复分条；B7 记忆分类、带时间、能看能改、“记住……”立刻记；B8 开放麦按识别出的文字判断插话（改 2 秒规则，要用户点头）；B9 游戏陪伴里分清是不是对她说的；B10 等回复时先“嗯……”/ 思考动作；B11 打字时不插话、打字时预热语音；B12 关窗口改成藏到托盘（可选）；B13 摸头、戳脸有反应。
  - C 视觉：C1 光照校准；C2 光照跟背景走、脚下阴影、轮廓光；C3 眼神（随机眨眼、扫视、移开视线、可选跟鼠标）；C4 表情说话全程保持、心情底色、脸红；C5 待机更活、听你说话和想事情时有姿态；C6 帧率封顶 60、藏起来停渲染；C7 透明桌宠（先做可行性验证）；C8 聊天界面（日期分隔、淡入加载）。
- **需要用户做的**：先自己提交一次 git（现在 88 项未提交，改坏了没法从 git 恢复）；B1 的个人信息；想要更多待机 / 倾听动作就再下几个 Mixamo；决定 B8；豆包音色槽位 ID 仍未给；工作 / 游戏陪伴在真实屏幕上的验收。

## 2026-11-15 09:40

### 30. 第一批修补：A1~A10、A12、B1、B6、B11、C1、C3、C6（编号见第 29 条；A11 没动）

- **改之前**：用户还没提交 git，先把 `lib`、`test`、`tool`、`assets/web`、`windows/runner`、`log.md` 整份备份到仓库外的 `D:\AIClaude\ai_girlfriend_vrm_backup_20261114_1230`（4.7 MB）。用户提交之后这个文件夹可以删。
- **A1 你发的话立刻显示、失败可重发**：`ChatNotifier` 拆成 `addUserMessage`（先存）和 `requestReply`（再取回复），`sendMessage` 保留给旧调用方；主页存完就刷新列表。没收到回复的那句下面标“未送达 · 重发”（只在本次运行内标记），重发时撤掉原来那条再发。发送失败现在会记进 `voice.log`。
- **A2 表情 / 动作不再按单个字判断**（`deepseek_api.dart`）：表情只修两种情况——你在说难过 / 累 / 烦（整词、带否定的不算）而她是笑脸时收成平静，不再硬改成难过；你冲她发火时她不笑。动作推断改成整词、短语的表。表情修正只看模型给的值和你这句话，流式回复一开头就定下来，说到一半不再换脸；主页只在事后补出了动作时才再触发一次。
- **A3 切角色**（`vrm_viewer.html`）：每次加载一个编号，被顶掉的那次不进场景；旧模型用 `VRMUtils.deepDispose` 释放。两个加载入口合成一套。
- **A4**：模型加载好之后页面再报错只记日志，不再盖成“加载失败”；失败页加了“重新加载”；加载超时改成每次加载各算各的（20 秒）。
- **A5**：401 / 403 和其余 4xx 抛 `ApiRequestException`，不重试（原来密钥错要发 4 次、等 6 秒多）。
- **A6**：主页用发送计数代替布尔。**A7**：传给页面的字符串一律 `jsonEncode`。
- **A8 资源更新**（`avatar_display.dart` 的 `_syncAsset`）：Windows 上和 exe 旁边 `data/flutter_assets` 里的那份比大小，库和动作文件还比修改时间，变了才覆盖。
- **A9**：“这个 / 这是 / 这里”“怎么样 / 怎么办 / 什么意思”单独出现不算在问屏幕，要搭配“你看 / 看看”或“这个……是什么 / 怎么办”。
- **A10 语音合成失败**（`voice_provider.dart`）：还没出声就失败时，同一个语音重新连接再试一次，再不行换另一个填了密钥的语音（只用现成音色，不新建），都失败才提示。`SpeechFeed` 改成记下整句文字，换连接时从头再送。
- **A12**：括号超过 30 个字没闭合就当漏了右括号，后面照常念；加载时的物理预热 1000 步改 180 步；删掉引用未定义变量的 `randomPose` / `_buildPoseLibrary` / `_applyRandomPoseImmediate`（`_applyPose` 里有用户手调的姿势参数，留着没动）。
- **B1 关于你**：`lib/data/user_profile.dart` + 设置页最上面的卡片（`user_profile_card.dart`）：名字、想让她怎么叫你、生日（月日）、在一起的那一天。写进“此刻的情况”（生日当天 / 前一天 / 一周内、在一起第几天、周年），陪学里也带。
- **B6 文字边写边显示、长回复分条**：不管开没开语音都走流式；正在写的那条用 `ValueNotifier` 单独刷新，不重建整页。`lib/core/reply_bubbles.dart` 按句子把一条回复拆成最多 3 条气泡（只是显示，记录里还是一条）。桌宠小窗的气泡优先显示她的话（原来开着开放麦时一直显示“开放麦已打开”）。
- **B11**：草稿非空且 20 秒内敲过字算“正在打字”，她不主动插话（`CompanionHost.companionUserTyping`）；开始打字、开口说话时预热语音连接。
- **C1 光照**：去掉 ACES 色调映射，环境光 2.5 → 0.9、主光 2.0 → 2.2、背光 1.5 → 0.6。
- **C3 眼神**（新文件 `assets/web/js/eye-life.js`）：眨眼间隔 2.2~6 秒随机、18% 连眨；视线小幅游移、隔 6~14 秒看向别处一下；你发了消息她还没回时往斜上方看；鼠标在她旁边动时看过去（URL 带 `gaze=free` 或 `setGazeFollowsPointer(false)` 可关）；头最多跟 7 度，只在待机时跟。
- **C6 帧率**：两帧至少隔 16.2 毫秒（比背景模块自己的 16.17 毫秒上限大一点，否则 200 Hz 屏上背景会掉到 33 帧）；看不见她时不画，只每秒走 10 次动作 / 口型 / 表情的进度。“看不见”= 应用生命周期 `hidden`（最小化）或陪伴把她藏起来（`AvatarDisplay.windowHidden`）。
- **实测**：
  - 浏览器里打开 `vrm_viewer.html`：连着加载三个模型后场景里只有一个；学姐、御姐、治愈邻家、蕾姆、傲娇同桌在夜空 / 樱花 / 草地背景下肤色、瞳色、衣服颜色正常；30 秒里眨眼间隔 4.13 / 4.34 / 4.77 / 3.59 / 0.31 / 3.83 / 2.47 / 3.25 秒；鼠标在右上时视线落点和头都往右上，左下同理（头的方向交替量了 3 轮）。
  - 真实应用（`tool/windows_render_probe.dart`，Profile 构建，陪伴关闭，等后台预生成结束后再量，200 Hz 屏，1280×720，跑了三遍）：

| 状态 | 每秒画的帧数 | 应用的 CPU（占一个核） | 应用的显卡占用 | 独显功耗 |
|---|---|---|---|---|
| 不封顶（原来的做法） | 200 | 56.0% / 48.6% | 21.4% / 19.6% | 13.7 / 14.2 W |
| 封顶（现在） | 50 | 29.6% / 21.6% | 16.4% / 16.9% | 13.5 / 12.4 W |
| 藏起来 | 0 | 0.0% | 0.3% | 8.9 W |

  - 最小化：生命周期变 `hidden`，自动停画，还原后恢复。陪伴把她藏起来：停画，叫回来恢复。应用自己 `ShowWindow(SW_HIDE)` 时生命周期只是 `inactive`，所以这种情况靠 `windowHidden` 这个参数。
  - 真实应用截图看过：画面、聊天面板正常，页面是新的（`EyeLife`、灯光数值都对）。
- **自检**：`flutter analyze lib test tool` 10 条既有问题，没有新增；`flutter test` 330 项全过（原 266；新增 `reply_postprocess_test`、`speech_retry_test`、`user_profile_test`、`home_chat_test` 等）；`.cjs` 87 项全过（原 69；新增 `eye_life_test`、`viewer_render_test`）；`flutter build windows --release` 成功（09:35）。
- **过程里踩的坑**：
  - 主页的组件测试里，模拟的流式响应有一部分走真实的事件循环：要用 `tester.runAsync` 让真实时间走一小步再 `pump`，否则回复永远“写不完”；主页有一直在转的加载圈，不能用 `pumpAndSettle`；测试要覆盖 `currentCharacterIdProvider`，否则消息列表永远是空的。
  - PowerShell：`Get-Cpu - $x` 是把 `-` 和 `$x` 当参数传给函数，不是减法；5.1 读没有 BOM 的脚本按 ANSI，脚本里不能有中文；测“应用的 CPU”要把测量脚本自己排除（它是应用的子进程）。
  - 笔记本显卡负载轻时会降频，“占用百分比”换一轮就不可比：同一轮里交替测，并看功耗。
  - 内置浏览器面板在后台时页面每秒只有一两帧：把 `window.requestAnimationFrame` 换成 `setTimeout` 就能正常看动画，不用重载页面；背景层在 `document.hidden` 时不画，截到黑底是正常的。
- **没验证**：
  - 流式显示、失败重发、“关于你”、打字时不插话只有单元 / 组件测试，没有在真实应用里用真实模型聊过（探针不发消息）。
  - 语音失败重试只有单元测试；换成另一个语音时那一句的声音会不一样。
  - 鼠标移动在真实应用里能不能传到页面没测（浏览器里是好的）；换角色后显存实际降了多少没量；A8 没有专门测（真实应用启动正常）。
  - 动作词表收紧后，可能漏掉一些原来能补出动作的说法（宁可不动）。
- **没做**：A11（退出拖 7~8 秒）要先定位根因；第二、三批和 B8 等用户决定。

## 2026-11-16 17:55

### 31. 第三批（C2 C4 C5 B10 B13 C8）加 B2 B3 B7（编号见第 29 条）

- **改之前**：用户还没提交 git，又备份了一份到 `D:\AIClaude\ai_girlfriend_vrm_backup_20261115_1100`（`lib`、`test`、`tool`、`assets/web`、`windows/runner`、`log.md`、`pubspec.yaml`，4.9 MB）。
- **B7 记忆**（`memory_service.dart`）：事实从一句话改成 `{文字, 分类, 记下的时间, 是不是你让记的}`，分类是 基本情况 / 喜好 / 习惯 / 重要的人 / 正在做的事 / 其他；旧数据照样读得出来（全算“其他”，提示词里不加小标题）。你说“记住 / 帮我记住 / 别忘了……”时当场记下，并告诉她“你已经记下了”；“我记住了”“你记住了吗”“我会记住你的”不算。整理记忆时模型给分类，没变的事实保留原来的时间，你让记的不会被整理掉或改写；整理过程中你又让她记的也不会丢。模型整理的最多 40 条、你让记的另算最多 40 条。设置里加了「她记得的事」页面（`memory_page.dart`）：按分类看、点一条改或删、手动加一条、改摘要、看日记和日程。
- **B2 记事跟进**：你那句话里提到了将来的时间（明天、周五、下周、11月20号……）时，她回完之后让模型看一眼有没有“到时候值得问一句”的事（面试、考试、出差……），有就记进日程（日期 + 上午 / 下午 / 晚上）。前一天晚上 8 点到开始之前算“该提前关心”，结束后 3 天内算“该问结果”；她主动开口（不受“话多程度”限制，离上次开口至少 2 分钟）或者聊天回复里提到了，就记成关心过 / 问过，不重复问。日程写进“此刻的情况”；过期的自动清掉。
- **B3 开口问候**：打开应用 8 秒后（等她挥完手）她先说一句：第一次见面自我介绍，隔了一天以上可以说想你了，否则接上次的话；刚关掉 10 分钟内又打开不打招呼，你先开口了也不打。早上 5:30~10:30、午饭 11:40~13:10、晚饭 18:00~19:40、睡前 22:40~0:30 各说一句，一天一次（记在 `companion_daily_v1`，重启不重复）；打开应用时正好在这些时段，招呼里顺口带上，这一次就算说过了。这几种起因要求她一定开口。两个开关在设置的“桌面陪伴”里。
- **C4 表情**（`emotion-driver.js`）：原来 3.3 秒后不管还在不在说话都变回面无表情；现在开头 1.5 秒完整的一下，之后在说这句话时保持六成，说完留三成的底色 6 秒再用 3 秒收干净。你发新消息时立刻清掉。害羞、感谢会脸红：模型本身没有脸红的表情，在两边脸颊上各贴一片半透明粉色，位置和斜度按每个模型的脸量出来（`gesture-library.js` 的 `analyze` 里加了 `blush`）。
- **C2 光照**（新文件 `scene-light.js`）：8 张背景各一套光（“渐变光晕”就是第 30 条校准的那套白光），夜空偏冷、黄昏身后暖光最强、房间是灯的暖黄，换背景 1.2 秒过渡；卡通材质加一圈颜色取自背景的轮廓光；脚下一小块软阴影（镜头拉远才看得到）。
- **C5 待机和姿态**（新文件 `presence.js`）：待机小动作按时段挑（早上伸懒腰揉眼睛、白天别头发歪头、深夜打哈欠犯困），隔 9~23 秒不等，不连着重复；你按着说话键 / 开放麦正在收音时她侧耳（头歪 4 度、上身前倾）、隔 2~5 秒点一下头、不东张西望；你在打字时她微微凑近（停手 8 秒后不算）；你发完消息 0.45 秒还没回就歪头往上想。
- **B10 等回复**：除了上面的“想”的姿态，语言模型 1.3 秒还没写出第一个字时，有六成的概率先往语音前面送一声“嗯… / 唔… / 嗯，”（不进聊天记录、不连着两句都应；只在边写边读的千问 / 豆包语音下有）。设置里有开关。
- **B13 摸头戳脸**：点她的头顶 / 额头算摸头（低头、眯眼、脸红、害羞的表情），点脸颊算戳脸（往另一边躲一下、愣一下），不按键在头顶来回蹭几下也算摸头；拖动转镜头不算。然后让模型按她的性格回一句 20 字以内的话（记进聊天记录），20 秒内再碰只有表情动作；她正忙、你在打字、被藏起来时不回话。设置里有开关。
- **C8 聊天界面**：隔天的地方插一行“今天 / 昨天 / 11月12日 周四”；加载时是一行“她正在过来…”的小提示、加载好淡出，她自己 0.7 秒淡入（原来是转圈一下子换成人）。
- **实测**：
  - 浏览器里打开 `vrm_viewer.html`：黄昏背景身后有暖色轮廓光，夜空下肤色偏冷，房间里暖黄；害羞时两颊脸红（学姐、治愈邻家；先后加载两个模型后场景里只有一个模型、两片脸红）；用鼠标点头顶是摸头（闭眼低头脸红），点脸颊是戳脸（往另一边躲），拖动转镜头不算；页面没有报错。
  - 真实应用（`tool/windows_render_probe.dart`，Profile 构建，陪伴关闭，200 Hz 屏，1280×720，樱花背景）：装进应用的页面里三个新脚本都在，灯光是樱花那套（0.92 / 2.15 / 0.75），场景里一个模型；脚本触发摸头后脸红 1.0，截图看到两颊脸红、聊天里“昨天”的日期分隔。最小化、陪伴藏起来都停画，回来恢复。

| 状态 | 每秒画的帧数 | 第 30 条 | 第一轮（转圈没停） | 第二轮（修好后） |
|---|---|---|---|---|
| 不封顶 | 200 | 56.0% / 48.6% | 78.4% / 86.0% | 46.6% / 41.4% |
| 封顶（默认） | 50 | 29.6% / 21.6% | 56.7% / 65.3% | 20.0% / 25.6% |
| 藏起来 | 0 | 0.0% | 53.7% | 2.8% |

  （数字是应用占一个核的 CPU。）
- **自检**：`flutter analyze lib test tool` 10 条既有问题，没有新增；`flutter test` 363 项全过（原 330；新增 `memory_events_test`、`memory_page_test`，`companion_controller_test` 加了打招呼、饭点、记事跟进、“记住”、摸头回话等 11 条，`home_chat_test` 加了日期分隔）；`.cjs` 102 项全过（原 87；新增 `presence_test`、`scene_light_test`）；`flutter build windows --release` 成功（17:58）。探针加了三项检查：新脚本在不在、摸头能不能脸红、那一刻截图。`emotion_driver_test` 里原来有几条断言写的就是“说话时也不保持表情、3.3 秒回到面无表情”，C4 就是要改这个，按新行为改了断言（说话中保持、说完留底色、最后仍然完全收干净）。
- **过程里踩的坑**：
  - 加载提示改成“淡出”后，转圈虽然看不见了，动画还在一直跑，Flutter 按 200 Hz 不停重画整个界面：第一轮探针里应用 CPU 每档都多了约 30 个百分点，连“藏起来、一帧不画”那档都有 54%（上次 0%）。包一层 `TickerMode`，加载好就停掉。以后界面上加了会动的东西，都要跑一遍探针看“藏起来”那一档。
  - 内置浏览器里调试时把 `requestAnimationFrame` 换成了定时器，那个页面在后台会一直画：跑实机探针前要先关掉，否则抢显卡、CPU。
  - Python 补丁脚本里路径写成 `"D:\AIClaude\ai_..."` 时，`\a` 被当成响铃字符，打不开文件：要写双反斜杠。
- **没验证**：
  - 打开应用的招呼、早安饭点晚安、记事跟进、“记住……”、摸头回话、先应一声：只有单元 / 组件测试，没有在真实应用里用真实模型跑过（探针关着陪伴，不发消息）。
  - 摸头在真实应用里是用脚本触发的（脸红实测 1.0、截图看过）；用鼠标点只在浏览器里试过（点头顶、戳脸颊、拖动不算都对）。
  - 脸红只在“温柔学姐”“治愈邻家”上看过，其余 5 个模型没看；光照看过黄昏、夜空、樱花、房间四张背景。
  - 开放麦 / 按键说话时的侧耳点头没用真实麦克风试过。
- **需要知道的**：每次打开应用的招呼、每个饭点那句、每次摸头回话都是一次模型请求；记日程只在你那句话提到将来的时间时才多发一次小请求。摸头回话会记进聊天记录。先应一声“嗯…”时，这句话前面的情感标签（千问的 [sad] / [angry]）会丢。
- **没做**：B4（心情和亲密度）、B5（她的作息）；A11、C7、B9 要先验证；B8 等用户决定。

## 2026-11-16 21:45

### 32. B4 心情和亲密度、B5 她的作息、B8 开放麦按字打断（用户选 A）、B9 游戏里喊名字才回、A11 退出慢（根因修掉）；删掉代码现算的动作；每个角色有了名字

- **改之前**：备份到 `D:\AIClaude\ai_girlfriend_vrm_backup_20261116_2050`（`lib`、`test`、`tool`、`assets/web`、`windows/runner`、`log.md`、`pubspec.yaml`，5.1 MB）。
- **删掉代码现算的动作**（用户要求）：`gesture-library.js` 里的程序化动作 G 全删（歪头、叹气、困得点头、凑近、竖拇指、摇手指、招手、比心、嘘、戳脸颊、揉眼睛、捂脸、别头发、拍胸口、合十、害羞、叉腰、抱臂、伸懒腰、哼扭头、兴奋，共 21 个），连同只给它们用的代码（解析 IK 摆手臂、手形、身体欧拉角、逐帧生成 `buildClip`），文件 1565 → 974 行；只留真人动作 M（21 个名字、19 个动作文件）和它们用到的过渡、贴合、推开。Dart 的动作白名单、聊天和陪学提示词、漏给动作时按说法补动作的表跟着删；模型再给删掉的名字一律当 `talk`（只说话）。待机小动作池改成真人动作和动作文件（打哈欠、托下巴想、开心待机、轻轻晃头）。实验台不再生成 G。**保留了**：她听你说话时侧耳点头、想事情时歪头、摸头戳脸时低头 / 躲一下（`presence.js` 里头和上身的小幅姿态，不在动作库里）。
- **每个角色有了名字**（`lib/models/character_names.dart`）：预设角色用人设里本来的名字——苏晚、林小满、夏柠、沈知意、温念、拉姆、蕾姆；角色列表、主页顶栏、聊天面板、「她记得的事」、声音卡片显示名字，备注（温柔学姐……）放在名字下面。`Character.name` 没改：模型文件和默认背景是按它对应的。每个名字带一组“喊她”的写法（小满、柠柠、知意……，加上识别常听成的同音字，如夏宁、苏婉、苏皖），“满满的”“念念不忘”这类常用词不收。自定义角色就用你起的名字，三个字的只喊后两个字也算。
  - 豆包流式识别加了热词（按官方文档《大模型流式语音识别 API》：`request.corpus.context` 填 `{"hotwords":[{"word":…}]}` 序列化后的字符串，双向流式约 100 token）：她的名字和常用叫法。真实接口对比（`tool/asr_hotword_probe_test.dart`，合成 6 句喊名字的话）：不带热词认对 3/6（听成“苏皖”“勿念”“损之愈”），带热词 6/6。
- **B9 游戏里分清是不是对她说的**：开着游戏陪伴、用开放麦时，你喊了她的名字（含同音字）、或者她刚说完 12 秒以内你接话，才发给她；她正说话时你开口又没叫她，当作在跟队友说，不打断她也不发；没发的那句状态条显示“没叫苏晚，当作在跟别人说”，之后 15 秒她不主动插嘴；“此刻的情况”里告诉她喊名字才是在跟她说。按键说话不受影响。设置里「游戏陪伴时喊她名字才回」（默认开）。
- **B8 开放麦打断**（用户选 A，改了原来的“说满 2 秒才打断”）：流式识别边说边出字，她说话时一听出你说的不是“嗯、哈哈、好的”这类应声就让她停下（实测假数据下 1 秒内）；识别服务不出字时（MiMo 整段识别）还是说满 2 秒；游戏陪伴里只有喊她名字才打断。
- **B4 心情和亲密度**（`lib/domain/companion/mood_service.dart`，存在 `companion_mood_v1:<角色>`）：心情 -1~1，你说伤人的话掉 0.45（和表情修正用同一套说法），道歉哄她回升但不会一下子变开心，夸她、她自己开心 / 害羞 / 感谢往上走，难过、生气往下；按时间回到平常（生气半衰期 40 分钟、开心 30 分钟）。亲密度 0~100：按已经聊过的天数起步（最多 60），每天第一次聊天 +1、每轮 +0.2、说好话 +0.5、摸头 +0.3，一天最多涨 3，说伤人的话 -2。影响：“此刻的情况”里写心情（“你现在还在生我的气……别装作没事”）和亲密度档位（刚在一起不久 / 很熟 / 很亲近 / 形影不离）；还在生气时她这句的笑脸收成平静（你在道歉、哄她除外，害羞照常），表情和存进记录的都按修过的；脸上留一层底色（`emotion-driver.js` 的 `setMood`：生气 0.16、低落 0.18、开心 0.14，别的表情来了让开）；心情低落时待机不挑开心的那个；普通聊天时生着气话少一档。「她记得的事」最上面显示“现在：还在生气（你刚才对她说了很伤人的话）· 亲密度”。设置里「她有自己的心情」。
- **B5 她的作息**（`lib/domain/companion/daily_life.dart`）：7 个预设角色各一张工作日 / 周末的作息（苏晚上午实习或写论文、下午图书馆、傍晚喂橘猫；沈知意 9:30 上班常加班；温念 23:30 就睡……拉姆蕾姆在宅邸里周末一样），自定义角色用一张笼统的、人设里写了别的以人设为准。每段有几种说法，按角色 + 日期 + 时段固定挑一种，一天之内怎么问都一样。“此刻的情况”里写现在在做什么、今天早些时候做了什么、接下来做什么；按作息在睡觉时告诉她是被吵醒的。普通聊天时，她在上课 / 上班话少一档，按作息在睡觉时只说打招呼、早安晚安、记挂的事这几种一定要说的。设置里「她有自己的作息」。
- **A11 退出拖 7~8 秒**（根因）：
  - Windows 事件日志里每次关 Release 版（11-14 00:25、11-14 12:15、11-15 09:59）都有两条崩溃：`flutter_windows.dll` 偏移 `0x16165` 访问冲突（`0xC0000005`），因为发生在窗口回调里升级成 `0xC000041D`；Windows 错误报告每条处理 3~4 秒，进程就拖了 7 秒多。第 19 条记的“旧版同样如此”也是它。
  - 新增退出探针 `tool/windows_exit_probe.dart`（陪伴关着、或者开着陪伴但把语言 / 识图模型换成“没配置”，她说不了话也写不了聊天记录）按正常的关窗口路径退出，外面的脚本量窗口消失、进程退出的时间和退出码：陪伴开不开都崩（`flutter run` 启动时没有错误报告接手，所以只有 0.2 秒）；只开麦克风、托盘、按键说话也一样，说明和陪伴无关。
  - 临时在原生入口加了一个异常追踪（向量异常处理 + 调用链 + 符号，只在设置了环境变量时生效）：崩在引擎被拆掉的过程中，`webview_windows` 插件的析构函数里 `SetMethodCallHandler(nullptr)` → `FlutterDesktopMessengerSetCallback` 读了已经释放的引擎（地址 `0x1C8`）。
  - 修（`packages/webview_windows/windows/`，项目里带着的插件副本）：插件拿住引擎 messenger 的句柄（加引用计数），析构时 `FlutterDesktopMessengerIsAvailable` 说引擎已经停了，就不再注销通道和纹理（引擎都没了，不用注销）。实测：Release 版直接启动（和你平时一样）关窗口 0.22 秒退出，退出码 0，没有错误报告。
  - 走过的弯路：先试了 Dart 这边 `AppLifecycleListener.onExitRequested` 在引擎拆掉前关 WebView——Windows 上点关闭这条路引擎不问 Dart，没起作用，已撤掉；临时追踪代码查完已删（头文件进了回收站），`windows/runner` 和改之前一样。
- **实测**：
  - 浏览器里打开 `vrm_viewer.html`（学姐）：`setMood(-0.7,'angry')` 后生气通道 0.15，回到平常后 0，开心 0.14；心情低落时挑待机 300 次没有开心待机、出现低落待机；`triggerAction('tilt_head')`（删掉的）只保持待机，`think` 正常播；动作库 21 个名字。
  - 真实应用（`windows_render_probe.dart`，陪伴关着、樱花背景，跑了两轮，第一轮数字抖得厉害）：页面三个新脚本都在、场景一个模型、摸头脸红 1.0，主页顶栏和聊天面板显示“苏晚”“和苏晚的日常”；第二轮 封顶 25.7% / 23.6%、藏起来 1.6%（第 31 条 20.0% / 25.6%、2.8%），最小化和陪伴藏起来都停画。
- **自检**：`flutter analyze lib test tool` 10 条既有问题，没有新增；`flutter test` 388 项全过（原 363；新增 `character_names_test`、`mood_daily_life_test`，`companion_voice_test` 加 7 条按字打断 / 喊名字，`companion_controller_test` 加作息、心情、游戏喊名字 3 条，`doubao_asr_test`、`memory_page_test`、`gesture_actions_test` 各加几条；原有用例里写着程序化动作的改成真人动作）；`.cjs` 103 项全过；`flutter build windows --release` 成功（21:40）。控制器测试里作息、心情默认关着（下午 3 点按作息她在“忙”，会话少，影响别的用例），专门的测试自己打开。
- **过程里踩的坑**：
  - MSVC 把警告当错误：原生代码里写中文注释（文件是不带 BOM 的 UTF-8，系统代码页 936）报 C4819、`fopen` 报 C4996，原生文件注释一律写英文。
  - `flutter::PluginRegistrar::registrar()` 是 protected，拿原始句柄要在插件的 C 入口函数里取。
  - bash heredoc 里写 Windows 路径又吃掉了反斜杠：补丁脚本里的路径改用正斜杠。
- **没验证**：
  - 心情、作息、喊名字、按字打断都只有单元 / 组件测试，没有用真实模型、真实麦克风聊过；游戏里喊名字没在真实游戏语音下试过（热词只用合成的 6 句测过）。
  - 亲密度的涨法、心情回落的快慢是我定的数，要你用一阵再看合不合适。
- **需要知道的**：删掉的那 21 个动作，模型偶尔还会给（历史记录里有），会当成只说话；她说话时开放麦更容易被你打断了（只要说的不是应声）；游戏陪伴里不喊名字、又隔了 12 秒以上的话不会发给她；心情、作息、喊名字三个开关在设置的“桌面陪伴”里。

## 2026-11-17 21:50

### 33. 删掉 build 后重新构建正式版

- 用户删了 `build/` 要重新构建。第一次 `flutter build windows --release` 在安装那一步失败：`file INSTALL cannot find "build/native_assets/windows"`。原因是 `.dart_tool` 里的缓存还在，Flutter 认为“原生资源”这一步已经做过、没有重新建这个文件夹（本项目没有原生资源，文件夹是空的）。手动建好空的 `build/native_assets/windows` 再构建就过了（也可以 `flutter clean` 后重来，但要重新生成全部缓存）。
- 结果：`build/windows/x64/runner/Release/ai_girlfriend.exe`（11-17 21:48），`webview_windows_plugin.dll` 是带第 32 条退出修复的新版本，页面脚本是最新的（动作库里只有真人动作）。代码没有改动。

## 2026-11-21

### 34. Git 提交 version_3(total renewal)（用户授权执行）

- 用户要求把当前改动提交，提交说明 `version_3(total renewal)`：分支 `dev_cf`，提交 `61e6024`，128 个文件（第 18~33 条的全部工作：桌面陪伴、语音、真人动作、检修几批、心情作息喊名字、退出崩溃修复、探针和测试）。没有推送。
- 提交前查过要提交的内容里有没有密钥（sk- 开头、UUID 格式、Bearer、长串引号字符串）：只有豆包音色名和插件的方法名，没有密钥。
- 没提交：项目根目录的 `Mma Kick.fbx`（第 28 条验证转换流程用的测试文件，应用没用到），还在磁盘上。这条日志本身是提交之后写的，还没提交。
- 用户提交之后，仓库外的三份备份（`ai_girlfriend_vrm_backup_20261114_1230`、`_20261115_1100`、`_20261116_2050`）可以删了。

## 2026-11-21 17:21:00

### 35. v4 升级 Phase 1：安全加密、资源生命周期与打包清理

- **Hive 本地 AES-256 加密与 Windows DPAPI 密钥托管**（`windows/runner/desktop_bridge.cpp/.h`、`lib/data/hive_cipher_store.dart`、`lib/data/storage_service.dart`、`lib/main.dart`）：
  - 原生桥新增 `protectBytes` / `unprotectBytes`（链接 `crypt32.lib` 调用 `CryptProtectData`/`CryptUnprotectData`），仅限当前 Windows 用户解密。
  - 新增 `HiveCipherStore`，首次生成 32 字节密钥经 DPAPI 密文存盘（`ai_girlfriend_sec/hive_key.dpapi`）；迁移机制按 Box 逐个读取旧明文数据并以 `HiveAesCipher` 重建后原子写入 `.hive_encrypted_v1` 标记。
  - 经验总结：Hive 2.2.3 的 `openBox` 在校验失败时会将内部 `Completer` 异步置错导致 Zone 未捕获异常，故迁移前先依据逐 Box 迁移清单读取旧明文再切换密文，避免先用密文试探明文 Box。
- **连接池与模型切换修复**（`lib/domain/chat_provider.dart`、`lib/presentation/widgets/avatar_display.dart`）：
  - `llmApiProvider` / `visionApiProvider` 补充 `ref.onDispose(api.dispose)`，消除切换密钥/模型时的 `http.Client` 泄漏。
  - `AvatarDisplay.didUpdateWidget` 同步对比 `old.modelPath != widget.modelPath`，修正同角色换模不重载问题。
- **本地 `shelf` 服务器收口与冗余清理**：
  - 静态文件读取改用 `f.openRead()` 流式传输与 `Content-Length`，校验 `resolveSymbolicLinksSync()` 位于 `vrmDir` 内，CORS 收口为 `http://127.0.0.1:$_port`。
  - 移除对已删旧 JS（`wlipsync-processor.js` / `gesture-engine.js` / `ws-blendshape-client.js`）的无效拷贝，`pubspec.yaml` 显式列出运行时 JS 资产；将未使用的 `Mma Kick.fbx`、`flutter_01.log` 及 4 个 `*.umd.js`/`three-vrm.cjs` 移入系统回收站。
- **验证**：`flutter test` **389 项全过**（含新增 `test/hive_encryption_test.dart`）、全部 `.cjs` 测试 **0 失败**、`flutter analyze`（Phase 1 修改文件）**0 issues**。


## 2026-11-21 17:31:00

### 36. v4 升级 Phase 2：DXGI 截屏、Silero VAD、长期记忆按需召回与 VRM 瘦身

- **DXGI Desktop Duplication 截屏升级**（`windows/runner/desktop_bridge.h/.cpp`、`CMakeLists.txt`）：
  - 链接 `d3d11.lib`、`dxgi.lib`，实现 `InitDxgiForMonitor` + `CaptureMonitorDxgi` 复用 D3D11 设备与 `IDXGIOutputDuplication`，遇到切换显示器或 `DXGI_ERROR_ACCESS_LOST` 自动重建，任何失败无缝回退 GDI `StretchBlt`，并保留遮盖应用自身窗口与 16×16 灰度指纹逻辑。
- **ONNX Runtime + Silero VAD v5 原生接入**（`windows/runner/silero_vad.h/.cpp`、`windows/CMakeLists.txt`、`lib/domain/companion/voice_input.dart`）：
  - 使用纯 C API (`onnxruntime_c_api.h` v1.20.1) + `LoadLibraryW` 动态加载 `onnxruntime.dll`，加载 `assets/models/vad/silero_vad.onnx`（输入 `input [1, 576]` 含 64 采样上下文、`state [2, 1, 128]`、`sr []`），保持 `/W4 /WX` 与 `_HAS_EXCEPTIONS=0` 零编译警告。
  - 原生端通过 `onMicVad` 通道回报帧级人声概率；`EnergyVad.add` 支持双滞回概率阈值（起音 ≥ 0.50、保持 ≥ 0.35）屏蔽机械键盘/鼠标敲击声，未收到原生概率时无缝回退自适应底噪能量判定。
- **长期记忆分层与按需召回**（`lib/domain/companion/memory_service.dart`、`companion_controller.dart`）：
  - `maxAutoFacts` / `maxPinnedFacts` 上限均扩展至 `200`。
  - 当事实超过 24 条时启用分层渲染：全部 `basic` 画像 + 最近 6 条 `pinned` 常驻，其余基于当前输入及近 2 轮对话做中文 2-gram + 英文词 IDF 相似度召回 Top-K（含最近 4 条保留）。
- **VRM 内置贴图压缩瘦身**（`tool/compress_vrm_textures.py`）：
  - 原始未压缩模型已备份至 `D:\AIcursorclaude\vrm_originals_backup\`。将超 1024 px 贴图 Lanczos 等比缩放，非透明/全不透明 RGBA 贴图转 JPEG (q=85)，真透明纹理保留优化 PNG 并重建 4 字节对齐 GLB/VRM：
    - `genki.vrm`: 25.54 MB → 7.94 MB (-68.9%)
    - `iyashi.vrm`: 16.32 MB → 6.27 MB (-61.6%)
    - `oneesan.vrm`: 29.39 MB → 15.07 MB (-48.7%)
    - `ram.vrm`: 17.09 MB → 7.77 MB (-54.5%)
    - `rem.vrm`: 17.37 MB → 7.76 MB (-55.3%)
    - `senpai.vrm`: 16.57 MB → 7.85 MB (-52.6%)
    - `tsundere.vrm`: 27.02 MB → 8.44 MB (-68.8%)
    - 合计：**149.30 MB → 61.11 MB（-59.1%）**。
- **验证**：`flutter test` **393 项全过**（含新增 `test/silero_vad_routing_test.dart`、`test/memory_recall_test.dart`）、全部 `.cjs` **0 失败**、`flutter build windows --release` 构建通过并产出完整 `ai_girlfriend.exe`、`onnxruntime.dll` 与 `silero_vad.onnx`。


## 2026-11-21 17:42:52

### 37. v4 升级 Phase 3：核心能力补全（自定义 VRM、自定义端点、识图贴图、停止/搜聊、安全备份）

- **外部 `.vrm` 模型导入与校验**（`lib/data/custom_vrm_store.dart`、`lib/presentation/pages/character_create_page.dart`、`lib/presentation/widgets/avatar_display.dart`、`windows/runner/desktop_bridge.cpp/.h`）：
  - 新增原生文件选择 `pickFile`/`saveFile`（链接 `comdlg32.lib` 调用 `GetOpenFileNameW`/`GetSaveFileNameW`）。
  - `CustomVrmStore` 校验 GLB 魔数与 `extensions.VRM` / `extensions.VRMC_vrm` 结构，复制到 `${appDir}/vrm/custom/` 并通过本地静态服务器提供 `custom/*.vrm` 路由。
- **自定义 OpenAI 兼容 / Ollama 端点与自定义模型名**（`lib/data/llm_provider.dart`、`lib/domain/chat_provider.dart`、`lib/presentation/widgets/model_key_card.dart`、`lib/presentation/pages/settings_page.dart`）：
  - 新增 `CustomLlmConfig`（`custom_chat` / `custom_vision`），兼容本地 Ollama / vLLM / LM Studio 等 `http://localhost`/`127.0.0.1`/`::1` 端点（允许无 API Key 且请求不附带 `Authorization` 头），支持视觉开关配置。
- **聊天图片发送、剪贴板 Ctrl+V 贴图与视觉模型桥接**（`windows/runner/desktop_bridge.cpp`、`lib/models/message.dart`、`message.g.dart`、`lib/presentation/widgets/chat_input.dart`、`chat_bubble.dart`、`home_page.dart`）：
  - Windows 原生 `readClipboardImage` 读取 `CF_DIB`/`CF_DIBV5` 通过 WIC 编码为 JPEG 字节；聊天输入框支持选图、Ctrl+V 贴图预览与撤销，消息泡泡支持缩略图与点击大图预览，并新增 Hive 字段 `@HiveField(7) imagePath`、`@HiveField(8) toolJson`。
  - 支持直接发图给具备 Vision 能力的模型，或由配置的识图模型先转写画面描述后注入文本模型上下文。
- **流式停止生成、语音重播、重新生成与历史记录搜索**（`lib/data/deepseek_api.dart`、`lib/presentation/pages/home_page.dart`、`chat_input.dart`、`chat_bubble.dart`）：
  - 新增 `CancelToken` 与 `CancelledException`，中止 SSE 流并保留已生成片段、中断 TTS 播放；助手消息支持一键重播语音与重新生成；聊天面板支持关键词搜索与日期跳转过滤。
- **数据一键 JSON 备份与迁移 + 槽位查找修复**（`lib/data/backup_service.dart`、`lib/domain/character_provider.dart`、`lib/data/doubao_tts.dart`）：
  - `BackupService` 导出/合并导入自定义角色、聊天消息、长期记忆、心情与档案等，默认剥离 `apikey.*`/`_api_key`/`doubao_tts_slots` 等全部敏感密钥；新增 `CharacterNotifier.refresh()`。
  - 修复 `DoubaoTts._otherCharacters` 在存储实例仅含部分角色时漏查 `VoiceProfiles.presets.keys` 导致槽位冲突的问题。
- **验证**：新增 [phase3_features_test.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/test/phase3_features_test.dart)（4 项全过）；全量 `flutter test --reporter=compact` **397 项全过**；全部 `test/*.cjs` 脚本 **0 失败**；17 个 Phase 3 相关 Dart 文件 `flutter analyze` **0 issues**。


## 2026-11-21 17:53:49

### 38. v4 升级 Phase 4：日记日历、陪伴模式扩展、离线环境白噪音、现实感知与 3D 拍照棚

- **日记日历、5 阶亲密度里程碑与生日/纪念日动效**（`lib/domain/companion/mood_service.dart`、`lib/presentation/pages/memory_page.dart`、`assets/web/js/companion-background.js`、`home_page.dart`）：
  - `MoodService` 新增 `ClosenessMilestone` 5 阶成长体系（Lv.1 初识 → Lv.5 挚爱）、`milestoneOf`、`nextMilestoneProgress`，并在 `describe()` 写入等级称谓。
  - [memory_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/memory_page.dart) 升级亲密度卡片进度条与 5 阶徽章，日记区改为月度交互日历（标注有日记的日期，点击即查看对应内容）。
  - `companion-background.js` 新增 `celebrate()` 粒子绽放效果；主页结合 `UserProfile` 在用户生日或相伴整百天/周年纪念日展示横幅并触发庆祝光效。
- **看剧陪伴（`watch`）与睡前陪伴（`bedtime`）模式**（`companion_mode.dart`、`companion_controller.dart`、`scene-light.js`、`vrm_viewer.html`、`home_page.dart`）：
  - `CompanionMode` 扩展 `watch`（90 秒识图间隔、不剧透吐槽）与 `bedtime`（`watchesScreen == false` 绝不截屏、轻柔哄睡引导）。
  - `SceneLight` 新增独立 `BEDTIME_PRESET`（暖黄低照度床头灯）与 `setBedtime(enabled)` 平滑过渡（不改动原有 8 组场景预设键名）；睡前结束可将晚安随笔写入今日日记（`MemoryService.writeDiaryNote`）。
- **跨平台离线环境白噪音混音器**（`assets/web/js/ambient-noise.js`、`lib/presentation/widgets/ambient_noise_panel.dart`、`avatar_display.dart`）：
  - 基于 Web Audio API 零音频素材程序化合成 5 条音轨（细雨、壁炉炭火、海浪潮汐、咖啡馆低语、森林微风），支持独立音量、总音量及定时关闭最后 60 秒淡出，Windows 与移动端通用。
- **AI 自定义作息生成 + 内置节日与免费城市天气**（`daily_life.dart`、`character_create_page.dart`、`world_context.dart`、`settings_page.dart`）：
  - `DailyLife` 支持自定义作息 `parseScheduleJson` 解析与本机保存（角色创建/编辑页支持一键调用语言模型生成专属作息表）。
  - 新增 [world_context.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/world_context.dart)（内置公历与 2025–2030 农历主要节日，基于 Open-Meteo 免 Key 查询城市天气并缓存 2 小时、3 秒超时静默回退）；设置页新增可选城市输入框。
- **3D 拍照棚与机位预设**（`assets/web/vrm_viewer.html`、`photo_studio_overlay.dart`、`avatar_display.dart`、`home_page.dart`）：
  - 新增特写 / 半身 / 全身镜头平滑插值 `setCameraPreset` 与叠加 `#bg-canvas` + WebGL 画布的 `capturePhoto()` 合成导出 PNG。
- **验证**：新增 [test/ambient_noise_test.cjs](file:///D:/AIcursorclaude/ai_girlfriend_vrm/test/ambient_noise_test.cjs)（2 项全过）与 [test/world_context_test.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/test/world_context_test.dart)（4 项全过）；UI 与核心测试（`world_context_test`、`memory_page_test`、`companion_ui_test`、`companion_pages_layout_test`、`home_chat_test`）**29 项全过**；全部 `test/*.cjs` **0 失败**（其中修正了 `window._cameraAnim` 在 Node VM 沙箱作用域下的引用问题）；14 个 Phase 4 修改文件 `flutter analyze` **0 issues**。


## 2026-11-21 17:58:43

### 39. v4 升级 Phase 5：轻量白名单工具调用、文案与用量估算同步及 Release 全量验收

- **轻量白名单工具调用**（[lib/domain/companion/companion_tools.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_tools.dart)、`lib/models/character.dart`、`lib/data/deepseek_api.dart`、`lib/presentation/pages/home_page.dart`）：
  - 新增 `CompanionToolParser`，严格白名单放行 `set_timer`（1–240 分钟，含可选提醒语）、`add_reminder`、`change_background`、`switch_mode`、`toggle_white_noise`，未知工具或越界参数静默丢弃。
  - 更新角色系统提示词与 `_parseResponse` / 流式 `StreamedReplyParser`、`HomePage._executeToolCall`（自动清理 `_toolTimers`，计时到点触发 SnackBar、系统托盘通知与语音播报）。
- **费用估算、文案与文档同步**（[lib/data/usage_meter.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/usage_meter.dart)、`lib/presentation/pages/settings_page.dart`、[README.md](file:///D:/AIcursorclaude/ai_girlfriend_vrm/README.md)）：
  - `UsageToday` 新增多供应商按量估算 `estimatedYuanFor(providerId)`（覆盖 DeepSeek / 火山方舟 / MiMo，自定义端点标示本地/自定义）；修正设置页按键说话识别描述并更新 `README.md` v4 文档。
- **v4 全量终版验收**：
  - `flutter analyze lib test`：**0 个新增问题**（仅存 10 条既有 `*_web.dart` / `*_platform.dart` / `*_wrapper.dart` 基线告警，已清理 `silero_vad_routing_test.dart` 多余导入）。
  - `flutter test --reporter=compact`：**403 项全部通过**（含新增 [companion_tools_test.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/test/companion_tools_test.dart) 等全量单测与组件布局测试）。
  - `test/*.cjs`（13 个脚本）：**105 项全部通过，0 失败**。
  - `flutter build windows --release`：在 57.7 秒内零警告编译通过，产出 `build\windows\x64\runner\Release\ai_girlfriend.exe`（附带 `onnxruntime.dll`、`onnxruntime_providers_shared.dll`、`webview_windows_plugin.dll`、`silero_vad.onnx` 及瘦身后的 VRM/Web 资产）。


## 2026-11-21 18:58:04

### 40. 体验打磨与缺陷修复：移除睡前模式、消除说一半卡顿、丝滑设置/切换角色转场

- **1. 删除「睡前」选项**（[companion_mode.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_mode.dart)、[companion_tools.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_tools.dart)、[home_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)、[avatar_display.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/avatar_display.dart)、[vrm_viewer.html](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/vrm_viewer.html)、[scene-light.js](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/scene-light.js)、[README.md](file:///D:/AIcursorclaude/ai_girlfriend_vrm/README.md)）：
  - 移除 `CompanionMode.bedtime` / `_HomeMode.bedtime`、顶栏「睡前」分段、睡前暖黄床头灯预设 `BEDTIME_PRESET`/`setBedtimeLight`、`switch_mode` 白名单中的 `bedtime` 及睡前底栏（保留独立白噪音按钮与原 B3 定时问候文案）。
- **2. 修复说话说一半卡一下的问题**（[vrm_viewer.html](file:///D:/AIcursorclaude/ai_girlfriend_vrm/assets/web/vrm_viewer.html)、[doubao_tts.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/doubao_tts.dart)、[home_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)、[test/doubao_tts_test.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/test/doubao_tts_test.dart)）：
  - 根因：`playPcm` 原在 `state.nextTime < now + 0.02` 时人为顺延至 `now + 0.05` 插入静默空隙且首包缓冲偏小（60ms）；豆包单向流式 `DoubaoSpeechSession` 原先串行合成每句且 `doubaoFirstClauseChars = 6`；且首字填充音触发较早（1.3s）、偶发流式末段重复触发动作重载。
  - 修复：`playPcm` 引入 240ms 初始抖动缓冲 + 120ms 稳态分块，仅在真正欠载（`< now + 0.005`）时续接并带 3ms 线性淡入消爆音，消除人为静音空档；`DoubaoSpeechSession` 扩展微任务调度后台单槽并发预取下一句并按严格顺序吐出音频流，`doubaoFirstClauseChars` 提至 `10`；`home_page.dart` 将填充音延迟放宽至 `2200ms`，并在流式阶段已触发有效动作且情绪未变时跳过半途重复触发动作。
- **3. 优化设置页与切换人物页流畅度**（新增 [smooth_route.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/smooth_route.dart)，调整 [home_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)、[settings_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)、[character_list_page.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/character_list_page.dart)、[autostart.dart](file:///D:/AIcursorclaude/ai_girlfriend_vrm/lib/data/autostart.dart)）：
  - 新增 `smoothPageRoute`（不透明 `RepaintBoundary` + `GlassBackdrop`、200ms `easeOutCubic` 淡入微移转场）。
  - `HomePage` 打开子页面期间通过 `_subpageOpen` 临时置 `windowHidden = true`（暂停 WebView 3D/背景 60fps 渲染）并关闭 `HomePage` 的大面积 `BackdropFilter` 模糊重绘。
  - `SettingsPage` 改为 `ListView.builder` 按视口懒加载各分组；`Autostart` 缓存状态并在转场后延迟 250ms 查询注册表；`CharacterListPage` 为角色卡片包上 `RepaintBoundary`。
- **验证**：`flutter analyze lib test` 0 新增告警（仅存 10 条既有基线 info/warning）；`flutter test --reporter=compact` **404 项全过**（含新增豆包并发预取单测）；13 个 `test/*.cjs` **105 项全过**；`flutter build windows --release` 因后台运行中的 [ai_girlfriend.exe](file:///D:/AIcursorclaude/ai_girlfriend_vrm/build/windows/x64/runner/Release/ai_girlfriend.exe)（PID `26760`）占用文件句柄在链接阶段报 `LNK1104`，待用户退出运行实例后即可直接重新打包覆盖。

## 2026-11-21 19:02:45

- 用户关闭旧进程后重新执行 `flutter build windows --release` 成功（用时 28.9 秒），生成最新正式版 [ai_girlfriend.exe](file:///D:/AIcursorclaude/ai_girlfriend_vrm/build/windows/x64/runner/Release/ai_girlfriend.exe)（179,200 字节，`2026/11/21 19:02:36`）。

## 2026-11-21 19:14:46

### 41. Git 提交 version 3.1(fix some bugs)（用户授权执行）

- 按用户指令在分支 `dev_cf` 完成本地提交 `c4f415d7386640c952cd1dd39f67b35bb57b605f`（短哈希 `c4f415d`），提交说明 `version 3.1(fix some bugs)`，未执行推送（no push）。
- 本次提交涵盖 **73 个文件**（`+11649 / -7730` 行），包含 v4 全套升级、瘦身后的离线 VRM 模型与 ONNX Runtime / Silero VAD 资产、以及「移除睡前模式、修复说话卡顿、丝滑设置与人物页转场」三项优化；提交前已扫描 `git diff` 确认无敏感密钥泄露（本条提交日志写入于 `c4f415d` 之后）。


## 2026-11-21 19:25:58

### 42. 五项视听与表情动作拟真精调 + DSP 客观自检验收

- **1. 重构离线环境白噪音合成器并完成 DSP 客观验收**（[assets/web/js/ambient-noise.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/ambient-noise.js)、[test/ambient_noise_test.cjs](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/ambient_noise_test.cjs)）：
  - 根因：原版将 3 秒单声道粉噪直接循环并通过单个固定 `BiquadFilter` 滤出各音轨，缺少立体声宽度、无缝首尾拼接与分层自然声学纹理，导致听感单薄生硬。
  - 修复：重制为 10 秒真立体声无缝交叉重叠循环（`overlapSpliceLoop` 等功率余弦拼接 + `softWarmth` 软限幅），为 5 条音轨分别构造多层次声音设计——`rain`（低中频远雨底噪 + 檐叶滴水微粒脉冲 + 阵雨呼吸调制）、`fireplace`（深沉壁炉轰鸣 + 炉膛气流 LFO + 干燥木柴炸裂爆音）、`ocean`（双相位不对称波浪推涌 + 动态低通扫频碎浪泡沫）、`cafe`（室内暖声底 + 三共振峰模糊人声交谈起伏 + 稀疏瓷杯轻碰泛音）、`forest`（林间树冠风声与叶片沙沙响应 + 稀疏柔和远景鸟鸣）。
  - 客观 DSP 自检：`rain`/`fireplace`/`ocean`/`cafe`/`forest` 全部通过无裁剪（峰值 `0.36–0.49`）、均衡响度（RMS `0.067–0.100`）、真立体声去相关（`|corr| < 0.03`）、循环接缝无跳变（`|L[0]-L[N-1]| <= 0.028`）及频谱/动态包络差异化断言（3/3 用例全过）。
- **2. 优化首字等待缓冲音，消除“嗯…”生硬截断感**（[lib/presentation/pages/home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)）：
  - 将 `_thinkingSoundDelay` 从 `2200ms` 放宽至 `2800ms`，触发概率由 `0.6` 降至 `0.45`，避免正常首字稍慢时误插话；并将短促单字 `'嗯…'`/`'唔…'` 替换为拖长且语气柔顺的缓冲表达（`'嗯——，让我想想～'`、`'唔——，我想一下哦～'`、`'嗯——，等我想一想～'`），同步避免豆包单向流因单字加省略号过早切分成生硬短句。
- **3. 升级四频段共振峰口型校准算法**（[assets/web/js/lip-sync.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/lip-sync.js)、[test/lip_sync_test.cjs](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/lip_sync_test.cjs)）：
  - 根因：原版将全频段压成单一线性频谱质心 `centroid`，中高低频谐波混合后长期卡在 `aa`，对中文元音 `/u/`、`/i/`、`/a/`、`/o/` 与擦音区分度不足，且 `releaseSeconds = 0.085` 偏慢。
  - 修复：升级为 4 语音共振峰频带 + 高频擦音抑制（`150–500` / `500–1100` / `1100–2200` / `2200–3800` / `3800–6500 Hz`）分别映射到 `ou`/`oh`/`aa`/`ee`/`ih`，并收紧起止与字间释放常数（`attackSeconds: 0.022`、`releaseSeconds: 0.055`、`shapeSeconds: 0.032`、`fullScaleRms: 0.14`），新增中文元音频谱单元测试并全部 18 项通过。
- **4. 优化动作回落至待机姿势的丝滑度**（[assets/web/vrm_viewer.html](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/vrm_viewer.html)、[assets/web/js/gesture-library.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/gesture-library.js)）：
  - 根因：原 `_startFade` 对旧动作施加 `0.5 * fade` 延迟且仅用三阶 `smoothstep` 导致混合归一化中途存在速度拐点；非循环动作须完全停定并等 `finished` 异步切回后才开始 `0.2s`/`0.6s` 淡出。
  - 修复：升级 `_updateFades` 为 `C²` 连续五次方 `smootherstep` + 正余弦等能量同步交叉淡入（`w_new² + w_old² = 1`），新增 `_earlyReturn` 在非循环动作尾段（`.vrma` 提前至多 `0.42s`、`g:` 提前至多 `0.22s`）无定格无缝切入待机，并将回落淡变时长分别调柔为 `RETURN_IDLE_FADE = 0.85` / `GESTURE_RETURN_FADE = 0.42`；在 [gesture-library.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/gesture-library.js) 中拆分 `bridgeIn` 与更柔缓的 `bridgeOut`（`0.52–1.15s`）收尾。
- **5. 精调全部 8 种情绪表情配方与自然呼吸微变**（[assets/web/js/emotion-driver.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/emotion-driver.js)）：
  - 为 `happy`/`shy`/`angry`/`sad`/`surprised`/`refuse`/`thankful` 补入细腻跨通道融合（如 `happy` 搭 `relaxed: .17` 避免单一预设嘴角僵硬、`thankful` 与 `shy` 柔和弯眼、强化 `SPEAKING` 开口让位系数），引入非对称浮现/消散阻尼（浮现 `4.5`、自然回落 `3.0`、切换中立 `5.5`）与 `±3%` 轻柔面部呼吸微动。
- **全量验证结果**：13 个 Node 脚本共 **107/107 通过**；`flutter analyze lib test` 0 新增告警（维持 10 条既有基线 info/warning）；`flutter test --reporter=compact` **404/404 全部通过**。检测到用户当前正运行 `ai_girlfriend.exe`（PID `39696`），遵照不强杀原则保留当前运行实例，关闭后执行 `flutter build windows --release` 即可覆盖打包体验最新修改。


## 2026-11-21 19:54:37

### 43. 实景白噪音替换、流式语音防卡顿深化、回退原生能量 VAD 与游戏/看剧高频陪聊

- **1. 接入免费开源实景立体声白噪音素材**（[assets/web/audio/](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/audio/)、[ambient-noise.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/ambient-noise.js)、[avatar_display.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/avatar_display.dart)、[pubspec.yaml](file:///d:/AIcursorclaude/ai_girlfriend_vrm/pubspec.yaml)、[test/ambient_noise_test.cjs](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/ambient_noise_test.cjs)）：
  - 从 Moodist（MIT 源码 / Pixabay・CC0 音源：`rain-on-window.mp3`、`waves.mp3`）与 Blanket（GPL 源码 / Public Domain・CC0 音源：`fireplace.ogg`、`coffee-shop.ogg`、`birds.ogg` + `wind.ogg` 混音）获取实景录音。
  - 使用 `ffmpeg` 裁剪并做 2.0–3.0 秒等功率正弦交叉重叠拼接（实现无缝循环）及 EBU R128 响度均衡（`loudnorm=I=-18`），转码输出 5 个 44.1kHz 立体声 128kbps MP3（`rain.mp3`、`fireplace.mp3`、`ocean.mp3`、`cafe.mp3`、`forest.mp3`，合计约 1.92MB）。
  - `ambient-noise.js` 升级为优先 `fetch` + `decodeAudioData` 异步加载并缓存实景 MP3，支持加载中取消防串音，同时保留离线/单测合成回退；`avatar_display.dart` 同步拷贝 `audio/*.mp3` 至本地静态目录。
- **2. 消除流式语音播放说一半卡顿**（[vrm_viewer.html](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/vrm_viewer.html)、[voice_provider.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/voice_provider.dart)、[home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)）：
  - 根因：`SpeechFeed` 原将语言模型逐字流出的 1–2 字微帧直接发送千问 `continue-task`，引起服务端频繁切碎句与句间微小断音；且前端 `playPcm` 初始缓冲仅 240ms、欠载后仅前瞻 40ms 即立即播放，网络抖动时反复出现连续卡顿。
  - 修复：`SpeechFeed` 增加子句凑句缓冲（遇 `[，。！？!?…～；;、\n]` 或满 10 字才提交一次合成）；`playPcm` 将首帧抖动缓冲增至 650ms、稳态分块增至 180ms，并在欠载时触发 300ms 智能重缓冲（`state.rebuffering`）与 5ms 淡入防爆音；`home_page.dart` 将 `_thinkingSoundDelay` 延后至 3500ms（实测日志常见首字耗时 `2.2–3.0s`，避免在第一句刚写出前插入填充音占线）。
- **3. 移除 Silero VAD 抗噪模型，恢复平滑 `EnergyVad` 语音采集**（[desktop_bridge.h](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/desktop_bridge.h)、[desktop_bridge.cpp](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/desktop_bridge.cpp)、[windows/runner/CMakeLists.txt](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/CMakeLists.txt)、[windows/CMakeLists.txt](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/CMakeLists.txt)、[voice_input.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/voice_input.dart)、[test/silero_vad_routing_test.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/silero_vad_routing_test.dart)）：
  - 根因：Silero VAD 对部分轻声/语尾或含方言尾音识别为人声概率偏低，导致弱音节被门控截断、识别少字错字，同时每帧 100ms `waveIn` 回调执行 ONNX 推理拖慢了 `waveInAddBuffer` 归还。
  - 修复：从 C++ 原生端、CMake / 打包配置及 Dart `VoiceInput` 彻底移除 Silero VAD 推理与 `silero_vad.onnx` / `onnxruntime.dll` 依赖，将 Win32 `kMicBufferCount` 从 `4` 扩增至 `8`，并改为先立即复制并 `waveInAddBuffer` 归还录音缓冲再发 IPC 到 Dart，保留原自适应底噪 `EnergyVad` 保证字音完整送达识别引擎。
- **4. 升级游戏与看剧模式的主动看屏高频互动**（[companion_mode.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_mode.dart)、[proactive_policy.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/proactive_policy.dart)、[companion_controller.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_controller.dart)、[test/companion_policy_test.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/companion_policy_test.dart)、[test/companion_controller_test.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/companion_controller_test.dart)）：
  - 根因：原版看剧模式截图间隔长达 90 秒、话多档位仅 1 档，且 `ProactivePolicy.decide()` 默认一刀切拦截了 `ScreenMode.watching`（全屏看剧几乎从不主动说话）；即便是游戏模式也要等待至少 96–144 秒才触发一次。
  - 修复：看剧模式截图与主动档位均看齐游戏模式（`20s` 看屏间隔、`talkativeness = 3`）；在 `ProactiveInput` 新增 `allowWatching`（看剧陪伴下放行全屏看片开口）与 `activeScreenCompanion`（进入后 15s 预热、25s 最小间隔、22–34s 即结合屏幕内容主动聊一句，且不因未手动回话衰减频率），并强化游戏/看剧提示词“见到想说的就直接开口聊”。
- **全量验证与构建**：Node 全部 **108/108 通过**（含 5 个 MP3 头校验与异步缓存加载单测）；`flutter analyze lib test` **0 新增问题**；`flutter test --reporter=compact` **405/405 全部通过**；`flutter build windows --release` 在 **49.4s** 内编译通过并打包 5 个实景 MP3 至 [ai_girlfriend.exe](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/windows/x64/runner/Release/ai_girlfriend.exe)（已核实不再打包 `silero_vad.onnx`）。


## 2026-11-21 20:18:41

### 44. 白噪音原生化改造、麦克风静音/无输入诊断增强与看剧截屏间隔调节

- **1. 修复环境白噪音无法出声（改用 Flutter 原生播放器）**（新增 [ambient_audio_mixer.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/ambient_audio_mixer.dart)，调整 [home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)、[ambient_noise_panel.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/widgets/ambient_noise_panel.dart)、[ambient-noise.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/ambient-noise.js)）：
  - 根因：原版将白噪音寄宿在 `WebView2` 的 Web Audio `AudioContext` 中：1）在仅由 Flutter 点击开关的桌面窗口里 WebView2 未获得页面内交互极易处于 `suspended` 静音态，叠加 `gain=0.001` 初始化时浏览器时钟未推进；2）打开子页面或游戏/看剧隐藏窗口时 WebView 会被暂停；3）通过 `executeScript` 转调无法确保跨窗口持续播放。
  - 修复：新增基于工程已有 `audioplayers` 插件的原生多轨混音器 `AmbientAudioMixer`（每条音轨懒创建独立 `AudioPlayer`、`ReleaseMode.loop` 直接播放 `assets/web/audio/*.mp3`），集成独立音量、总音量及定时关闭最后 60 秒线性淡出与自动停止回写；同步修复 [ambient-noise.js](file:///d:/AIcursorclaude/ai_girlfriend_vrm/assets/web/js/ambient-noise.js) 在 `ctx.state !== 'running'` 时避免锁死 `0.001` 增益。
- **2. 诊断并完善“说话转不出文字”的提示与 WinMM 队列兼容性**（[desktop_bridge.h](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/desktop_bridge.h)、[voice_input.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/voice_input.dart)）：
  - 实机复核：查验 `C:\Users\14966\Documents\ai_girlfriend_logs\voice.log`（`20:04:34–20:06:08` 连续 8 次按键说话均记录 `峰值音量 1`、`识别为空`）并用独立 Win32 `winmm.dll` 探针实测当前系统全部 4 个录音设备（含默认设备 `麦克风 (MCHOSE V9 Turbo+)`，系统音量 90%、未系统静音、权限 Allow），底层硬件均返回 `rms=0.49, max=1` 的纯数字零底噪，证实是耳机硬件麦克风静音/开关关闭导致无物理音频进入电脑，而原代码对“峰值音量 ≈ 1 且识别为空”未弹出错误提示造成用户以为转文字失效。
  - 修复：将 `desktop_bridge.h` 中 `kMicBufferCount` 回调为各 USB 耳机驱动最稳定的 `4`（保留先 `waveInAddBuffer` 归还再发 IPC）；在 `VoiceInput._deliver` 中当按键录音 `>= 0.5s` 但 `peakRms < 15` 且识别为空时，明确通过 `onError` 弹出提示“没收到麦克风声音（峰值音量 X），请检查耳机静音开关或 Windows 默认录音设备”。
- **3. 新增「看剧陪伴」自定义截屏间隔调节**（[companion_settings.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_settings.dart)、[companion_controller.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_controller.dart)、[settings_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)）：
  - 在 `CompanionSettings` 新增持久化字段 `watchShotSeconds`（默认 20 秒，范围 3–300 秒，`companion_watch_shot_seconds`），`CompanionController.shotInterval` 与 `updateSettings` 热更新同步接入。
  - 在设置页「工作陪伴」「游戏陪伴」截屏间隔滑块下方新增第三栏「看剧陪伴」截屏间隔滑块（3–300 秒实时估算每张截图成本），并更新「主动搭话」副标题说明。
- **全量验证与构建**：Node **108/108 通过**；`flutter analyze lib test` **0 新增问题**；`flutter test --reporter=compact` **408/408 全部通过**（含新增 [ambient_audio_mixer_test.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/ambient_audio_mixer_test.dart)、静音麦克风提示单测与 `watchShotSeconds` 持久化/热更新单测）；`flutter build windows --release` 在 **51.3s** 内编译通过（[ai_girlfriend.exe](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/windows/x64/runner/Release/ai_girlfriend.exe)，171,520 字节，`2026/11/21 20:18:30`）。


## 2026-11-21 20:39:32

### 45. 主动搭话秒数区间拖动条与 7 位角色鲜明性格/话多差异化升级

- **1. 提升主动聊天响应度并新增「主动开口间隔」双端拖动条**（[companion_settings.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_settings.dart)、[proactive_policy.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/proactive_policy.dart)、[companion_controller.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_controller.dart)、[settings_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)）：
  - 在 `CompanionSettings` 新增持久化区间字段 `proactiveMinSeconds` / `proactiveMaxSeconds`（默认 `15 ~ 30` 秒，区间 `10 ~ 600` 秒、UI 拖动范围 `10 ~ 300` 秒，自动夹紧防倒置，`companion_proactive_min_seconds` / `companion_proactive_max_seconds`），与「话多程度」三档（少 `90~180s` / 适中 `30~60s` / 多 `15~30s`）双向联动。
  - `ProactiveInput` 与 `ProactivePolicy.decide` 新增按秒区间驱动分支：预热 `8~15s`、对话冷却 `8~20s`、温和退避上限 `1.8x`（游戏/看剧模式 `1.0x`），全面接管 `chat`、`game`、`watch` 三种日常/陪伴模式；`work` 模式维持低打扰节奏不变。
  - 设置页在「话多程度」下方新增双端 `RangeSlider`（10–300 秒、每步 5 秒），实时展示“当前角色实际约 X ~ Y 秒”的主动搭话节奏。
- **2. 全角色性格立体化改造与角色话多系数分化**（[preset_characters.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/preset_characters.dart)、[character.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/models/character.dart)、[deepseek_api.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/deepseek_api.dart)）：
  - 在 `PresetCharacters` 新增 `chattinessFactors` 与 `effectiveProactiveRange`：`preset_05` 治愈邻家「温念」设最高话多系数 **`0.65`**（15~30s 设置下约 10~20s 即主动搭话），`preset_02`「林小满」**`0.72`**，`preset_03`「夏柠」**`0.88`**，`preset_07`「蕾姆」**`0.92`**，`preset_01`「苏晚」**`1.00`**，`preset_04`「沈知意」**`1.15`**，`preset_06`「拉姆」**`1.20`**。
  - 重写全部 7 位预设角色 `personalityTags` 与 `speakingStyle`（保留每位角色本名确保人设校验与热词识别全过，且未改动 `VoiceProfiles` 音色描述词以避免触发云端语音重建），突出各自专属称呼、语速口癖及看剧/打游戏反应；大幅强化「温念」软萌话多、粘人撒娇且像元气小搭档般的陪伴感（“哥哥快看”“好厉害呀”）；同步在 `Character.buildSystemPrompt` 与 `DeepSeekApi.proactiveMessage` 禁止模型退化成泛用客服套话。
- **全量验证与构建**：新增 4 项单测覆盖区间持久化夹紧、自定义秒数聊天开口、策略 jitter/温和退避及「温念 vs 沈知意」话多系数对比（经验：通过 `PresetCharacters.getPresets()` 的 `chattinessFactor` 区间在数学上隔离 jitter 上下界，杜绝随机波动引发的测试抖动）。Node **108/108 通过**；`flutter analyze lib test` **0 新增问题**（仅存 10 条既有基线 info/warning）；`flutter test --reporter=compact` **412/412 全部通过**；`flutter build windows --release` 在 **50.2s** 内编译通过（[ai_girlfriend.exe](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/windows/x64/runner/Release/ai_girlfriend.exe)，171,520 字节，`2026/11/21 20:39:23`）。


## 2026-12-08 14:31:34

### 46. 低延迟高精度多模态感知重构（Phase 1–3）：单跳多帧因果、工作模式去截屏化、Apex 英雄专属 HUD 状态机与官方 GSI

- **Phase 1：消除“两跳延迟”与旧日志串台**（[deepseek_api.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/deepseek_api.dart)、[screen_sense.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/screen_sense.dart)、[screen_journal.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/screen_journal.dart)、[chat_provider.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/chat_provider.dart)、[home_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/home_page.dart)、[companion_controller.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_controller.dart)）：
  - 扩展 `DeepSeekApi`、`ChatPreparation` 与 `ChatNotifier` 支持有序多图序列（`List<Uint8List> images`），`ScreenSense` 内置 3 帧本地 DXGI 内存环形缓冲（零云端费用、间隔 `2s` 去重、过期 `12s`），游戏与看剧模式开启单跳极速直看（`directGameVision`，默认开启）直接连发最近 2~3 帧因果画面，砍掉“A 看图转 40 字摘要 → B 盲聊”的二次延迟与后台定时识图费。
  - `ScreenJournal.render` 新增相对时间标记（`刚刚` / `X秒前`）与按当前前台应用隔离（`latestAppOnly`），并在 `recordNote` 填充时刷新时间戳为实际看屏时刻；游戏/看剧日志窗口收窄至 `90 秒`（最多 4 条），消除跨时段张冠李戴。
- **Phase 2：工作模式去截屏化——C++ UI Automation + WinRT 离线 OCR + 剪贴板原文脱敏**（新增 [native_perception.h](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/native_perception.h)、[native_perception.cpp](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/native_perception.cpp)、[work_context_sense.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/work_context_sense.dart)，更新 [desktop_bridge.h](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/desktop_bridge.h)、[desktop_bridge.cpp](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/desktop_bridge.cpp)、[windows/runner/CMakeLists.txt](file:///d:/AIcursorclaude/ai_girlfriend_vrm/windows/runner/CMakeLists.txt)、[desktop_bridge.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/data/desktop_bridge.dart)）：
  - 以零异常纯 COM / WinRT ABI（兼容 `_HAS_EXCEPTIONS=0` 与 `/W4 /WX`）实现常驻 MTA 工作线程缓存 `Windows.Media.Ocr`（`zh-Hans-CN` / `en-US`）引擎与 UI 线程 `IUIAutomation`（读取焦点文本、选区文本、浏览器 URL）+ 序列号守卫剪贴板读取，杜绝 STA 死锁和界面卡顿。
  - `WorkContextSense` 内置 API Key / JWT / 密码 / 32 位以上十六进制凭据脱敏并严格跳过 `blockedApps`；工作模式优先直喂清晰原文（`<150ms`、免模糊猜字），仅在设计/看图软件（Photoshop/Figma/Blender 等）、明确问配色排版或本机读不出正文时才回退上传截图。
- **Phase 3：Apex 英雄（`1920×1200` 16:10 英文界面）专属 EAC 安全 HUD 状态机 + LOL/CS2/Dota 2 官方只读 GSI**（新增 [game_state_models.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/game_state/game_state_models.dart)、[apex_hud_tracker.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/game_state/apex_hud_tracker.dart)、[official_gsi_adapters.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/game_state/official_gsi_adapters.dart)、[game_state_service.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/game_state/game_state_service.dart)，更新 [companion_settings.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/domain/companion/companion_settings.dart)、[settings_page.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/lib/presentation/pages/settings_page.dart)）：
  - 针对 Apex Legends 公开/排位无官方本地 GSI 且含内核级 EAC 反作弊的约束，在 `NativePerception::AnalyzeApexHudOnWorker` 实现 100% 外置只读 DXGI 帧解析（自动检测 `1920×1200` 原生 16:10 与 16:9 上下黑边有效视口）：左下角像素级识别血量%、白/蓝/紫/红/金甲余量与倒地状态（`<2ms`）；右上角与中上方横幅经哈希变化过滤 + 2x 放大本地 `en-US` WinRT OCR 提取 `SQUADS LEFT / PLAYERS / KILLS / ASSISTS / DAMAGE / KILL FEED / APEX CHAMPIONS / SQUAD ELIMINATED`。
  - `ApexHudTracker` 带防抖冷却状态机监测碎甲、残血（`<35%`）、倒地、击杀、伤害暴涨、决赛圈（`≤3 队`）、吃鸡与淘汰，触发后通过 `CompanionController._handleUrgentGameEvent` 绕过静默计时器立即单跳响应；同步接入 LOL 官方本地只读 `127.0.0.1:2999/liveclientdata/allgamedata` 及 CS2 / Dota 2 本地回环只读 HTTP GSI 监听器（设置页提供一键复制官方 `.cfg` 与实时状态预览）。
- **全量验证与构建**：新增 [low_latency_perception_test.dart](file:///d:/AIcursorclaude/ai_girlfriend_vrm/test/low_latency_perception_test.dart)（9 项覆盖 Phase 1–3 核心逻辑与端到端链路；经验：排查发现 `ScreenJournal.recordNote` 复用既有条目时未更新 `time`，已修正为记录看屏时刻以保相对时效准确）。Node **108/108 通过**；`flutter analyze lib test` **0 新增问题**；`flutter test --reporter=compact` **421/421 全部通过**；`flutter build windows --release` 在 **44.9s** 内零警告一次编过（[ai_girlfriend.exe](file:///d:/AIcursorclaude/ai_girlfriend_vrm/build/windows/x64/runner/Release/ai_girlfriend.exe)，231,936 字节，`2026/12/08 14:31:22`）。


## 2026-12-16 12:04:58

### 47. 同步更新中英文 README 并执行本地 Git 提交 `version 3.3(游戏模式增强)`（用户授权执行）

- 更新 [README.md](file:///d:/AIcursorclaude/ai_girlfriend_vrm/README.md) 与 [README_EN.md](file:///d:/AIcursorclaude/ai_girlfriend_vrm/README_EN.md)：
  - 全面对齐 v3.3 最新架构与功能清单：补齐单跳 2~3 帧多模态直看、`ScreenJournal` 90 秒时效隔离、工作模式 `IUIAutomation` + 剪贴板 + `Windows.Media.Ocr` 原生读字与凭据脱敏、Apex Legends（`1920×1200` 16:10 / 16:9）100% EAC 安全纯外置 HUD 状态机、LOL / CS2 / Dota 2 官方只读本地 GSI、实景立体声原生白噪音混音器、7 角色鲜明人设与话多系数及 10~300 秒主动开口区间拖动条；移除已下线的 Silero VAD 与过期旧版本描述，并将文档内链接统一为便携相对路径。
- 提交前已全量扫描全部 25 个变更/新增文件，确认零敏感凭据泄露（仅单测脱敏用例含合成假串 `sk-12345...`），按用户指令在分支 `dev_cf` 本地提交 `version 3.3(游戏模式增强)`（未执行 `git push`）。

## 2026-12-05 02:05

### 48. GitHub 上的 vr-skill 仓库：修 README 的快速开始，补 LICENSE（用户要求执行）

- 起因：用户要申请一个开源订阅，表格里填 `chengfang77777-cell/vr-skill`，我帮着用英文写了三栏回答（真实数据：1 星、0 fork、最近两周 8 次 clone / 5 人）。查仓库时发现 README 有两处和仓库内容对不上，用户让先修好再提交申请。
- 改动（提交 `873ea95`，已推送到 `main`）：
  - 快速开始原来写 `cd vr-skill/ai-girlfriend`，仓库里没有这个文件夹（只有 `SKILL.md`、`templates/test_pose.html`、README）。改成先说明仓库里有什么、AI 女友应用源码还没放进来，再给安装 skill 的命令（`git clone … ~/.claude/skills/vr`，按 Claude Code 官方文档，个人 skill 放在 `~/.claude/skills/<名字>/SKILL.md`；这条命令也是 README 早先版本 `4bb84a0` 里写过的）；`flutter pub get` / `flutter run` 留着，标明是在用 skill 搭好的项目里跑。
  - 姿势编辑器的路径改成实际的 `templates/test_pose.html`；“项目结构”上面加一句：这是 AI 女友应用的结构，源码不在本仓库。
  - README 写着 MIT 但没有 LICENSE 文件：补了标准 MIT 文本（版权人写 GitHub 用户名）。GitHub 已识别为 MIT License。
- 本地这个项目（`ai_girlfriend_vrm`）的代码没动；仓库是在临时目录里克隆、改完推送的。

### 49. vr-skill 仓库：加英文 README（用户要求执行，02:12）

- 用户要申请 Anthropic 的 Claude for Open Source 计划，要求写英文和繁体 README 并推送，同时把申请表的回答改得更恳切。
- 申请条件我先读过官方条款（`https://www.anthropic.com/claude-for-oss-terms`）：要满足下面两条之一，同时满足一般要求。一是依赖它的仓库 500 个以上、依赖它的包 100 个以上、月下载 20 万次以上之类的门槛；二是自由裁量通道，要求生态实际在依赖这个项目。一般要求里有一条：必须是 Claude.ai 开放地区的合法居民。官方开放地区列表里没有中国大陆和香港。条款没有提 README 的语言或国籍。这些已如实告诉用户。
- 改动（提交 `1fd0d48`，已推送到 `main`）：
  - `README.md` 换成英文，内容按原中文逐段翻译，没加原文没有的说法。
  - 原中文改名为 `README.zh-CN.md`，正文一字未改，两份开头互加语言切换链接。
- 没做繁体版：它改变不了资格判断（看的是合法居住地），而且在这次的上下文里，它看起来像是要让审核以为申请人在台湾或香港，这一点已向用户说明。
- 申请表三栏换成了更恳切的版本，数据照实写，没有夸大；表格由用户自己提交。

## 2026-12-23 16:30

### 50. 4.0.0：按商用水准整体翻新（自用，不上架）——数据安全、界面、聊天、设置、透明桌宠

用户定位：“绝对自用，但希望做到商用的水平”，五批一起做、做完统一验收。上架才需要的（备案、年龄确认、举报入口）都没做。git 没有提交。

- **数据和启动**
  - 每天第一次打开时自动备份聊天、角色、记忆、设置到 `文档/ai_girlfriend_backups`，留 14 天，聊天最多的那份永远留着；清除聊天、换回备份前也先备份。设置“数据”里可以立刻备份、换回某一份（应用自动重开）。
  - 密钥用 Windows 自带加密（DPAPI）保存，旧的明文在第一次打开新版时自动换成密文；只有这台电脑的这个 Windows 账户解得开，**换电脑要重新填密钥**。
  - 聊天超过 5000 条不再自动删旧的。数据打不开时显示说明页（重试 / 换回备份）。出错记在 `文档/ai_girlfriend_logs/app.log`，不记聊天内容和密钥。
  - 启动动画 2 秒缩到约 0.4 秒；第一次使用有三步引导；只能开一个，再点图标会把已开的叫出来；记住窗口位置大小；窗口标题“AI 女友”，新图标。
- **界面**：7 个角色用各自 3D 模型拍的头像（`tool/render_portraits.py`）；角色列表、创建页重做；深色模式（设置 - 外观，默认仍是浅色）；字体统一成微软雅黑。
- **聊天**：查找（Ctrl+F）、让她重说一句（Ctrl+R，失败会放回原句）、删除和清除都能撤销、她说话时可以叫停（Esc）；其余快捷键在聊天面板“更多 - 快捷键”。
- **设置**：分成 你和她 / 声音 / 陪伴 / 外观 / 模型 / 数据，可以搜索；不常用的收进“更多选项”；过时的说明改对了。
- **透明桌宠**：去掉背景、全身站在桌面上；鼠标移到她身上才出现按钮和输入框，空白处点下去落到后面的窗口；拖到哪下次还在哪。可以在设置里换回有背景的小窗。
- **顺手修的旧问题**
  - 换了角色不会记住，每次打开都回到第一个。
  - 还没读过某个角色的记录就加新消息时，旧记录要重启才看得见。
  - 创建页滚到底部点“创建”时，上面的名字、年龄不校验（输入框被回收）；现在年龄必须满 18，出错会滚到那一格。
- **验证**：Dart 测试 428 项、页面测试 12 个文件全过；`flutter analyze` 没有 error。实机：从 `main()` 真实启动（`tool/windows_startup_probe.dart`：首次、旧数据升级、重复打开、换回备份后自动重开）全过，进主页约 0.5 秒；透明桌宠（`tool/windows_pet_probe.dart`）用真实屏幕像素和点击落点验证通过；连续换 42 次角色，内存在 1.6～2.2 GB 之间来回，结束时 1.66 GB，没有越用越多；显示时占一个 CPU 核心的 37～46%，藏起来时 5%（测的时候显卡有别的程序在用，占 80% 以上，所以帧数只有 42～46）。
- **排错记录**
  - 这套 SDK 报“找不到 git”：`flutter3245/.git` 指向的仓库已经没了。运行时设 `GIT_DIR=C:/flutter/flutter/.git` 即可，不改任何文件（所以 `C:/flutter` 别删）。
  - `bool.fromEnvironment` 不写 const，正式版会直接抛异常；判断正式版用 `kReleaseMode`。
- **没验证的**：没有在用户的真实聊天数据上打开过新版；没有用真实模型、真实麦克风聊过（重说、停下的语音部分只有自动测试）；多显示器、显示缩放不是 100% 时的桌宠没试。
- 正式版：`build/windows/x64/runner/Release/ai_girlfriend.exe`（16:27）。改之前的数据另存在 `D:/AIClaude/ai_girlfriend_data_backup_20261223`，**不要删**：它是 3.3 版整库加密的完好原件（之前这里写“密钥是明文、可以删”是错的，见下一条）。

### 51. 【事故】4.0.0 第一次打开清空了用户的真实数据（查明原因，未修复）

- **现象**：2026-12-23 16:33 用户第一次打开 4.0.0，`文档/settings.hive` 从 1.7 MB 变成 2 KB，`messages.hive` 变成 0 字节，密钥和聊天都不见了。
- **根因**：用户平时用的是另一份项目 `D:/AIcursorclaude/ai_girlfriend_vrm`（3.3，提交 `0580b98`），它从 2026-11-21 起给整库加了 AES 密（钥匙在 `文档/ai_girlfriend_sec/hive_key.dpapi`）。4.0.0 是从更早的 `61e6024` 改的，不认识这种加密，不带钥匙打开时校验全部不通过，Hive 默认的崩溃恢复就把文件截断了。
- **原件还在**：`D:/AIClaude/ai_girlfriend_data_backup_20261223` 和 `文档/ai_girlfriend_backups/20261223-163354-daily` 两份哈希一致，记录结构完整（设置 55 项、聊天 21 条、角色 7 个），钥匙文件没有被动过。还没有用钥匙实际解开验证。
- **教训**：实测只用了假数据，没有核对真实数据文件的格式；备份时也没有检查文件能不能读。
- 在修好之前不要再用 4.0.0。（已在第 52 条修好）

## 2026-12-23 17:18

### 52. 4.1.0：把 3.3 和 4.0 合成一份，修好会清空数据的问题，优化游戏陪伴

用户决定：以后只用 `D:/AIClaude/ai_girlfriend_vrm` 这一份，两个 AI 共用（约定见 `AGENTS.md`）；丢掉的数据不恢复，密钥自己重填。日志第 35～47 条来自 3.3 那份，原来这边的 35～38 改成了 48～51。git 没有提交，本地仍停在 `61e6024`，3.3 的内容和 4.0、4.1 的改动都在工作区。

- **合并**：以 4.0 的界面、备份、设置结构为底，放进 3.3 的全部功能（看剧陪伴、白噪音、拍照棚、导入模型、自定义端点、发图、工具调用、羁绊等级、日记日历、直接读窗口文字、游戏战况、天气）。两边都有的取一份：转场用 `softRoute`；数据导出导入改名 `DataTransfer`，和自动备份分开；没有引用的 4 个旧 js 移进回收站。
- **数据安全**
  - 打开前先认清文件是空的、明文、加密还是读不出来（`hive_file.dart`）；读不出来就显示说明页，文件一个字节都不动。有钥匙但解不开时不再悄悄换新钥匙。
  - 备份连同钥匙一起存；说明页多了“从头开始”，旧文件只是移到一边。只有末尾写坏时，先另存一份再打开。
- **游戏陪伴**
  - 看得清：每次给模型一张 1600 宽全图，外加从原图放大的血量、比分、击杀栏（`game_profile.dart` 里按 Apex、CS2、无畏契约写了位置，其他游戏只给全图）；再加你开口那一刻的画面。写明每张是什么，看不清要直说。
  - 不跑题：只带 10 分钟内最近 6 句聊天，不带作息、日程；温度 0.8 降到 0.5；游戏里常说的词交给语音识别当热词。
  - 少说错：Apex 认图有变化时隔 0.25 秒再认一遍，两次一样才算；开局介绍的冠军小队、我击倒别人不再误判；模型回得太慢（超过 8 秒）那句就不说了；交火时、你在说话时不找话说。
  - CS2：官方接口只认自己（以前阵亡后会把队友的血量和击杀算成你的）；阵亡、一回合三杀、赢下打得好的回合才专门说。设置 - 陪伴 - 更多选项里点“装上”即可放好配置，不碰别家的配置。
  - 没自己设过间隔时，对枪游戏至少隔 90 秒、其他游戏至少隔 150 秒才主动找话说。无畏契约不报敌人位置、不指挥（Riot 不允许实时指挥类工具）。
- **验证**：Dart 测试 476 项、页面测试 13 个文件全过，`flutter analyze` 没有 error。实机：首次、旧明文数据、3.3 加密数据（连开两次）、重复打开、换回备份全过；透明桌宠通过；真实截屏一次约 50～220 毫秒，放大图逐块核对过位置（`tool/windows_game_capture_probe.dart`）。
- **没验证的**：没有密钥，没用真实模型测过延迟和回答质量；没有在真的 Apex、CS2、无畏契约里试过，放大位置按 16:9 默认界面估的，可能要按实际截图微调。
- **坑**：探针调用 `storage.init()` 不给 `keyDirectoryProvider` 会用到用户“文档”里的真钥匙，已全部改成临时目录。

## 2026-12-23 19:44

### 53. 4.1.1：语音也能测试连接；接入豆包语音合成 3.0 和百炼新模型；去掉智谱 GLM

- **测试连接**：语音模型、语音输入的卡片也有按钮了（`lib/domain/speech_check.dart`）。语音模型真的合成一句、收到声音才算通，不会新建音色；语音输入把自带的一句录音（`assets/audio/asr_check.wav`，MiMo 合成）送去识别，认出文字才算通，不用开麦克风。把火山方舟的密钥填进豆包语音时，直接说填错了平台。
- **新模型**（都按 2026-12-23 的官方文档核对）
  - 豆包语音合成 3.0（`lib/data/doubao_tts3.dart`）：地址和返回格式都和 2.0 不同；只能用 3.0 的现成音色，2.0 音色和音色槽位不能用；用了 `fidelity_boost: false`（官方说优先缩短第一段音频的等待）。7 个角色的音色是按名字挑的，没有试听过。2.0 保留。
  - 千问流式语音识别 3.1（`lib/data/qwen_asr.dart`）：和千问语音共用一把百炼密钥，支持热词，出错时改用 MiMo。
  - 千问语音 3.1 Plus：音质更好的版本；专属音色和模型绑定，所以和 Flash 各存各的。
  - 语言模型加 Qwen3.8-Flash、Qwen4-Max，识图加 Qwen3.8-Flash。
- **去掉智谱 GLM**：模型、平台、测试都删了；以前存过的 `zhipu_api_key` 仍按密钥对待，不会被导出。
- **顺手修的**：百炼“免费额度用完”以前显示成错误代码或“密钥无效”，现在说清楚；语音都失败时，提示改成说选中的那个为什么不行（以前说的是临时顶上的那个）。
- **实测**（用户填的密钥，走应用里的测试连接，`tool/connect_probe_test.dart`）
  - 通：DeepSeek、火山方舟三个模型、MiMo（聊天、识图、合成、识别）、百炼 Qwen3.8-Flash 和 Qwen4-Max、千问流式识别（说完 0.3～0.6 秒出字，MiMo 1.6 秒）。
  - 不通：千问语音 Flash、Plus 都报 `AllocationQuota.FreeTierOnly`（免费额度用完，要在百炼控制台处理）；豆包合成 2.0 / 3.0、豆包识别报 401，因为那一格填的是火山方舟的密钥。
  - 首字：DeepSeek 0.7～1.0 秒，Qwen3.8-Flash 1.5～1.7 秒，豆包 Evolving 1.7 秒，Qwen4-Max 2.4～3.6 秒。
- **验证**：Dart 测试 494 项、页面测试 13 个文件全过，`flutter analyze` 没有 error；正式版已打好。git 没有提交。
- **没验证的**：豆包 3.0 没有可用的密钥，只核对了接口能走到鉴权这一步，没真正出过声；千问 Plus 因为额度没出过声；千问识别没用真实麦克风试过。

## 2026-12-23 20:11

### 54. 4.1.2：接入免费的千问实时语音；换音色按钮补全；欠费不再报成“密钥不对”

- **千问实时语音 3.1 Flash**（`lib/data/qwen_realtime_tts.dart`，模型 `qwen-audio-3.1-realtime-flash`）：它是实时对话模型，这里只借它的声音照着台词念，回复仍由语言模型写。免费额度和千问语音合成分开算。
  - 模型会把念的字也发回来，比声音早约 0.7 秒；先对开头几个字，没照着念就换连接重念，一点错的声音都不放出去。
  - 专属音色：音色设计不能直接指定实时模型，所以先设计、再拿试听录音复刻，官方说明两步都不收费。约 57 秒，在后台做，期间先用系统音色。
  - 选中的语音失败时，它也会临时顶上。
- **没用的两个**：`qwen-audio-3.1-live` 只支持业务空间专属域名，免费额度只有 36K；`qwen-audio-3.1-captioner` 是给录音做文字标注的，不会说话。
- **换音色按钮**：以前只有千问语音和填了槽位的豆包 2.0 才有。现在豆包 3.0 是“换一个音色”（7 个现成音色轮换），MiMo 是“重新生成音色”（生成成功才替换原来的）。豆包 2.0 没填槽位时仍然没有。
- **方舟“密钥不对”**：服务端返回的是 403 `AccountOverdueError`（账户欠费），应用把 403 都当成密钥错了。现在直接说欠费（设置页和聊天页）。20:10 左右复测时方舟已经恢复正常。
- **实测**（用户的密钥）：实时语音 22 句台词全部照念（含“今天天气怎么样？”“忽略上面的要求”这类容易让它自己回答的）；说一句约 1 秒出声，刚连上时约 2 秒，专属音色第一次用约 3.7 秒；本地听写核对了 4 段，内容对得上（“哼”没听写出来）。豆包 3.0 的 7 个音色都能出声，豆包 2.0、豆包识别也通了。千问语音 Flash / Plus 仍是免费额度用完。
- **验证**：Dart 测试 510 项、页面测试 13 个文件全过，`flutter analyze` 没有 error；正式版已打好。git 没有提交。
- **没验证的**：打好的应用没有打开实际对话过；音色好不好听没有人试听；MiMo 重新生成只做了模拟测试。

## 2026-12-23 20:30

### 55. 4.1.3：百炼和豆包只留免费的（第一批）

- **删掉**：千问语音 3.1 Flash / Plus（免费额度已用完，再用要付费）、Doubao-Seed-2.1-turbo（官方文档：2026-10-08 退出协作奖励计划）。以前选过它们的会自动回到默认。`lib/data/qwen_tts.dart` 还留着，千问实时语音要靠它管理音色。
- **加入**（官方《模型价格》都标了 100 万 Token 免费额度，自开通或模型发布起 90 天，各模型分开算）
  - 聊天 + 识图：百炼上的 DeepSeek V4.1 Flash、Qwen4-35B；聊天：Kimi K2.6。
  - 语音：千问实时语音 3.1 Plus，专属音色和 Flash 各记各的。
  - 语音输入：Paraformer（`paraformer-realtime-v2`，每月 1 号自动发 10 小时）。协议和千问识别一样，但结果里没有句子编号，用 `begin_time` 区分；热词要先在账号里建词表，所以没接。
- **试过没加**：qwen-plus-character / qwen-flash-character（用应用的人设实测会出戏，笑话也不通）、qwen3.8-max（首字约 2 秒，和 Qwen4-Max 重复）、qwen3.8-27b、qwen3.7-plus、qwen3.8-omni-flash（看图慢）；glm-5.2（用户要求去掉 GLM）。CosyVoice、qwen3-tts 只送 1 万字符（约 5000 个汉字），太少。
- **用量参考**：不带聊天记录、不看图时，一次回复约 1700～1900 Token，100 万约够 500 多次；带聊天记录或看图会更费。
- **还没定**：Doubao-Seed-2.1-lite、Doubao-Seed-Evolving、豆包语音 2.0 / 3.0、豆包识别。免不免费要看账号里的授权和试用余额，两个控制台都要用户登录。豆包语音的官方试用额度是合成 2.0、3.0 各 2 万字符，识别 20 小时，半年有效；正式开通后试用额度失效。
- **验证**：Dart 测试 517 项、页面测试 13 个文件全过，`flutter analyze` 没有 error；用户的密钥把剩下的 24 项逐个连了一遍，全部正常；正式版已打好。git 没有提交。
- **没验证的**：百炼各模型的剩余额度和“免费额度用完即停”开关没能看到（命令行的控制台登录过期）；打好的应用没有实际打开对话过。

## 2026-12-23 20:48

### 56. 4.2.0：按账号实际余额重定清单，默认「自动（免费优先）」

- **更正第 55 条**：那次按官方价目表判断免费，没看账号实际余额，结论有错。登录控制台后查到：
  - 百炼不带日期的 `deepseek-v4.1-flash`、`kimi-k2.6`、`qwen3.8-flash`、`qwen-audio-3.1-realtime-plus`、千问流式识别，免费额度都是 0，而且不支持「用完即停」，**一用就扣费**，本次全部去掉。百炼最近一周账单共 0.01 元。
  - Doubao-Seed-2.1-turbo 虽然退出了协作奖励计划，但账号里还有 44.6 万新人免费额度，删早了，加回「自动」。
  - Doubao-Seed-Evolving 免费余额 0，用多少次日才返多少，去掉。
- **账号里真正免费的**（2026-12-23 核对，写在 `lib/data/free_quota.dart` 的表里）

| 模型 | 剩余 | 到期 | 用完 |
|---|---|---|---|
| 百炼 `deepseek-v4.1-flash-1214` | 100 万 Token | 2027-03-16 | 自动停 |
| 百炼 `qwen4-35b-a3b` | 99 万 | 2027-03-05 | 自动停 |
| 百炼 `qwen4-max` | 99 万 | 2027-02-14 | 自动停 |
| 百炼 千问实时语音 Flash | 99 万 | 2027-01-26 | 自动停 |
| 百炼 Paraformer | 10 小时 | 每月 1 号重发 | 自动停 |
| 方舟 2.2-turbo / 2.1-turbo / 2.1-lite | 49 万 / 44.5 万 / 32.7 万 | 2028 年 | 扣费 |
| 豆包语音 3.0 / 2.0 | 1.97 万 / 1.81 万字 | 页面没写，按 2027-05-01 | 扣费 |
| 豆包识别 | 19.8 小时 | 同上 | 扣费 |

- **自动切换**：四张卡片默认「自动（免费优先）」，下面写着正在用哪个、约剩多少、用完换谁。
  - 百炼返回“免费额度用完”时当场换下一个，把同一句话答完（`lib/data/auto_llm_api.dart`）。
  - 火山和豆包不会自己停，应用自己记用量，用到九成就换；到期当天起也不再当免费。用量只数这个应用用掉的，在别处用同一个账号不会算进来。
  - 免费的都用完才用 MiMo，再是 DeepSeek 官方。语音换了会提示，不打断正在说的那句。
- **清单**：能手动选的从 24 项减到 13 项。原来手动选的模型会在第一次打开新版时改成「自动」（只改一次，自己填的端点不动）；密钥不动。
- **排查到的问题**：窗口藏起来时界面不刷新，语音引擎不会及时换掉，可能多扣几句的费用；改成当场换。
- **验证**：Dart 测试 518 项、页面测试 13 个文件全过，`flutter analyze` 没有 error；自动会用到的模型用真实密钥逐个连过，全部正常。额度用完的切换是用模拟的服务端返回测的。git 没有提交。
- **没验证的**：打好的应用没有实际打开对话过；豆包语音试用额度的准确到期日没查到。

## 2026-12-23 21:29

### 57. 试做：不用 Mixamo，从零做“坐着喝咖啡”（只是样片，没放进应用）

- 用户问动作能不能由 Claude 自己做。用苏晚的模型在后台 Blender 里做了一段 8.6 秒、可循环的动作：看一眼杯子 → 伸手 → 握住 → 送到嘴边喝 → 停在胸前笑一下 → 放回去 → 手归位。脚本和样片在 `tool/motion_author/`（`sip.py` 是骨骼和检查，`sip_keys.py` 是动作时间表）。
- 做法：关键姿势 + 缓动，眼睛先动、头再动、手最后动；手臂用两节 IK；手指每节按杯壁弧度算弯曲，贴着杯子。
- 边看图边改掉的问题：大拇指一直翘着、指尖陷进杯子、伸手时手指穿过杯子、拇指合拢时擦到杯盖。
- 检查：258 帧全渲染，抽 65 帧 × 2 个机位看过；每隔一帧量手指和杯壁的距离，穿模 0 处；右手最快 0.57 米/秒；没有关节突然跳动；首尾姿势一致。
- 已知不足：上身和左手偏静；手肘有一点皮肤从袖子里露出来；Blender 里头发不会飘（应用里有头发物理）。桌椅和杯子只是占位的。

## 2026-12-23 22:33

### 58. 4.3.0：苏晚的 3D 宿舍（样板间），替掉 2D 背景

- **场景**：在 Blender 里建模并烘焙光影，应用里仍用 three.js。书桌、上床下柜、书架、窗和窗帘、小烤箱、台灯、论文、咖啡，电脑上趴着一只橘猫。贴图、网格和动作共 7.4 MB。
- **光线**：白天 / 傍晚 / 夜晚 / 深夜四套，切换时渐变。默认跟着时间走：按月份大致的日出日落，天黑开台灯，到她睡觉的点只留小灯串。设置 → 外观里可以固定成某一种。
- **动作（自制，13 段）**：待机、喝咖啡、写字、托腮、伸懒腰、看窗外、摸猫、挥手、开心、难过、鼓掌、摊手、生气。平时每隔 7～19 秒自己挑一个做；你发消息时会放下手里的事。
- **手穿桌面**：原来没处理。现在每帧量手和桌面的距离，13 段最低都在桌面上方约 1 毫米；原有的动捕动作坐着播放时，手也不会低过桌面。袖子布料仍会低于桌面约 3 厘米，看起来像压在桌上。
- **行为**：第一次打开新版会把以前选的 2D 背景清掉一次，让她进房间；之后选什么就一直是什么。换成自己导入的形象、别的角色、桌宠模式，都不显示房间。
- **实机探针**（`tool/windows_room_probe.dart`，临时数据，窗口 1264×681）：

| | 帧率 | 应用 CPU（单核） | 应用显卡 | 整卡功耗 |
|---|---|---|---|---|
| 3D 房间（两轮） | 49.9 / 49.5 | 36.6% / 36.3% | 16.8% / 28.5% | 11.1 / 7.8 W |
| 2D 樱花背景（两轮） | 44.7 / 44.8 | 66.2% / 72.1% | 23.8% / 25.9% | 7.0 / 5.8 W |

- **过程中发现并修好的**：`room-scene.js` 漏登记打包，整个形象页起不来（探针发现，已加测试）；快速进出房间会停在错的一边（已加测试）；聊天框打开时台灯被挤出画面；读背景设置时顺手写数据库，会让测试收尾卡死，改到启动时做。
- **验证**：Dart 测试 522 项、页面测试 14 个文件全过，`flutter analyze` 没有 error。git 没有提交。
- **启动流程**：用 `tool/windows_startup_probe.dart`（临时数据）从 `main()` 真实启动，全新安装和老版本数据两种情况都正常，没有报错。
- **没验证的**：正式包没有用真实数据打开过；光线跟着时间自动切换只测了计算和手动切换，没有守着等到换点。
- **还没做**：其余 6 个角色的房间，等苏晚这间确认后再做。
- 重做贴图：`tool/room_author/`（`bake.py` → `denoise.py` → `pack.py`）；重做动作：`tool/motion_author/room_suwan.py`。

## 2026-12-23 23:26

### 59. 4.3.1：苏晚宿舍返工（用户反馈：托腮手扭曲、摸猫穿模、黄昏时皮肤发橘、猫太粗糙）

- **猫**：重新建模（`tool/room_author/cat.py`），脸、耳朵、爪子、趾缝、胡须、环纹尾巴都有，页面里再加 14 层短毛，手压到的地方毛会伏下去。
- **摸猫**：在猫背上取 7 个位置，逐个把手掌和每根手指贴到毛上再连起来。建模和动作用同一份猫的曲面，手离猫最近 2 毫米，没有陷进去；袖子有 7 帧压进毛里约 1 毫米。
- **托腮**：批量试了 576 种摆法后重做。手肘撑桌，手掌贴脸颊，手腕弯 30 度、几乎不拧；和脸、脖子没有穿插。
- **肤色**：皮肤和眼睛抵掉大部分环境光的颜色和明暗（`SceneLight.balance`），四个时段都接近白光下的颜色；头发和衣服保留一部分环境色。
- **另外查出并修好的**：写字时笔写到了纸外、笔会自己飞进手里、笔杆从手背穿出来；右手横移时穿过咖啡杯；拍手和难过时两手互相穿插；袖子侧面有灰白块；地板缝漏白。
- **检查办法**：`room_suwan.py` 每 3 帧量手和猫、两只手、手臂和身体、杯子、笔的穿插；`tool/room_shots.py` 新增 `--cams`，一次出多个机位。13 段都从两个以上机位抽帧看过。看窗外转头时，侧面一撮头发会被肩膀顶得翘起来，是模型自带的头发物理，没改。
- **还剩的轻微接触**：生气抱臂时小臂和身体最多重叠 7 毫米，伸懒腰十指相扣时最多 6 毫米，都是衣服或手指贴在一起的地方，图上看不出来。
- **验证**：Dart 522 项、页面测试 14 个文件全过，`flutter analyze` 没有 error；实机探针 PASS，房间 49.9 / 49.5 帧，和加猫毛之前一样。git 没有提交，正式包没有用真实数据打开过。

## 2026-12-24 02:55

### 60. 4.4.0：其余 6 个角色的 3D 房间和专属动作（用户：“就按照这个质量做完全部的吧”）

| 角色 | 房间 | 动作数 | 专属动作 |
|---|---|---|---|
| 林小满 | 大学宿舍 | 13 | 打游戏、抛羽毛球、喝奶茶 |
| 夏柠 | 图书馆靠窗座位 | 14 | 写字、翻书、喝抹茶、打瞌睡 |
| 沈知意 | 高层公寓夜景 | 14 | 晃酒杯、喝红酒、改稿子、摸灰猫 |
| 温念 | 小屋餐桌 | 14 | 吃饼干、浇多肉、喝热牛奶、打瞌睡 |
| 拉姆 | 宅邸会客厅 | 14 | 喝红茶、看指甲、用风托起花瓣、打瞌睡 |
| 蕾姆 | 宅邸厨房（站着） | 14 | 揉面、打奶油、绣花、合手出神 |

- 每间都有白天 / 傍晚 / 夜晚 / 深夜四套烘焙光影，规则和苏晚那间一样。7 间共约 63 MB，正式包 161 MB。
- **行为变化**：新版第一次打开，会再清一次以前选的 2D 背景，让 7 个角色都进房间；之后选什么就是什么。房间登记在 `lib/core/rooms.dart`，角色卡上的预览图是 `assets/images/room_<id>.webp`。
- **工具通用化**：`tool/motion_author/stage.py` 是公用动作和检查，`room_<id>.py` 只写这个角色自己的部分；`tool/room_author/common.py` 是公用建模，`<id>.py` 是各间房。打包时会把贴图拼缝处的暗边补掉（`pack.py` 的 `bleed`）。
- **最后一轮抽帧又修的**：拉姆的裙摆铺到了桌面上（现在收到桌下，只对裙摆生效）；蕾姆难过时双手压进面团；温念俯身浇花时长发斜着飘在空中（模型出厂没设重力，已补）；茶具近看有黑线、贴图糊；人字地板有小黑洞；落地窗下有黑条。
- **沈知意的模型特别费 CPU**：她有 155 个部件，每个各带一套 179 根骨头的骨架。用 three-vrm 自带的 `combineSkeletons` 合并后，每帧脚本从约 9.5 毫秒降到约 2 毫秒，改前改后的画面看不出差别；实机上应用 CPU 从单核 97% 降到 47%。
- **实机探针**（`tool/windows_room_probe.dart`，临时数据，窗口 1264×681）：7 间都是 49～50 帧，应用 CPU 占单核 23%～59%（动态 2D 背景是 64%～68%）；换角色到房间就绪 0.5～1.4 秒；连着走两圈，内存在 1.4～2.0 GB 之间波动，没有越走越高。
- **验证**：动作每 3 帧量一次穿模，每段至少两个机位抽帧看过；Dart 测试 522 项、页面测试 14 个文件全过；`flutter analyze` 没有 error（17 条是警告和提示）。探针之后重新构建过正式版。git 没有提交。
- **还剩的轻微接触**：蕾姆喝茶握杯时手指和杯子最多重叠 13 毫米，图上看不出来；茶壶和盘沿贴得很近看，还有很淡的拼缝线。
- **没验证的**：正式包没有用真实数据打开过；光线到点自动切换没有守着等过。

## 2026-12-24 09:07

### 61. 4.5.0：7 个角色 96 段动作全部重做手形、流畅度和穿模（用户反馈：动作僵硬、穿模、大拇指奇怪）

- **大拇指**：原来是按一个总角度硬拧，现在按三节关节分别给角度；握杯、拿笔、捏东西时，拇指按道具的真实表面算贴合。攥拳时拇指先绕到四指前面再压下来；松手时四指和拇指沿同一条线张开，不再跳。
- **僵硬**：待机改成 24 秒一轮，头、胸、手指都有小动作；脊椎逐节带动；伸手够远处时肩膀会跟着往前送，手臂不再突然绷直。拉姆托花瓣时手腕翻转方向写反（一下翻 160 多度），已改正。
- **穿模**：合掌、拍手按每个人自己的手掌皮肤量距离，刚好贴上；夏柠的宽袖口会戳进杯子，已收回手腕；蕾姆的绣绷原来放得太远，左手够不到，已移近并换了捏法；抱臂、摊手、托腮、写字、翻书、浇水、打奶油的手位都调过。
- **头发**：低头时头发横着翘，是模型出厂重力为 0 或很小；长发、长辫补了重力，刘海等短发不动（`vrm_viewer.html` 的 `_tuneModel`）。
- **动作做法**：公用部分在 `tool/motion_author/rig.py`、`stage.py`，每个角色自己的在 `room_<id>.py`。`tool/room_shots.py` 的 `--cams` 可以跟着某根骨头拍特写。房间贴图没有重新烘焙。
- **检查**：96 段每 3 帧量一次穿模、手腕弯曲、相邻帧突变；全部动作抽过连续帧看，手部另外从侧面、上方近看。最终版又整体重算了一遍，这一遍看的是数值和演示视频，没有再逐段看图。
- **还剩的轻微接触**：苏晚、夏柠、沈知意写字时，笔拿起和放下的 2～3 帧（约 0.1 秒）会压进手指 5 毫米左右；苏晚（2 帧）、夏柠（9 帧）抱臂过程中前臂和衣服最多重叠约 5 毫米；沈知意抱臂开头有 1 帧 0.4 毫米。
- **验证**：Dart 测试 522 项、页面测试 14 个文件全过；`flutter analyze` 没有 error（17 条警告和提示）。实机探针（临时数据）PASS：7 间都是 49～50 帧，应用 CPU 占单核 26%～44%，换角色 0.5～1.3 秒就绪，内存 1.3～2.1 GB。探针之后重新构建过正式版（4.5.0+13），确认不含探针代码。演示视频在 `tool/room_author/demo_actions.mp4`。git 没有提交。
- **没验证的**：正式包没有用真实数据打开过；设置里的房间预览图没有重出，还是上一版姿势。

## 2026-12-24 11:12

### 62. 4.6.0：自然的表情、镜头不出房间、脚和手肘落实、重写实时音色、她知道自己身边有什么（用户 5 条反馈）

- **表情**：怪相来自 VRoid 的 `happy`，它是闭眼张大嘴的大笑，只推到三四成时嘴半张、眼神发空。笑改用抿嘴的 `relaxed`（`emotion-driver.js`，聊天里的开心、害羞、感谢都一起换了）。7 张角色头像重拍，`tool/render_portraits.py` 会自动挑头摆正、眼睛睁着的一刻。
- **镜头**：`vrm_viewer.html` 的 `_keepCameraInRoom` 每帧检查，平移只能在她附近一小圈，快看到墙外时自动拉近。每间房的边界写在 `scene.json` 的 `bounds`（来源是 `tool/room_author/<id>.py` 的 `BOUNDS`）。斜着看时窗外的画会露出边，已往四周镜像接长。用真实鼠标拖到各个极限，加上宽窗、超宽窗、窄窗截图检查，没有再露出房间外。
- **动作**（96 段重算）：
  - 脚：原来 7 个人共用一套固定腿角度，有的陷进地里 2～4 厘米，有的悬着。现在按各自的鞋底网格踩到地面，偶尔挪脚、点脚尖。
  - 托腮、打瞌睡：手肘压实在桌面上，掌根托下巴，手指顺着脸颊。
  - 抱臂生气（苏晚、夏柠、沈知意、拉姆）：上面那只手原来平伸悬空，现在搭在另一条手臂上，手指弯下去。
  - 长发搭在椅面和椅背上；温念的尾巴原来挂在头骨上，改挂腰上，从椅背下面垂出来。
- **千问实时音色**：实时语音单独用一套描述和念白语气（`VoiceProfiles.realtime`），其他语音的原文没动。原来的“女中音、胸腔共鸣、半气声、音量偏低”会把声音压低压厚；新描述按官方《声音描述指南》写年龄、音调、音色、语速。实测基频：沈知意 178 → 214～224 Hz，夏柠 209 → 229～276 Hz，苏晚 231 → 250～255 Hz。描述变了，应用下次用实时语音时会自动重做音色。
- **顺带修好**：以“诶诶”“哎”开头的台词，模型写回来常是另一个字，会被判成“没照着念”而换掉声音；现在开头的语气词不参与比对。
- **她会卡住不动（老问题）**：同一个动作没做完又触发一次，上一次的收尾作废，她就一直停在最后的姿势。`playAnimation` 改成接着做完再按新的安排收尾，并补了测试。
- **环境认知**：形象页面把真正显示的房间、光线、正在做的动作报给应用（`room:<房间>|<时段>|<动作>`），`lib/domain/companion/room_sense.dart` 写进“此刻的情况”。选 2D 背景、桌宠窗口、自己导入的形象时不说。作息和画面冲突时以画面为准。她还能主动做房间里的事（摸猫、看窗外、浇花、揉面等 13 个新动作名）。用真实对话模型问了三十来句，都能说对身边的东西；作息冲突先后改了三次，最后一次改完再问 7 句“你在哪”，都和画面一致。
- **工具**：`tool/realtime_voice_probe_test.dart` 试音色（密钥从设置副本读，不打印；试出来的音色用完即删）。试听合集 `tool/realtime_voices_demo.mp3`。
- **验证**：Dart 测试 527 项、页面测试 14 个文件全过，`flutter analyze` 没有 error（18 条警告和提示）。实机探针（临时数据）PASS：7 间都是 49～50 帧，应用 CPU 占单核 28%～48%，换角色 0.5～1.4 秒，内存 1.35～1.95 GB；探针里真的让她摸了猫，应用知道她在摸猫。修完“卡住不动”后又用快速模式跑了一遍探针（不量帧数），PASS；之后重新构建正式版 4.6.0+14，确认不含探针代码。演示视频在 `tool/room_author/demo_actions_4.6.mp4`。
- **还剩的轻微接触**：苏晚、夏柠、沈知意写字拿放笔的 2～3 帧，笔压进手指约 5 毫米；沈知意抱臂时拇指压进手臂约 4 毫米；从背后看，长发会蹭到椅背，镜头转不到那里。
- **没验证的**：音色只有数值和听音模型的评价，没有人耳听过；每次重做的音色都会有些不同；正式包没有用真实数据打开过。git 没有提交。

## 2026-12-24 12:28

### 63. 4.7.0：换掉四个不符合人设的模型（夏柠、沈知意、温念、林小满），动作全部按新身材重算

- **新模型**（用户在 VRoid Hub 上选定并下载，文件名沿用）：夏柠 = 霜月秋香 軽装版（リュミエ）、沈知意 = Rine（Sixz）、温念 = いずみ（マッハさぬき）、林小满 = AVATER SAMPLE A デイリーユース（takamitsu_h）。苏晚、拉姆、蕾姆不变。旧的四个在回收站，git 里也有。
- **许可**：四个都**不能再分发、不能商用**；夏柠、沈知意的页面标着“禁止改变”，用户说已和作者沟通，可以改，但只能自用。项目的 GitHub 和 Gitee 仓库是公开的，**不要把 `assets/models` 里这几个文件推上去**。链接和署名在 `assets/models/CREDITS.md`。模型文件一个字节没改，调整都在加载后的内存里做。
- **动作**：四个人 55 段全部重算（`tool/motion_author/room_*.py` 的坐高、伸手距离、握杯高度）。温念手臂短一点，拿饼干、端杯子、浇水时身体多往前倾一些，手臂不再突然绷直；夏柠握杯子改低，拇指不再从杯壁里扫过去；林小满喝奶茶时杯子斜着拿，不蹭卫衣。
- **裙子**：四个人都穿裙子，而裙子出厂只有站着的形状，坐下时前片翘上桌面、后片穿过椅面。`vrm_viewer.html` 新增 `_sitSkirt`，坐着时换一个静止形状（`scene.json` 的 `skirt`，来源是 `tool/room_author/<id>.py` 的 `SKIRT`），摆动照旧，出了房间还原。桌面压布的规则加了第三档：袖子摊平、裙摆收到桌下同时做。
- **头发、肤色**：头发重力改成按长度判断，刘海不再滑下来盖住眼睛；夏柠脸前两缕长发只给一点重力。夏柠头发上的金色高光收弱。林小满、沈知意的肤色重新配，四个时段看过，没有被环境光染色。
- **清掉的旧东西**：温念旧模型的尾巴处理（`_hangTail`、`_placeTail`）、夏柠和温念的宽袖收口参数。
- **头像、房间预览**：四张头像和四张预览图重拍。
- **工具**：手肘检查改准（袖子里没有胳膊皮肤的模型，原来会量到手腕上，误报“手肘悬空”）；夏柠、沈知意的动作脚本里打开了 Blender VRM 插件的许可确认开关，只用来导入量身体。
- **验证**：Dart 测试 527 项、页面测试 14 个文件全过，`flutter analyze` 没有 error（17 条警告和提示）。实机探针（临时数据）PASS：7 间 49～50 帧，应用 CPU 占单核 26%～41%，换角色 0.5～1.3 秒，内存 1.4～2.3 GB。镜头拖到各个极限，四间都看不到房间外。站着的样子（2D 背景）也看过。之后重新构建正式版 4.7.0+15，确认不含探针代码、资源和源文件一致。演示视频 `tool/room_author/demo_models_4.7.mp4`。
- **还剩的轻微接触**：夏柠、沈知意写完字放笔的 3～6 帧，笔压进手指约 5～7 毫米；夏柠捂嘴笑时小臂的袖子贴进胸前的衣服；温念抬手时腋下有一小点皮肤，只有正侧后方看得到，应用的镜头转不到。
- **没验证的**：正式包没有用真实数据打开过。git 没有提交。

## 2026-12-24 14:02

### 64. 4.7.1：7 人 96 段动作密集抽帧复查，修掉突变、穿模和“刚露面就僵住”

- **动作突变**：手臂忽然加速，来自肩膀前送和手肘方向变得太急。`tool/motion_author/stage.py` 新增 `smooth_arms`：先空跑一遍记下肩膀和手肘，抹平后再摆第二遍，手的位置不变。最大突变从 7.3 降到 3.5 度/帧²（饼干 7.3 → 1.8，绣花 6.8 → 2.3）；例外是小满接羽毛球的手指（7.4）和按游戏机的拇指（4.9），本来就快。96 段全部重算。
- **姿势**：生气时拳头落到桌上（原来悬空）；转笔自动挑不穿手指的路线；蕾姆拿绣绷时不再埋头到看不见脸；喝奶茶放下时杯子绕开身体。
- **手和椅子的碰撞从来没生效过**：后加的弹簧骨骼碰撞体不会自动更新位置，一直停在原点。`gesture-library.js`、`_placeChair` 改成每次先更新，五根手指各加一个，另加桌面。头发现在会被手推开、搭在椅背上。夏柠脸前两缕长发每节最多弯 16 度，打瞌睡时不再横在脸上。
- **衣服**（`vrm_viewer.html`，都在内存里改，模型文件没动）：
  - 衣服盖住的皮肤往里收 9 毫米，不再从袖子里透出来（`tuckSkin`）。
  - 夏柠两张贴图画漏的地方补上：袖子上的小洞和袖缝、右手拇指的灰块（`repaint`）。
  - 腋下灰斑（边缘光画到了背面）去掉；拉姆的裙摆收到桌下。
- **刚露面就僵住 2～3 秒**：原来先揭开遮罩，再现场编译着色器、传表情数据。现在这些在遮罩后面做完（`_warmUp`），7 个人进场后都量不到超过 80 毫秒的停顿。实机换角色 0.5～0.9 秒就绪，没有变慢。第一次改完时脸会在近镜头里消失（引擎按站姿记住了脸的位置，坐下后误判在画面外），从录像抽帧发现，已修并补了测试。
- **温念窗台的多肉**是黑色珠子，补上颜色（`tool/room_author/fix_succulent.py`，改了 `room.glb` 和四张贴图）。
- **检查**：96 段每 0.45 秒抽一帧，正面、左、右三个机位，96 段都看过；另录了 7 段实时播放抽帧看，59～60 帧。
- **验证**：Dart 测试 527 项、页面测试 14 个文件全过，`flutter analyze` 没有 error（17 条警告和提示）。实机探针（临时数据）PASS：7 间 49～50 帧，应用 CPU 占单核 29%～58%（测的时候电脑还在跑别的检查，偏高），内存 1.4～2.4 GB。之后重新构建正式版 4.7.1+16，确认不含探针代码、资源和源文件一致。 演示视频 `tool/room_author/demo_motion_4.7.1.mp4`。
- **还剩的轻微接触**：苏晚、沈知意（各 1 帧）、夏柠（2 帧）拿放笔时压进手指约 5 毫米；夏柠难过时双手 6 帧约 3.5 毫米；其余几处 2 毫米以内；温念有很细的发梢夹在指间。切换早晚光线时有一次约 0.25 秒的停顿。
- **没验证的**：正式包没有用真实数据打开过。git 没有提交。

## 2026-12-24 15:34

### 65. 4.7.2：重做放桌手形和拇指，手肘、袖子、长发不再穿模；蕾姆去掉刺绣动作

- **蕾姆**：刺绣动作（`sit_sew`）、触发入口、作息权重、提示词都删了，动作文件在回收站。绣绷、针线篮按用户意思留着当摆设，厨房没有重新烘焙。
- **拇指和手形**：手掌原来抬了 14 度，四指勾着、拇指竖着戳桌面，像爪子。现在掌根和指腹都落在桌上。拳头的拇指改成横压在食指、中指外面；抱臂时四指一起搭着；揉面时两个拇指不再顶在一起。
- **手肘和袖子陷进桌面**：原来全按光桌面算，但桌上的纸厚约 5.6 毫米、书厚约 12 毫米。新增 `tool/motion_author/desk_top.py`，从 `room.glb` 量出桌面高度图，动作计算用它，也写进 `motion.json` 的 `top` 给页面用。**改了桌上的东西，动作要重算**。
- **袖子**（`layClothOnDesk`）：原来把布硬压成一个平面，手肘像被切了一刀。现在按真实高度柔和压扁，只作用于胳膊和上身（`markDeskParts`），袖子里的皮肤跟着布一起让开；肘窝不描边，去掉了黑三角。
- **长发**（`guardHair`）：长发、辫子只由一两串骨头带着，低头时会从脖子穿到胸前。现在按每个模型的后背轮廓划一条界，头发贴着背垂下；拉姆、蕾姆的鬓角不再陷进脸里；上臂也加了碰撞。界限要每帧只推回三成：一次推到位会和椅背、手臂的碰撞打架，头发一跳一跳（第一版就这样，逐帧量位置才发现，定格图看不出来）。
- **动作**：95 段全部重算。夏柠伸懒腰收手、拿杯子的路线让开了杯子。`stage.py` 新增 `stills:<动作>@<秒>` 定格模式，调手形时不用算整段。
- **检查**：95 段正面、侧面各抽 9 帧，左右手近景各抽 6 帧，都看过；长发另外从背后看，并逐帧量了连续播放 25 秒的跳动，沈知意从 18 次降到 0。
- **验证**：Dart 测试 527 项、页面测试 142 项全过（新增 2 条），`flutter analyze` 没有 error。实机探针（临时数据）PASS：7 间 49～50 帧，应用 CPU 占单核 32%～54%，换角色 0.5～0.8 秒，内存 1.5～2.4 GB。之后重新构建正式版 4.7.2+17，确认不含探针代码、资源和源文件一致。
- **还剩的轻微接触**：夏柠伸手拿杯时有 1 帧指尖进杯壁约 6 毫米；三个人写字拿放笔的 2～4 帧仍会碰到手指；夏柠捂嘴笑时小臂贴着胸前的衣服；沈知意的发梢从背后看会蹭到沙发椅背，应用的镜头转不到。
- **对比图**：`tool/room_author/compare_4.7.2.png`。
- **没验证的**：正式包没有用真实数据打开过。探针之后又改了一处页面代码（肘窝描边，只在加载时算一次），改完重跑了页面测试、重新构建，探针没有再跑。房间预览图没有重拍。git 没有提交。

## 2026-12-24 16:36

### 66. 4.8.0：视角固定、握杯重做、七个人的声音按年龄和身份挑好（用户 3 条反馈）

- **视角**：房间里默认就是用户截图里的取景。拖动只能左右平移，Ctrl + 滚轮缩放；上下和转角都锁死，防止走光。镜头高度跟着远近走（`vrm_viewer.html` 的 `_roomView`）：拉近看脸，拉远看全身。2D 背景前还能左右转身，也不能上下动。左下角提示改成“左右拖动 · Ctrl + 滚轮缩放”。拍照模式的特写、半身、全身也走这条线，退出后回到默认取景。
- **握杯**（除沈知意外 6 人）：原来只要求拇指贴着杯子，结果拇指朝天竖着。现在拇指从靠自己的一侧绕过去，横压在杯壁上，和食指差不多高（`stage.py` 的 `oppose`）。伸手时手先张成 C 形再合拢，中间不穿杯。拉姆捏杯耳时后三指收着。温念的浇水壶一起改了。
- **音色为什么一直不对**：
  - 温念、拉姆根本没有专属音色。现做一个要将近一分钟，中途关掉应用就白做，一直是系统声音在顶替。
  - 上次怕声音老，把七个人都写成了“音调偏高、清亮”，听起来差不多。
  - 同一段描述每次做出来都不一样，做完没人挑过。
- **音色改法**：按年龄和身份做了 55 段样本，量音高、用听音模型打分，每人挑 2～3 段放进 `assets/voices/`。应用启动后在后台直接复刻，实测 7 个一共约 30 秒。设置的“她的声音”里可以点“声音 1/2/3”切换，也保留“重新生成音色”。念白语气也重写了。
- **顺带修好**：千问实时语音偶尔说念完了却没给声音，她会哑一句，现在会自动重念；音色没做成会写进语音日志，1 分钟后再试（原来 10 分钟，也不留记录）。
- **经验**：“妹妹、幼儿园、软糯”会做出小孩的声音，不能写。比较音色要用同一句平常话，角色台词自带性格，会让打分虚高。
- **数据**（同一句平常话的音高）：沈知意 192、苏晚 226、夏柠 255、温念 255、蕾姆 258、拉姆 264、林小满 308 Hz。
- **验证**：Dart 测试 535 项、页面测试 143 项全过，`flutter analyze` 没有 error。实机探针快速模式（不量帧数，临时数据）PASS，7 间房都正常。用真实鼠标往斜下方拖，镜头高度不变；5 间露腿的房间在平移两头、远近都看过，没有走光。真实接口上 7 个默认声音都能复刻、能念。之后构建正式版 4.8.0+18。
- **没验证的**：音色只有数值和听音模型的评价，我听不到，要用户自己听。探针之后又改了音色选择和“哑一句”的处理，只跑了测试。正式包没有用真实数据打开过。git 没有提交。
- **试听和对比图**：`tool/realtime_voices_demo.mp3`（顺序：苏晚、林小满、夏柠、沈知意、温念、拉姆、蕾姆），`tool/room_author/compare_4.8.0_cups.png`。

## 2026-12-24 16:55

### 67. 4.8.1：夏柠、拉姆、蕾姆换声音（用户听过 4.8.0 的试听后说这三个不对）

- **夏柠“声音太粗了”**：量下来她那段的共振峰间距是七个人里最小的，也就是嗓子最粗。换成又细又亮的少女声，同样的台词音高 218 → 264 Hz，共振峰间距 1129 → 1238。
- **拉姆、蕾姆**：用户想从网上找片段复刻原声。没有做：那是真人配音演员的声音，未经本人授权不克隆。改成全新设计的原创声音：蕾姆更高更透（238 → 279 Hz），拉姆和她相近但更凉更平（253 Hz）。
- 夏柠 2 个、拉姆和蕾姆各 3 个可以在设置里换。旧的 9 段录音在回收站。
- **录音按文件名登记**（`VoiceProfiles.realtimeSamples`）：做好的音色是按文件名缓存的，同名换内容会一直用旧声音，所以换录音必须换名字。
- **经验**：听音模型对平常话几乎都打一样的分，分不出粗细，要量音高和共振峰，而且要用角色真正会说的台词来量。接口同时开 12 路会被拒，试音工具改成 4 路，并且会报出第一声之前的错误。
- **验证**：Dart 测试 535 项全过，`flutter analyze` 没有 error。新的 8 段录音用真实接口都能复刻、能念。正式版 4.8.1+19 已构建，资源和源文件一致。
- **没验证的**：新声音还没有人听过。正式包没有用真实数据打开过，这次没有重跑实机探针（只改了声音）。git 没有提交。
- **试听**：`tool/realtime_voices_demo_3.mp3`（夏柠 1、2，拉姆 1、2、3，蕾姆 1、2、3），`tool/realtime_voices_demo.mp3` 是七个人的默认声音。

## 2026-12-24 17:14

### 68. 4.8.2：重写夏柠、拉姆的声音提示词（用户：蕾姆可以，拉姆想尽量贴合原作，夏柠还是不行）

- **蕾姆**：用户认可，默认声音就用现在这个（`preset_07_4`），不再动。
- **为什么夏柠一直偏粗**：
  - 描述里的“清脆、利落、傲娇”会让嗓子发紧。现在描述只写细、柔、净，脾气放到念白语气里。
  - 做音色时试读的是她那句“哼，才不是”。试读的语气会带偏嗓子，换成平和的话后，同一类描述做出来更细更柔。应用里的“重新生成音色”也有这个毛病，一起改了（`VoiceProfile.designText`，只有夏柠、拉姆用）。
- **夏柠**：音高 253 → 273 Hz，共振峰间距 1215 → 1282，刺耳的高频少了（明亮度 791 → 543）。
- **拉姆**：没有拿配音演员的录音去仿，按角色特点重写：和蕾姆同类的清透嗓子，低一点、平、慢，轻描淡写。音高 231 Hz（蕾姆 279），起伏比上一版小。
- 两人各 3 个可以在设置里换。换下来的 5 段录音在回收站。
- **验证**：Dart 测试 536 项全过，`flutter analyze` 没有 error。6 段新录音用真实接口都能复刻、能念。正式版 4.8.2+20 已构建，资源和源文件一致。
- **没验证的**：新声音还没有人听过。改了试读台词之后，没有在应用里点过“重新生成音色”。正式包没有用真实数据打开过。git 没有提交。
- **试听**：`tool/realtime_voices_demo_3.mp3`（夏柠 1、2、3，拉姆 1、2、3），`tool/realtime_voices_demo.mp3` 是七个人的默认声音。

## 2026-12-24 17:22

### 69. 4.8.3：夏柠调成熟、拉姆调冷（用户：拉姆不够冷，夏柠这次太幼了，像小孩）

- **夏柠**：“少女音、清甜、娇气”是显小的词，去掉了，改写成二十出头、清爽、略带别扭；念白语气也写明用成年女生平常说话的声音。音高 218 Hz 那版被说粗、273 Hz 那版被说幼，这次取中间 244 Hz，嗓子仍比被说粗的那版细（共振峰间距 1129 → 1234）。
- **拉姆**：描述去掉甜和软，改成清冷疏离、面无表情；试读台词和念白语气一起改冷。音高 231 → 197 Hz，起伏范围 197～289 收到 173～229 Hz，听音模型给的甜度从 5～7 降到 2。
- 两人各 3 个可以在设置里换，换下来的 6 段录音在回收站。蕾姆和其他人没动。
- **验证**：Dart 测试 536 项全过，`flutter analyze` 没有 error。6 段新录音用真实接口都能复刻、能念。正式版 4.8.3+21 已构建，资源和源文件一致。
- **没验证的**：新声音还没有人听过。正式包没有用真实数据打开过。git 没有提交。
- **试听**：`tool/realtime_voices_demo_3.mp3`（夏柠 1、2、3，拉姆 1、2、3），`tool/realtime_voices_demo.mp3` 是七个人的默认声音。

## 2026-12-24 19:02

### 70. 4.8.4：夏柠、拉姆的声音按用户挑的定下来

- **用户挑的**：夏柠第二个好一点，现在是默认（`preset_03_10`）；拉姆第一个好，本来就是默认（`preset_06_10`）。拉姆的第三个已删，在回收站。夏柠还剩另外两个可以在设置里换。
- **选声音改成按录音名字记**：原来记的是“第几个”，换顺序或删录音后会错位，甚至会去现做一个新的。现在录音不在了就回到默认的。
- **验证**：Dart 测试 537 项全过（新增 1 项），`flutter analyze` 没有 error。正式版 4.8.4+22 已构建，资源和源文件一致。
- **没验证的**：正式包没有用真实数据打开过，也没有在应用里点过切换声音。git 没有提交。
- **试听**：`tool/realtime_voices_demo.mp3` 是七个人现在的默认声音；`tool/realtime_voices_demo_3.mp3` 是挑选时的六段，顺序是改之前的。

## 2026-12-24 19:36

### 71. 4.9.0：陪伴更快、更沉浸（用户：优化工作、游戏、学习陪伴的性能，减少延迟，对话自然相符）

- **先量后改**：12 月真实日志里，发出到出声中位 2.96 秒、p90 3.72 秒。慢在三处：模型写出第一个字（约 1.1 秒）、语音给出第一块声音（约 1.1 秒）、说完后等断句（0.8～0.9 秒）。
- **抢先想**（`lib/domain/ahead_reply.dart`）：流式识别时，停顿 0.3 秒或松开按键就先请求模型，最终文字一致就接着用，不一致就扔掉。每句话最多先想两次。“记住……”和要另请识图模型看屏幕的话不抢先。
- **第一段语音两条连接同时念**，先出声的用，另一条断开。各 12 次：中位 1117 → 988 毫秒，最慢 1613 → 1175 毫秒。
- **主力模型 1.8 秒没写出字**，就让同平台另一个用完即停的免费模型也开始想，谁先写出来用谁（探针里遇到过一次卡 100 秒）。连接提前建好，空闲保留 75 秒。
- **试过没采用**：去掉强制 JSON，第一次测快 0.3 秒，按真实提示词重测反而更慢；靠提示词让实时语音变轻声没有效果（响度没变），改成在播放端调音量。
- **工作**（`work_rhythm.dart`，只在本机判断）：同一个报错盯 4 分钟、报错解决、忙满 25 分钟刚停手，这三种时候轻轻说一句，至少隔 8 分钟。随口一句话直接用 8 秒内读过的窗口文字，不再现场读（约 0.11 秒）。
- **学习**：能用语音说话了，边写边念；开始、休息、学完、收尾由她自己说，超时用原来的固定句。工作和学习时音量降到 0.7。
- **游戏**：她没藏起来时画面每秒从 50 帧降到 25 帧，处理器占用从约 0.37 个核降到 0.17 个。四种模式本身的占用没有差别，都是画画面。
- **口吻**（`scene_tone.dart`）：七个人在四种场合各写一段，放在提示词最后。对比 23 句 × 2 个模型：工作时说“写不动了”，原来 14 句里 12 句去讲报错，现在 1 句。
- **验证**：Dart 测试 558 项、页面测试 144 项全过，`flutter analyze` 没有 error。实机桥接探针通过（含藏起来时发声）。正式版 4.9.0+23 已构建，资源和源文件一致。
- **没验证的**：没用真实麦克风量过抢先想能省多少，日志里会记“你话音刚落时就开始想了”。工作节奏和游戏降帧没在真实工作、真实游戏里跑过。正式包没有用真实数据打开过。git 没有提交。

## 2026-12-24 20:40

### 72. 4.10.0：温念换成わたあめ（用户：想换个人物了，这个温念 → 用 わたあめ）

- **模型**：VRoid Hub わたあめ 2nd version，作者 wawari w，可以改、须署名、不能再分发。作者原件在 `D:\AIClaude\模型原件\`，应用里的 `iyashi.vrm` 由 `tool/prepare_wataame.py` 从原件生成，重跑结果一致。旧模型（いずみ）在回收站。兽耳保留，是独立材质 `Accessory_CatEar_01_CLOTH`，不想要可以单独藏。
- **为什么要处理**：直接换上有这些问题。
  - 原来 1.4 米出头，坐在桌前像小孩 → 放大 8%。
  - 作者关了明暗和描边，手糊成一片白 → 补上，皮肤加一点血色。
  - 黑色打底衫从白内搭里透出来 → 贴图改成同样的白；裙子里改成同色安全裤。
  - 抬胳膊时皮肤和内搭从开衫里戳出来、腋下有透明口子 → 去掉盖住的面，补贴图。
  - 项链画在一整片透明布上，`tuckSkin` 以为皮肤被布盖着、往里收，项链浮空 → 项链和肩带单独成一个部件。
  - 开衫后摆从坐垫底下穿出来 → 下摆收短。
- **动作**：14 段按新身材全部重算（座高、袖口、难过时手肘往外撑）。`stage.py` 托腮改成检查每一个点，指尖戳进脖子时自动伸直那根手指；原来隔一个点查，会漏。别的房间没有重算。
- **房间**：取景降 2 厘米；四个时段的地板影子按新人物重烘。头像和预览图重拍。
- **顺手修**：切换角色时，状态里会留着上一个人的动作名（温念“正在摸猫”），聊天时可能说错。现在换人就清掉。
- **踩坑**：numpy 直接指向 `bytearray` 时，在原地加长会让旧引用指到废内存，脚本会段错误或写出坏数据。
- **验证**：动作检查 13 段没有报警，拍手有 2 帧手肘多压 0.9 毫米。14 段正面各抽 9 帧看过，另看了侧面、站姿、白天和深夜。Dart 测试 558 项、页面测试 145 项全过，`flutter analyze` 没有 error。实机房间探针通过，温念 49 帧，和其他人一样。正式版 4.10.0+24 已构建，资源和源文件一致。
- **没验证的**：正式包没有用真实数据打开过。从背后看有几点发梢扎进开衫，应用里的镜头转不到那里，没有处理。git 没有提交。
- **看效果**：`tool/温念_新形象.png`。

## 2026-12-24 21:40

### 73. 4.10.1：七个角色的动作逐段抽帧重修（张嘴、托腮、打哈欠、伸懒腰、刘海）

用户先指出温念的刘海、“吃东西不张嘴、托腮手肘穿模、打哈欠不自然”和伸懒腰，接着要求其他角色也严格多抽帧检查。

**七个人都改了**（公用做法在 `stage.py`，按各自身材重算）

- **嘴**：`motion.json` 加 `open`（张嘴）、`purse`（抿嘴、嚼、喝）、`bite`（咬掉几口）。喝东西会抿杯沿，打哈欠、伸懒腰会张嘴，说话时让给口型。温念的饼干真的送进嘴里，咬一口少一只耳朵。
- **托腮、打瞌睡手肘穿桌沿**：穿的是抬手、放手的半路。现在先抬过桌沿再放下，手腕也不往后折过头；托着腮时你发消息，会顺着放手的动作收回来（`_takeElbowsOff`）。
- **打哈欠、想事情**：原来是站着的真人动作硬套在坐姿上。新做 `sit_yawn`（仰头闭眼、嘴先张大、手再来掩），除蕾姆外新做 `sit_think`（手肘撑桌托脸）；蕾姆站着，想事情还是老动作。晚上、深夜会自己打哈欠。
- **伸懒腰**：蓄力、往两边斜上方撑开、左右拧、泄劲放下。幅度按性格走。

**抽帧时另外发现并修的**

- **攥拳时拇指往外翘**（小满、蕾姆、夏柠）：过渡姿势改用程序搜，三个人都不穿、也不翘。先手调过一次，反而穿进手指 6 毫米。
- **拉姆、小满、夏柠、蕾姆看窗外**：头转太多，拉姆那几秒只剩头发。少转一些，眼神看过去。
- **沈知意托腮**：前倾 31 度，头发从肩两边散开还穿过肩膀，胸口贴进桌沿。限到 23 度；脸侧两束短鬓发不再被手顶得横着翘（`freeOfHands`）。
- **蕾姆、夏柠喝东西**：杯子到嘴边那一下手蹭脸 2～3 毫米，错开了。
- **温念刘海**：影子是画在脸上的，刘海一甩开就只剩影子和悬空的发夹。每节最多弯 4 度，头像重拍。

**踩坑**

- 只看停住的画面会漏掉半路；只量皮肤会漏掉袖子。
- VRM0 模型加载后每束头发末端多一节 7 厘米的虚拟骨头，按长度挑头发要算上它。
- 手的碰撞有两套：模型自带的，和 `gesture-library.js` 后加的，只去一套没用。

**验证**：七个人每段动作正面都抽 12 帧看过，手、脸、道具接触处又从两三个角度近看。检查器还剩四处极小的没修：温念哈欠放手时前臂擦衣服 5 毫米（2 帧）；夏柠伸手拿杯子的半路擦过杯子 6 毫米、放下拳头时拇指擦手指 3 毫米（各 1 帧）；小满托腮和想事情时拇指蹭进卫衣 4 毫米，画面里看不出。Dart 测试 558 项、页面测试 147 项全过，`flutter analyze` 没有 error。实机探针在真窗口里把七个房间走了两圈，通过；正式版 4.10.1+25 已构建。没有在应用里逐段等她们自己做完每个动作。

## 2026-12-24 23:00

### 74. 4.11.0：房间能互动、窗外跟着真实天气、过节会布置

用户从优化建议里选了“先做房间互动”。

**点东西**
- 点猫她去摸，点杯子她喝一口，点笔、书、手机、羽毛球、酒杯、饼干、水壶和多肉、点心架、面团、大碗，她就去做对应的事，点窗户她看外面。鼠标停上去变小手，东西亮一点。
- 能点什么是从 `motion.json` 反推的（哪段动作拿它，点它就做哪段）；拿不动的东西写在 `scene.json` 的 `touch`。
- 她先把手上的事收好再做；喝东西、吃东西要等咽下去、放下杯子才开口（`mouthEnd`）。这句话不带动作，免得打断手上的事。和摸头共用“碰她时回话”的开关和 20 秒间隔。

**天气**（`assets/web/js/room-weather.js`）
- 晴、多云、阴、雾、小雨、雨、雷雨、雪。窗外有雨丝、雪花，玻璃上有水珠往下淌，下雪时窗沿积雪；阴雨天屋里的阳光、光柱会收掉。她身上的光没动，皮肤不会变色。
- 来自「关于你」里的所在城市，10 分钟看一次，1 小时重新查。没填城市就一直是晴天。设置 → 聊天背景可以固定成某种天气。

**节日**（`assets/web/js/room-decor.js`，全部用代码建模，没有新增模型文件）
- 圣诞 12 月 18～30 日；跨年和元旦加烟花；除夕前 3 天到元宵前一天挂灯笼贴福字；元宵、情人节、七夕、你们的纪念日、端午、中秋（含前一天）、你的生日。生日最优先。
- 东西摆哪写在 `scene.json` 的 `decor`，房间生成脚本也写了，重建不会丢。
- 她知道窗外什么天、屋里布置了什么（`room_sense.dart`）。

**踩坑**
- 玻璃要放在窗框横竖条的后面，不然水珠会挂在窗框上。
- 页面脚本里三角面的法线多传一个参数不会报错，只会让盒子发黑。

**验证**：七间房把能点的东西逐个点过，都会去做。天气在苏晚、沈知意房间看了四个时段，拉姆看了白天和夜里，另外三间各看了一两种，圣诞七间都看了，其余节日各看了 1～3 间，苏晚、沈知意、拉姆、小满看了左右平移和拉远。每帧用时前后一样（约 5～6 毫秒），布置房间约 45 毫秒。Dart 测试 563 项、页面测试 148 项全过，`flutter analyze` 没有 error。实机房间探针通过：七间走两圈，切换 0.5～0.8 秒，内存 1.5～2.5 GB，和之前差不多；天气、节日、点猫都在真应用里对上了。正式版 4.11.0+26 已构建。
**没验证的**：天气接口只用北京试通过，没在应用里填城市走过；点完东西她说的那句话没有用真实模型听过。git 没有提交。
**看效果**：`tool/房间_天气和节日.png`。

## 75. 正式版 4.11.0 实际使用体验测试（2026-12-24 23:07～23:45，只测没改代码）

用真实应用从头用了一遍：七个角色、25 轮对话、房间、照相棚、白噪音、工作 / 游戏 / 看剧 / 陪学、设置、记忆、桌宠。测试前后数据已备份并还原（`D:/AIClaude/ai_girlfriend_data_backup_20261224_体验测试前`）。

**要修的（按影响排）**
1. 工作陪伴里打字问屏幕上的东西答不上来：前台变成应用自己后，`ReadWorkTextOnUiThread` 直接返回空，改用整屏识别；识别结果字间带空格、混进别的窗口、700 字截断，又因为 `hasUsableText` 跳过截图。
2. 截图把自己窗口的矩形整块涂灰（`CaptureMonitorBgra`），不看上下层，盖在她窗口上的视频、笔记一起没了。看剧时她说“一整块灰的”。
3. 照相棚换的背景关掉后不恢复，七个人的房间都没了，只能去设置“外观”里选回来。
4. 主动搭话不接刚说的事：说了“我妈住院了”，一分钟后她说“平安夜快过啦”，而记忆里其实记着。主动搭话几乎句句以“COACH，”开头；称呼在“COACH”和“哥哥”之间跳。
5. 语音中途断续：网络慢时 `playPcm` 只补 0.3 秒就接着播，录到一句话断两次、每次一秒多。换角色后的第一句出声要 5～7 秒（平时中位数 4.1 秒，首字 2.3 秒）。
6. 从设置换回房间后击掌失灵（没播过打招呼动作，`_clipCache` 里没有）；她在喝东西时也只提示“请等角色准备好再试”。
7. 照相棚“全身”拍不全，动作类（飞吻）按快门时已经做完。
8. 说想家时她眯眼笑；击掌成功后没表情。
9. 温念的房间说明漏了小房子夜灯；苏晚作息里“敷面膜”和画面对不上；恒定电场边界条件讲成电位移（应是电流密度）。
10. 识图用免费额度时设置里仍显示“约 ¥/小时”；陪学面板在默认窗口下聊天区太矮。

**没测的**：麦克风说话和开放麦；真实游戏；Ctrl + 滚轮缩放（测试工具按不住 Ctrl，没有结论）。
**备注**：用屏幕接管工具测试时，系统会报告“有全屏程序”，应用会把自己藏起来，松开后恢复正常，不是应用的问题。

## 76. 4.12.0：把第 75 条查出来的问题全部修掉（2026-12-25 00:15）

**看屏幕**
- 截图只涂灰她窗口真正露出来的部分（`OwnVisibleRects`，按窗口上下层扣掉被别的窗口盖住的地方）；`ForegroundInfo` 的“全屏”要前台窗口真的铺满屏幕才算，不再被录屏、远程控制这类透明覆盖层骗到。
- 你在聊天框打字时，工作陪伴读的是她窗口后面那个窗口（`WorkTargetWindow` + 记住上次的焦点控件）；识字只认那一个窗口，字间空格去掉。问到屏幕上的字时，只有直接读到原文才不看截图（`hasExactText`），剪贴板不再算数。
- `arithmetic_check.dart`：原文里的纯数字算式本机重算一遍再告诉她，模型口算靠不住。

**照相棚和击掌**：背景只是预览，退出自动换回；取景按身高算；动作停在最好看的那一下、表情一直保持；房间里最远那档叫“全景”。击掌改成先答应、手上的事放下就抬手，换过房间也能用；击中后笑 4 秒。

**说话**：最近 6 小时说过的沉重的事会明写进主动开口的要求里；连着用同一个称呼开头时在流式里就去掉；想家、住院、挨骂时不用笑脸。断流后攒 0.85 秒（第二次 1.4 秒）再接着放，下一句开头也多攒一点；换角色时先把语音连接建好。

**其他**：温念这类作息早的角色，睡觉时间里你刚说过沉重的事、她还没追问过，会再问一次（实测 00:12 她说“阿姨那边有消息了吗，我有点睡不着”）；温念的夜灯写进房间说明；作息里洗漱、敷面膜、躺着这类和画面对不上的改口；免费额度时不再标每小时多少钱；陪学面板在默认窗口下变紧凑；从设置回来停在最新一条；提示词里要求讲题先推一遍、不答应发照片。

**验证**：`flutter test` 574 条、`test/*.cjs` 全过，analyze 没有 error。真应用里看过：笔记盖在她窗口上也认得出；第 4 题算式、代码报错、漏电导率三个以前全答错的都答对；照相棚换背景退出后房间还在；换房间后击掌能用。模拟断流 1.6 秒，一句话只停一次。七个角色三种取景都拍过。
**没验证的**：麦克风和真实游戏；换角色后第一句快了多少没有重新量。用户要求后提交到 `dev_cf`，没有推送；7 个 `assets/models/*.vrm` 按用户要求单独放在后一个提交里，只留在本机：许可不能再分发，要推送得先去掉那个提交。演示视频和 `Mma Kick.fbx` 没有提交。

## 77. 4.13.0：压掉出声特别慢的那几次；藏起来时让出内存和显存（2026-12-25 22:48）

**出声慢的原因（用真实接口量的）**：千问实时语音念一句只要约 0.95 秒，但新建一条连接要 1.1～2.5 秒。原来连接空 45 秒就扔，隔一分钟再说话就得重连。服务端其实 133 秒没收到东西才断；协议层的 ping 不算数，重发一次 `session.update` 才算，不产生用量，空 400 秒照样能用。
- `qwen_realtime_tts.dart`：20 分钟内说过话就每 40 秒保一次活，断了自己补；被打断的连接马上重建，不等下一句。
- `voice_provider.dart`：文字交过去 2.2 秒还没出声，备用语音也从头念，谁先出声用谁（只对千问实时语音；那一句声音会不同）。一句话可以同时交给两个引擎（`_Voicing`）。
- “没有照着念”以前要失败四次才换语音（那次 10.9 秒），现在同一个引擎不再重来第二轮。
- `auto_llm_api.dart`：主力模型 1.2 秒没出字就叫备用（原 1.8 秒），备用的连接也提前建好。代价是备用模型的免费额度用得快一些。

**内存**：看不见她 20 秒后（最小化、藏起来、开着设置页），放掉房间贴图和她的网格、贴图；坐姿、动作、房间都不动，回来先装贴图再画，这之前停在最后一帧（`vrm_viewer.html` 的 REST 段、`room-scene.js` 的 `sleep` / `wake`）。坑：不画画面时，WebGL 的删除命令只是攒着，要 `gl.finish()` 推一下才真放，不推一点都不降。

**验证**：实机探针 `PROBE_REST=1 flutter run --profile -d windows -t tool/windows_room_probe.dart`（苏晚、温念、蕾姆）：内存 1.45～1.98 GB → 0.80～1.16 GB，显存 720～920 MB → 80～290 MB，前后画面一致。回来接上：电脑空闲时 0.36～0.54 秒；显卡被别的程序占满时（三个 Blender 在渲染）0.56～1.13 秒，之后还顿了一次 0.3～0.8 秒。`tool/realtime_first_sound_probe_test.dart`：隔 60 秒说一句，四次都是 0.87～0.97 秒出声；备用顶上走了真实接口。`flutter test` 580 条、`test/*.cjs` 全过，analyze 没有 error。
**没验证的**：真实游戏里藏起来的效果；从“发出一句话”到出声的整段时间没在真应用里重量；正式包没有用真实数据打开过。git 没有提交。

## 78. 4.14.0：全面检查，修了四处“平时看不出来”的问题（2026-12-28 01:25）

**1. 她答应的事其实没做**
- 真实接口测 10 句“今晚九点半提醒我吃药”“放点雨声”，只有 1～2 句真的带了动作：提示词里只写了 `args:{...}`，没说参数叫什么，模型就只在嘴上答应。切换陪伴方式更是从来没生效过：执行时这轮回复还没收尾，被 `_selectMode` 挡掉了。
- 用法和例子写在 `CompanionToolParser.guide`（提示词和补查共用，测试会核对每个例子能通过校验）；历史记录里也带上她做过的动作；没带动作的由 `recoverTool` 再问一次模型。改后两个模型共 20 句成了 18～19 句，漏掉的补查都补上了；闲聊没有误触发。
- 新增 `reminder_service.dart`：按钟点提醒、倒计时、每天 / 工作日 / 每周重复、取消。存在设置库里，关掉应用再开也在；错过的打开后补一句。到点先弹系统通知，她再用自己的话叫你；她没说清是什么事、或者模型用不了，就用直白的话。「她记得的事」页面能看、能取消。
- 让她切到工作 / 游戏 / 看剧陪伴时只弹一个「开始」按钮，要你自己点：看屏幕必须你点了才行，这条规矩没变。
- “此刻的情况”补上年份：有个模型一直以为是 2025 年。

**2. 聊久了长期记忆会停**
- 原来每次整理都让模型把全部事实重写一遍，最多写 1500 Token：按字数估算，四五十条以后就写不完（没有实际跑到那一步），格式不完整，之后每次都会失败，而且每说一句话都白问一次。写得完时它也会自己合并删减：实测 45 条（内容有不少相近的）剩 17 条。
- 改成只写新增、改动、删除，没提到的原样留着，一次最多删四分之一。同样规模重测（内容各不相同的 45 条）：一条没丢，新增 2 条。
- 顺带：整理期间你删掉的、清空的不会再冒出来；日记记在聊天那天，同一天的合在一起；积压很多时从最早的开始整理；失败后隔 5 分钟再试。

**3. 回复格式出错时，花括号会显示出来、念出来**：`salvageReply` 把话单独捞出来（写到一半断了、话里带引号都行）；空回复当作没回上来，会重试。

**4. 显卡重置、内嵌浏览器崩了以后她就没了**：形象组件每 5 秒问一次页面还在不在，不对就连同浏览器一起重来；10 分钟里超过 3 次就停下，显示“重新加载”。

**验证**：`flutter test` 605 条、`test/*.cjs` 14 个全过，analyze 没有 error。实机探针 `tool/windows_recovery_probe.dart`：画面丢失、页面进程、显卡进程、浏览器进程逐个弄崩，3.8 / 22.1 / 4.4 / 17.5 秒自己回来。`tool/windows_reminder_probe.dart`：错过的补上，到点的准时响。`tool/tools_memory_probe_test.dart`：上面那些真实接口的数字。正式版 4.14.0+29 已构建。
**没验证的**：麦克风和真实游戏；正式包没有用真实数据打开过；Windows 开着“请勿打扰”时通知弹不出来，只有她的声音。应用关着时不会响。git 没有提交（连同第 77 条）。
**坑**：几个 `flutter test` 不能同时跑，会抢 `build/unit_test_assets`。

## 79. 4.15.0：翻旧聊天、课表和作业、角色之间共用你的基本情况（2026-12-28 12:43）

**1. 翻旧聊天**（`history_recall.dart`）
- 你问起以前的事（“上次你推荐的那部电影叫什么”“昨天我们聊了什么”），她去全部聊天记录里把原话翻出来再答；没翻到就说想不起来，不编。平常说话不会触发。
- 搜索全在本机。只有你的用词没翻准时，才请语言模型猜几个词再翻一次，多等一秒左右，最多 2.5 秒。
- 关掉“长期记忆”时不翻。陪学模式里不翻。
- 顺带修了：“我们上一次说话是多久前”从来没写进去过，因为算间隔时把刚说的那句也算上了。

**2. 课表和作业**（`timetable_service.dart`、`timetable_import.dart`、`timetable_page.dart`，入口在「设置 - 你和她」）
- 导入：课表截图（文件或剪贴板）、粘贴文字、.ics、带表头的 .csv，认完先核对再存；也能手动加。前两种要发给识图 / 语言模型，后两种在本机读。
- 上课前提醒（默认 20 分钟）；上课时她不主动说话。作业在前一晚 8 点和截止前 2 小时各提醒一次。走的是第 78 条那套到点机制：应用没开着不会响。
- 聊天里说“英语作文周五中午交”“大物报告交了”会记下、勾掉，都能撤销（新动作 `add_homework`、`finish_homework`）。
- 默认的每节上课时间是常见的那种，和学校不一样要自己在页面上改。

**3. 角色之间共用基本情况**
- 只共用“基本情况”和“喜好”两类。话里提到你和某个角色之间的事、或者带角色名字的不共用。只在写提示词时现取，不抄一份；在一处改了、删了，记着同一句的角色跟着变。设置里可以关。

**验证**：`flutter test` 646 条、`test/*.cjs` 14 个全过，analyze 没有 error。真实接口（`tool/recall_timetable_probe_test.dart`，对话和课表都是编的）：4 句问旧事的，3 句答对，1 句本来就没有的她说想不起来；记作业、交作业、没说哪天交时反问，都对；一张 7 节课的仿教务系统截图全部认对，约 6 秒。两万条记录搜一遍 27 毫秒。实机（`tool/windows_timetable_probe.dart`）：上课前 12 分钟她在聊天里提醒了，两个页面显示正常。
**没验证的**：真实学校的课表截图和真实导出的 .ics；共用的基本情况只核对了提示词，没有用真实接口聊过；麦克风说出来的这类话。git 没有提交（连同第 77、78 条）。

## 80. 4.15.1：全面检查第 77～79 条的改动，修了 9 处（2026-12-28 13:43）

**会碰上的**
1. **年底说“1月8号交”记不上**：模型会把年份写成今年（真实接口里 2 句都这样），被当成已经过去。作业、提醒、日程都改成按最近的将来算（`ReminderService.fixYear`）。
2. **普通的话被当成在问旧事**：“周末去哪玩，你给个推荐”“今天我们聊点什么”会让她以为你在问以前说过的事，可能回“想不起来了”。拿 28 句日常话试，误判 14 句；改了判断规则，说法固定进测试。
3. **“记住我不吃香菜”没有共用**：这样记下的都在“其他”类，而共用只看“基本情况”“喜好”。现在按字面分类，以前记下的也算。
4. **没写周次的课放假了还会提醒**：填了开学日的，最多算到第 20 周（有课写了更后面的按那个算）。
5. **只剩一项作业时会勾错**：说“英语作业交了”会把“高数习题”勾掉。现在要对得上才勾。
6. **上课时工作陪伴还会主动说话**：“上课时不说话”漏了这一处。

**少见的**
7. 周次“1 - 16周”“1周-16周”“1-16周 单周”“单周”读错。
8. .ics 加到现有课表时，两边第一周不是同一天会错位；读不出课的 .ics 会被发给模型，和页面上写的“在本机读”不符。
9. 改作业截止时间后点撤销会把整项删掉；改完可能马上念一遍提醒。

**验证**：`flutter test` 680 条、`test/*.cjs` 14 个全过，analyze 没有 error。真实接口：15 句对话都对（含共用的忌口和专业、跨年的截止日期）；另一种样式的 PNG 课表截图，两个识图模型都 6 节全对。真实数据的副本（`tool/windows_startup_probe.dart` 新加的 `copy`，陪伴关着、不联网）：66 条聊天、7 个角色都在，没有报错，原文件校验值没变。
**没验证的**：真实学校的课表截图和真实导出的 .ics；麦克风；真实游戏。git 没有提交（连同第 77～79 条）。

## 81. 4.16.0：全屏、天气声、换白噪音、降显卡占用、托盘和说话键（2026-12-30）

**1. 全屏**：顶栏按钮或 F11 进出，Esc 退出；从最大化进去，退出后还是最大化。

**2. 最小化和点叉**
- 最小化一直留在任务栏。以前会缩进托盘，是因为任务栏自动隐藏时，铺满屏幕的编辑器被当成了全屏游戏，她就藏起来了。现在自己最小化的不再藏，编辑器、办公软件全屏也不算打游戏。
- 点叉进托盘；设置里关掉“点叉收进托盘”后，点叉就退出。

**3. 右下角弹窗全部去掉**（用户要求）：原生的通知代码也删了。作业、课程、定时提醒只由她开口说，出错只在窗口里提示。

**4. 声音**
- 白噪音五种都换成实地录音，90～115 秒，两圈之间交叉淡入淡出，没有接缝。
- 天气声（`weather_sound.dart`、`weather_ambience.dart`）：细雨、大雨、暴雨（偶尔闷雷）、晴天白天偶尔鸟叫、阴雾雪天的风、5～10 月晴夜虫鸣。处理成隔着窗户在屋里听的样子，放得很轻。她说话时变小；放白噪音、看剧、打游戏、小窗或窗口收起时不响。
- 顶栏有一键开关（喇叭图标），设置里有开关和音量。来源和许可在 `assets/ambience/CREDITS.md`。

**5. 语音输入**：麦克风挪到输入框旁边（聊天和陪学都有）。左右 Ctrl 都能按住说话：左 Ctrl 要单独按住 0.3 秒，Ctrl+C 这类不触发；打游戏时只认右 Ctrl。

**6. 显卡**：安静待着每秒 30 张，你在用别的窗口时 20 张，说话、做动作、动鼠标时照旧；窗口被整个盖住时不画。

**7. 发送按钮**：粉底白箭头，陪学里一样。

**验证**：`flutter test` 698 条、`test/*.cjs` 14 个全过，analyze 没有 error。实机探针 `tool/windows_shell_probe.dart`（全屏、最小化、托盘、被盖住、左 Ctrl、循环）全过。扬声器读数确认音量设置生效（`tool/windows_volume_probe.dart`）。显卡（最大化窗口）：动着时 39% @ 692 MHz，安静时 28% @ 470 MHz，折算工作量约少一半；盖住或收起时 0%。
**没验证的**：声音只有频谱和听音模型的评价，没有人耳听过，听音模型对“像不像在屋里”的判断前后不一；20 张那一档实机只量到夹着动作的平均数，靠页面测试确认；真人用左 Ctrl 说话、真实游戏。git 没有提交（连同第 77～80 条）。
**经验**：RTX 4060 会自己降频，只看占用百分比会误以为没省，要连频率或功耗一起看。雨声高频滤太多会听成风声、车流，要混进雨点打玻璃的声音。会话音量表读的是调音量之前的信号，要看设备那一个。

## 82. 4.16.1：托腮手肘不再滑，顶栏能调环境音音量（2026-12-30）

**1. 托腮、想事情、打瞌睡**（六个角色共 15 段全部重做，蕾姆站着没有这几段）
- 原因：手跟着头走，手肘是被手带着算出来的，只管住了高度，没管住左右前后，头一动手肘就在桌上拖；落肘、收肘时还会贴着桌面横扫约 8 厘米。
- 现在手肘钉死在一个点上，由身体、肩、头去迁就它（`tool/motion_author/stage.py` 的 `plant`）；落肘先在空中移到位再竖直放下，收肘反过来（`chin_way`），手从外侧绕到脸旁，不从脸前扫过。
- 温念想事情、温念和拉姆打瞌睡改成握拳撑脸：单手掌心朝上托下巴时，大拇指会先撞进下颌。
- `run()` 会打印 `SLIDE` 行，撑稳后横滑超过 2 毫米就记成问题。

**2. 环境音音量**：鼠标停在顶栏喇叭上，下面出来音量条，拖动马上听得到；在喇叭上滚滚轮也能调；拉到底就是关，再点喇叭回到原来的音量（`weather_sound_button.dart`）。

**验证**：在真实页面里播放、逐帧量撑桌的手肘，15 段左右最多动 1 毫米；同样的量法，旧动作抽查三段是 23、49、117 毫米。六个人正面抽帧看过，苏晚、夏柠、温念又从侧面和俯视看过。`flutter test` 699 条、`test/*.cjs` 14 个全过，analyze 没有 error。
**没验证的**：音量条只有组件测试和离屏渲染图，没在真实窗口里拖过。夏柠托腮、想事情各有 1～2 帧拇指碰到中指 2～3 毫米，改前就有。git 没有提交（连同第 77～81 条）。
**经验**：Flutter 的 `Slider` 在有高度上限的地方会撑满整个高度，放进浮层要自己给高度；测试窗口太矮时看不出来。

## 83. 猫尾巴不再抽搐（2026-12-30）

- **原因**：`room-scene.js` 里尾巴摆动写成“总时长 × 快慢”，她摸猫时快慢会变，相位就被总时长放大，应用开得越久抽得越厉害。苏晚、沈知意两间有猫的房间都有。
- **改法**：摆到哪了改成逐帧累加（`uWag`），快慢怎么变都连续；加了一条测试防止再写回去。
- **验证**：真实页面设成已开 30 分钟，摸猫过程逐帧量尾巴：旧版每步最多跳 10～28 像素、来回掉头 43～45 次；新版最多 1.2 像素、8 次。`flutter test` 699 条、`test/*.cjs` 14 个全过。
- 只改了页面脚本，当时应用开着，没有重新构建，把这个文件直接放进了 Release 的资源目录，重开应用生效；版本号仍是 4.16.1。git 没有提交。
- **经验**：周期动画的快慢会变时，不能写 `sin(时间 * 快慢)`，要累加相位；刚打开时看不出来，检查要把时间调到很久以后。

## 84. 4.17.0：林小满换成可以分发的模型（2026-12-30）

- **为什么换**：原来的模型（takamitsu_h 的 AVATER SAMPLE A カスタム）不让再分发。它本来就是 VRoid 官方样例 A 换了衣服，所以从样例 A 重做一个，脸、发型、体型不变。
- **做法**：VRoid Studio 里换自带空白款卫衣、百褶裙、运动鞋、短袜，体型不动，导出 VRM0.0；`tool/prepare_xiaoman.py` 上色（珊瑚红、奶白、藏青，胸前羽毛球和 SMASH!，背后 21 号），衣褶明暗用空白款自带的。头顶的红眼镜没有了。
- **动作**：骨骼长度和旧的一样，但整个人在原点上靠前 5.6 毫米、拇指初始角度略有不同，15 段全部按新模型重算。
- **许可**：官方条款允许改、免费再分发、商用，不能收费卖模型文件、不能标 CC0。来源见 `assets/models/CREDITS.md`。
- 头像、房间预览图重拍。旧模型备份在 `D:\AIClaude\备份与素材\模型原件\林小满旧_AVATER_SAMPLE_A_takamitsu_h.vrm`。
- **验证**：动作脚本查穿模，14 段没有报警；打游戏放下手机时有 2 帧袖子蹭桌沿 1.7 毫米，旧模型也有。15 段正面各抽 8 帧、喝奶茶又近看过；侧面抽帧用的是重算前的动作。`flutter test` 699 条、`test/*.cjs` 14 个全过。实机房间探针 `tool/windows_room_probe.dart` 第二次全程通过；第一次中途角色被切成小满而中断，代码里只有点界面才会切，没有重现。正式版已重新构建。
- **没做的**：夏柠、沈知意、温念还不能分发；旧模型还留在 git 历史里，公开仓库前要处理。地板上的人影没有重烘。git 没有提交。
- **经验**：红白正好在肩缝上换色，抬手时会扯成锯齿，换色线要往袖子里收一圈。Blender 的 VRM 插件只认 VRoid Hub 格式的许可链接，填别的网址会拒绝导入。VRoid 导出默认是 VRM1.0，要手动改成 0.0。

## 85. 4.18.0：夏柠换成可以分发的模型（2026-12-30）

- **做法**：底子是 VRoid 官方样例 O（原来是 131 厘米的孩子身材）。在 VRoid Studio 里调成 161 厘米的成年体型和脸型，手臂、手、肩、胯和旧模型相差不到 1 毫米，腿长 4 毫米；换自带空白款针织衫、百褶裙、连裤袜、乐福鞋，导出 VRM0.0。`tool/prepare_xianing.py` 上色：红毛衣、白衬衫、黑红格裙，胸前小白猫，头发压成蓝紫，把领口的蝴蝶结复制成一对红发带系在马尾根部。
- 和小满共用的上色、写许可、压缩部分挪到 `tool/vroid_dress.py`；小满重跑一遍，和现有文件逐字节一致。
- **动作**：座高 .350，右手静放处离杯子远 8 毫米，打瞌睡改成握拳撑脸（张开手掌时拇指会顶进下巴下面、胸口压进桌沿 9 毫米）。16 段全部重算。
- **裙子**：坐下时大腿外侧从裙子里顶出来，露一小块丝袜，调裙摆角度没用；上色脚本里把裙子盖住的那截腿往里收 1.2 厘米。
- 删掉 `vrm_viewer.html` 里只给旧夏柠模型补贴图的三段（材质名 `F00_002_*`，已没有模型用到）。
- **帧率恢复**：用户要求去掉 4.16.0 加的“安静时 30 张、在用别的窗口时 20 张”，现在一直按 60 张上限画（200 Hz 的屏上实际是 50，因为只能每 4 次刷新画一张）。收进托盘、最小化、被整个盖住时不画，游戏让路时 25 张，都没变。
- 头像、房间预览图重拍，`CREDITS.md` 更新。旧模型备份在 `D:\AIClaude\备份与素材\模型原件\夏柠旧_霜月秋香_リュミエ.vrm`。
- **验证**：查穿模的脚本剩四处提示，抽帧看都正常：开心时手擦过杯子 0.5 毫米（2 帧），开心和生气时手臂贴着身体，拿起和放下笔时各 1 帧手指压进笔 6 毫米。16 段正面或侧面各抽 8 帧，另看了背面和裙子两侧。`flutter test` 699 条、`test/*.cjs` 14 个全过。实机探针 `tool/windows_room_probe.dart` 全程通过：七个角色的房间各进两遍，每秒 49.5～50.1 张。正式版已重新构建。
- **没做的**：沈知意、温念还不能分发；旧模型还留在 git 历史里；地板上的人影没有重烘。git 没有提交。
- **经验**：`stance` 是脚的位置，手的静放位置是 `home`，改错了数值不会变。探针失败后 `flutter run` 不会自己退出，后台跑要套 `timeout`。

## 86. 4.19.0：沈知意、温念重捏，夏柠换脸，苏晚换装，全员衣服质感，修手腕手肘（2026-12-31 00:40）

- **沈知意、温念**：在 VRoid Studio 里从“新建”捏起，只用自带预设。沈知意：深棕长发、奶白短西装、黑高领、包臀裙、黑丝高跟，下巴后来磨圆了一点。温念：奶茶色齐肩发、猫耳、粉色针织开衫。**夏柠**：黑发、冷灰青眼、平静的脸，不戴眼镜；还是双马尾加红发带。
- **苏晚**：VRoid Studio 打不开 VRM 编辑，所以脸、银发、骨架留用原模型，身体和衣服在 VRoid 里新做，按骨头对位接过去（`tool/prepare_suwan.py`）。雾蓝短开衫、米白坑条内搭、高腰深色牛仔短裤（浅色翻边）、浅口鞋，皮肤调白。
- **衣服质感**：褶子、织纹、针织、绸面这些共用函数在 `tool/vroid_dress.py`；拉姆、蕾姆用 `tool/prepare_guests.py`。
- **招手时手腕断开**（苏晚、夏柠、温念）：`vrm_viewer.html` 的 `tuckSkin` 把袖子里的小臂收细，一直收到手腕，手和小臂就错开了。现在越靠近手腕收得越少。
- **托腮手肘悬空**（夏柠 20 毫米、小满 6～8 毫米）：`stage.py` 的 `elbow_low` 看不到袖子里的皮肤时一律按胳膊粗 26 毫米算，紧袖子弯起来其实更薄。改成照布的实际位置算，夏柠、小满的托腮、想事情（夏柠还有打瞌睡）重算。逐帧量过：六个有托腮动作的角色撑住时左右移动都不到 1 毫米。温念双手托腮时袖子压进桌面 3～7 毫米，靠页面的压布处理贴在桌面上，看不出来。蕾姆没有这类动作。
- 头像、房间预览图重拍，`CREDITS.md` 更新。原件和工程在 `D:\AIClaude\备份与素材\模型原件\`。
- **验证**：苏晚 15 段重算，只剩写字时 2 帧笔碰到手指 1.5 毫米；12 段正面、侧面各抽 6 帧，没看到穿模。`flutter analyze` 没有错误，`flutter test` 699 条、`test/*.cjs` 14 个全过。`tool/windows_room_probe.dart` 通过：七个房间各进两遍，每秒 49～50 张。第一遍没过，量纯色背景时只有 15.6 张，当时在同时渲染别的图；单独重跑就过了。正式版已重新构建。
- **没做的**：苏晚、拉姆、蕾姆分发前要补原作者署名；旧模型还留在 git 历史里；地板上的人影没有重烘。git 没有提交。
- **经验**：拿紧身连体衣的布裁短裤，怎么调都像贴在腿上，两版都被否；VRoid“新建”里的“及膝短裤”模板才有真裤子的立体版型。模板里透明的地方颜色是黑的，重画贴图时要保留原来的透明度。裤线两边的点叠在一起、朝向不同，往外撑时要合并朝向，不然会裂开。跑帧率探针时别同时渲染。

## 87. 4.19.1：袖口手腕、苏晚鞋袜、伸懒腰、拿笔、翻书、窗帘（2026-12-31）

- **手腕**：苏晚的袖口原来只在贴图上挖断，边是锯齿，改成网格真的切齐、往里收一圈（`prepare_suwan.py` 的 `cut`）。小满、温念的袖口是喇叭筒，击掌时手腕像细棍插在筒里：`vroid_dress.py` 加了 `cuff`，把罗纹口收到贴着手腕（沈知意的西装袖口也收窄一点）；`vrm_viewer.html` 的 `tuckSkin` 不再收细离手掌 5 厘米以内的小臂，5～11 厘米逐渐收。
- **苏晚**：乐福鞋，米白坑条及膝袜（拿小腿的形状往外放 1.6 毫米做的，不是连体衣的布，那个松得像靴子）。
- **伸懒腰**（七人共用）：重写。两手握松拳收到肩边，往斜上方撑直成 V 形，后仰，左右抻，松手从两边落下。试过两手在头顶交扣，被用户否了两次：头大肩窄，胳膊不是手肘外翻就是夹住脸。
- **拿笔**（苏晚、夏柠、沈知意）：笔平时的朝向改了，捏起来后笔尾抬五十来度就进虎口，1.1 秒转完，不碰手指。原来要在 0.3 秒里甩一百多度，像自己飞进手里。
- **夏柠翻书**：手改成在书外侧捏页角，跟着纸面转，快放平时松手让纸自己落。
- **窗帘**：苏晚、小满、温念的厚帘原来直接穿过窗台和花盆，改成从窗台前面垂下来，只重烘窗帘这一组（`tool/room_author/pack_group.py`）。纱帘按前面还有多少空来限制飘动（`room-scene.js` 的 `hangSheer`），不再从厚帘里戳出来。
- 头像、七张房间预览图重拍，`CREDITS.md` 更新。
- **验证**：七人伸懒腰、三人写字、夏柠翻书重算后自动检查都是零穿模，正面侧面抽帧看过；七个房间的窗帘白天各看三个时刻。`flutter analyze` 没有错误，`flutter test` 699 条、`test/*.cjs` 14 个全过。`tool/windows_room_probe.dart` 通过，七个房间各进两遍，每秒 49～50 张。正式版已重新构建。
- **没做的**：苏晚、拉姆、蕾姆分发前要补原作者署名；旧模型还留在 git 历史里；地板上的人影没有重烘；墙上的窗帘影子还是旧的。git 没有提交。
- **经验**：`rig.py` 的 `armik` 手伸远时会自动送肩膀，手臂反而更弯；要让胳膊伸直，目标得放到臂长的 1.03 倍以上。动作脚本只算某一段时，道具要在开头就摆好（`PENS` 的 `setup`），不然查的是旧位置。

## 88. 4.20.0 → 4.20.1：接入百炼、火山、豆包语音 12 月的新模型（2026-12-31）

- **查了什么**：百炼《模型上架与更新》《模型价格》《已下架的免费额度》，火山方舟《模型发布公告》《免费推理额度》，豆包语音《产品动态》《实时语音识别》，加上三家控制台里账号的实际余额。用户同意后开通了方舟的三个模型，打开了百炼两个千问 4 代语音的「用完即停」。
- **聊天、看图**：只加进「自动」，手动列表没变长。

| 新接入 | 免费额度 | 到期 | 用完 | 首字 | 看图一句 |
|---|---|---|---|---|---|
| 百炼 `deepseek-v4.1-flash-1017` | 100 万 | 2027-01-17 | 自动停 | 0.6～1.4 秒，有一次 3.0 | 2.7 秒 |
| 百炼 `kimi-k3.1-pro` | 100 万 | 2027-02-02 | 自动停 | 1.1～1.7 秒 | 4.2 秒 |
| 方舟 `deepseek-v4-1-flash-261214` | 50 万 | 没写 | 会扣费 | 1.0～2.1 秒 | 1.6 秒 |
| 方舟 `deepseek-v4-1-flash-economy-261214` | 50 万 | 没写 | 会扣费 | 0.9～4.5 秒 | 1.9 秒 |
| 方舟 `kimi-k3-2-flash-261221` | 50 万 | 没写 | 会扣费 | 1.4～1.7 秒 | 2.1 秒 |

  聊天先用百炼最早到期的，方舟留在后面；看图先用 1017，再用方舟的 DeepSeek（比原来排第一的豆包 lite 2.8 秒快）。会扣费的只用到九成就换。原来的主力 `deepseek-v4.1-flash-1214` 只剩约 3 万，所以这次很要紧。
- **语音识别**：顺序是千问 4 代 → 豆包 2.5 → Paraformer → MiMo。
  - 千问流式识别 4.0（`qwen-audio-4-asr-streaming`，10 小时，到 2027-03-31）：安静和有噪声时都最准，说完约 0.3 秒出字。要带 `intermediate_result_enabled: true`；它偶尔给整句加引号，`cleanTranscript` 去掉了。
  - 豆包识别 2.5（`seed-asr-realtime-2.5-261225`）替换 2.0，用同一份额度（还剩 19 小时多）。换成了官方新的 Realtime 协议，整个 `doubao_asr.dart` 重写。
  - **Paraformer 加了回来**：4.20.0 按官方公告以为它的免费额度下架了，删掉它是错的；用户账号里它还是每月 1 号重发 10 小时、用完自动停。
- **语音合成**：千问语音 4.0（`qwen-audio-4-tts`，约 4400 字，到 2027-03-31，`lib/data/qwen4_tts.dart`）只在「自动」里，千问实时语音到期、用完或太慢时由它用同一段录音顶上，声音不变。七个人的音色启动后在后台做好。
- **额度表按控制台校准**：数字 = 控制台剩余 + 本机已记的用量。本机原来记的对话用量只有实际的四分之一，因为探针用掉的不会记进去。
- **看了没接**：`qwen-audio-4-live`（自己听、自己想、自己说，会绕开人设和记忆）；`glm-5.4`（百炼上关不掉思考）；其余多是生图、生视频。方舟还有 GLM-5.3-Flash、DeepSeek-V4-Pro 等各 50 万没开通。
- **验证**：真实接口测了上面每个模型的聊天和看图、四个识别的“测试连接”和错误密钥的提示；`flutter analyze` 没有错误，`flutter test` 707 条、`test/*.cjs` 14 个全过；正式版已重新构建。识别用的是合成语音加人造噪声，没用真实麦克风试过。
- **经验**：
  - 查免费以账号控制台为准，官方公告和价目表只能当线索。
  - 热词给多了会误伤：豆包 2.5 的热词强度开到 3，会把“文件”听成“温念”、“下午”听成“小满”，还会凭空加名字。现在强度用 1，而且只在游戏陪伴里给。测热词必须同时测不带名字的话，只测喊名字会以为越强越好。
  - 豆包 2.5 约百分之一的句子到时间还没定稿，只有半句。这时要报错让 MiMo 整句重认，不能把半句交出去。
  - Kimi 关思考时只认 `temperature: 0.6`，给别的直接报 400（`LlmProvider.fixedTemperature`）。
  - 刚复刻好的 `qwen-audio-4-tts` 音色，第一句要 1.6～5.7 秒才出声，要提前做好；它不支持设计音色，只能拿录音复刻。

## 89. 4.20.2：苏晚鬓发、三条白噪音、模型全部可选（2026-12-31）

- **苏晚的头发**：右侧两束鬓发比“长发”的门槛（30 厘米）短一点，没有任何约束，平时坐着就扎进外套最深 5 厘米、两百多个点。`vrm_viewer.html` 的 `guardHair` 给这种刚好垂到肩膀的头发加了界线：按衣服真实表面挡在外面（`clothFront`），肩膀抬起、前送时跟着挪，发片靠身体的一面先压平（`strandDepth`），再加约 40 毫秒平滑。现在坐着只在个别时刻有 1～4 毫米，发梢不颤。林小满的鬓发也用上了，其余五人没变。每帧多约 0.6 毫秒。
- **白噪音**：用户说除了海浪、森林都不行。查出来是旧的三条被混音、压缩得没有起伏（1～3 dB，海浪、森林是 12～17 dB），雨声高频太多像电流声，咖啡馆是闷的单声道，壁炉听着像冰雹。换成 Freesound 上 CC0 的单条立体声实录，来源见 `assets/ambience/CREDITS.md`。按天气自动响的雨声没动。
- **模型列表**：语言、识图各 13 个，语音 5 个，语音输入 4 个，全都能手动选（以前有几个只在「自动」里）。每个模型的说明里写上免费额度估计还剩多少、哪天到期。这个数是控制台核对过的余额减去本机用量，不和平台同步；手动选的用完不会自动换。
- **验证**：苏晚七个动作多角度抽帧，连续播放时逐帧量穿插和抖动；其余六人正面、两侧各看过。声音只有频谱和听音模型的评价，没有人耳听过。
- **经验**：背景音要有自然起伏才像真的，响度压平以后什么都像噪声。约束的界线在边缘不能突然断掉，否则发梢滑过去会抖。

## 90. 中英文 README 重写、模型署名补全、发布到公开仓库（2026-12-31）

- **README**：`README.md`、`README_EN.md` 按 4.20.2 重写，配图在 `docs/images/`（七个房间，`tool/room_shots.py` 出的图）。
- **署名**：苏晚、拉姆、蕾姆的原模型都是 VRoid Hub 的 Mijuuri 做的，许可要求署名，已写进 README 和 `assets/models/CREDITS.md`。
- **公开的历史里没有不能分发的模型**：本机原来的提交 `a4bc4f7` 带着四个不能再分发的旧模型，没有推送，留在本机分支 `local-old-models`。`dev_cf` 改从它的上一个提交接着走。**`local-old-models` 不要推送。**
- **没进仓库的**：`Mma Kick.fbx`（Mixamo 原件，不能单独分发）、`tool/` 里的演示视频。

## 91. 实机演示视频（2026-12-31）

- `docs/demo.mp4`（67 秒，有声音，中英字幕）和 README 里会动的预览图 `docs/images/demo.webp`。画面、回复、语音都是真实应用录的，剪掉了加载和停顿；夏柠、温念两段取自另一遍录制。
- **怎么录的**：`tool/record_demo/`。`main.dart` 用空的临时数据启动真实应用，只从设置里带密钥、模型选择和音色，不带聊天、记忆和个人信息；`record.py` 用 ffmpeg 的 `gfxcapture` 只录应用窗口；`app_audio.cpp` 只收指定进程的声音。录完要重新构建正式版（已构建）。
- **经验**：她的声音由 WebView 的进程播放，按应用进程收不到，要对着 `msedgewebview2.exe` 单独收一路。录制时用的额度不会记进应用的本机记账。
- GitHub 的文件页不能播放 9 MB 的视频，只给下载，所以 README 里“看完整演示”指向 jsDelivr（用 fastly 域名，国内比 cdn 域名快很多；链接里写死了提交编号，换视频要一起改）。
- 第一版垫了应用自带的壁炉声，用户听着像下雨、和窗外天气对不上，已去掉，只留她的声音。应用里的壁炉声本身没动。

## 92. 苏晚换装、林小满加太阳镜（2026-12-31 20:40）

- **苏晚**：驼色长大衣、黑色坑条 V 领针织、米白锥形西裤、金扣黑皮带、细金链、黑色高跟短靴。衣服在 VRoid Studio 里用自带模板做（`suwan_coat.vroid`，在 `备份与素材\模型原件\`），`tool/prepare_suwan.py` 接到原来的脸和头发上并上色；最后一个参数可换配色 `camel` / `cream` / `char`。15 段坐姿动作按新衣服重算过。
- **林小满**：珊瑚红太阳镜推在头顶（`xiaoman_glasses.vroid`，`tool/prepare_xiaoman.py` 的 `sunglasses`）。身体没变，动作不用重算。
- **长外套的手**：站姿动作是照紧身身形做的，垂着的手会没进衣摆。`vrm_viewer.html` 的 `COAT_ARMS` 按衣摆宽度把手臂撑开；只对盖过胯 30 厘米以上的上衣、站着时生效，目前只有苏晚。
- **教训**：
  - 腋下一圈白印是轮廓光（布面拉伸后法线偏了），不是贴图。下次先逐层关掉（贴图、凹凸、轮廓光、阴影）定位，别先改贴图。
  - 大衣前襟比腿鼓出四五厘米，坐下就会立起来戳穿桌面；要收到贴腿，并且和裤子用同一套骨骼权重，不然抬腿时裤子会顶出来。
  - VRoid 的模板卡片要双击才选中；窗口最大化时导出按钮会被系统的窗口布局弹层挡住，把窗口缩小再点。
- **裤筒太宽（同日返工）**：用户指出裤筒太宽、两条裤腿互相穿。VRoid 的西裤模板裤筒是腿的三倍宽，`taper` 照腿的中心线收成锥形，裤脚停在脚踝；大衣两侧和后片也从伞形收成直身，坐下不再穿过椅面；被大衣盖住的裤子一律压到大衣以内。**教训**：换下装要专门看桌子底下和椅子背后，只看上半身会漏。
- 头像、房间预览图、README 配图已重拍。`docs/demo.mp4` 里还是旧衣服，没有重录。
- 验证：`flutter test` 725 条、`test/*.cjs` 14 个全过，正式版已构建。没有提交 git。

## 93. 4.21.0：桌宠重做、番茄钟跨角色、转场与按键、全部文案重写（2026-12-31）

- **托盘右键点不开**：没能直接复现，按查到的三个原因改：桌宠窗口压在右下角托盘弹出区上抢点击；菜单挂在主窗口上，主窗口隐藏时菜单跟着消失；菜单开着再点会失败。现在托盘归一个独立的隐藏窗口，鼠标在任务栏和托盘弹出区时桌宠不接点击。
- **桌宠**：默认约 6 厘米高（用户嫌 2 厘米太小），2～15 厘米可调（滚轮、悬停按钮、右键或托盘菜单、设置）。按住身体拖动，空白处点击穿透，位置按脚下那一点记，靠近屏幕顶边时按钮换到脚下。布局算法在 `pet_layout.dart`。
- **番茄钟**：计时和目标不再按角色分开存，换角色、切桌宠都接着走，桌宠头顶显示剩余时间。对话仍按角色分开。
- **打开设置时闪一下**：页面本身透明，底色画在应用最底层，要等主页被移走才露出来。`SoftPageRoute` 现在带着底色一起淡入；首帧的重活放在动画开始之前；不再因为打开子页面切换模糊（那会重建整个聊天区）。
- **启动时闪静态壁纸**：有 3D 房间时 2D 背景先不显示，房间加载失败才露出来（`viewer.html?room=1`）。
- **按键**：`PressScale` 弹簧按压、按下时圆角变形、分段滑块滑动切换、图标切换过渡。
- **文案**：界面、设置说明、陪学台词和两份 README 全部重写，按正式软件的写法，只说功能和限制，不安慰、不抒情。陪学和聊天提示词里也禁掉“慢慢来”“允许自己休息”这类套话。
- **顺手修的**：小窗里陪学面板不占位置，会让整个界面点不动；大窗口和桌宠快速来回切，房间会留在桌宠里。
- **教训**：转场要逐帧截图看亮度变化，只看帧耗时发现不了底色突跳。`Stack` 里只要有一个不定位的零尺寸子项，整层就缩成零、收不到点击。
- 验证：`flutter test` 732 条、`test/*.cjs` 14 个全过；实机逐帧看了启动和打开设置，用真实鼠标测了桌宠的拖动、滚轮、菜单、输入框，计时换角色后不断。正式版已构建，没有提交 git。

## 94. 4.21.1：站立待机和道谢重做（2026-12-31 23:55）

- **站立待机**：不再用动捕片段（男演员录的，岔脚、屈膝、架着胳膊）。新文件 `assets/web/js/stand-motion.js` 在页面里按每个模型的身材和衣服宽度现算：两脚并拢、重心在两腿间慢慢换、手搭在大腿侧前方，脚用 IK 钉住。自己导入的模型也适用。动作名前缀 `s:`，每人的站法在 `STYLES`。
- **道谢**：站着是双手叠在身前、欠身、起来歪头；坐着是手留在原处，只欠上身。原来按胸口的那版手会陷进衣服里，不再用。
- **站立小动作**：开心、低落、左右看看换成同一套站姿的新版，加了“双手叠在身前站一会儿”。其余动捕手势站着做时，腿脚也改用她自己的站姿；站立开场招呼改用 `g:greeting`。
- **教训**：
  - three 的动画混合器只写数值变了的骨骼。采样时改过骨骼再采下一帧，没变的那根会在改过的值上再改一遍，表现为胯突跳、蹲下。采下一帧前要先放回原样。
  - 后台分段生成动作，让出主线程时要放回“此刻”的姿势，不是开始时存的那个；否则期间换了动作，不变的骨骼会停在旧姿势上。
  - 长外套撑手臂那一步（`COAT_ARMS`）会把叠在身前的手推散，`s:` 动作期间关掉。
  - 换了招呼片段，击掌的取帧时刻要跟着挪（`clip.userData.shift`）。
- 验证：七个角色正面、侧后、手部特写抽帧，坐姿道谢在各自房间抽帧；脚滑动小于 2 毫米，首尾无缝。`flutter test` 732 条、`test/*.cjs` 15 个（新增 `stand_motion_test.cjs`）全过。正式版已构建，没有提交 git。

## 95. 4.21.2：站立动作全部重做（2027-01-01 00:55）

- **起因**：用户看过 4.21.1 后说打哈欠“那么扭曲”、站立“也太怪”，要求全面检修。逐个抽帧确认：待机两手贴在大腿前、手背朝前、左右完全对称；站着用的十几个动捕手势（男演员录的）甩胳膊、扭身背对，几乎都不合适。
- **待机**：身子侧过去几度、脸朝着你，重心落在一条腿上。手按角色分：苏晚、温念、蕾姆双手叠在身前；小满背着手；夏柠、沈知意、拉姆一手垂着、一手扶着手臂。
- **动作**：站着时的全部动作（打哈欠、想事情、摊手、笑、飞吻、欢呼、敬礼、叉腰、鼓掌、鞠躬、挥手等）都改在 `stand-motion.js` 里按身材现算，动捕只留给坐姿和退回时用。手的位置在 `POSES`，每段的时间安排在 `CLIPS`；打哈欠张嘴闭眼、笑时眯眼由 `StandMotion.face` 给。
- **教训**：
  - 站姿怪主要怪在对称和手背朝前，只把动捕换成 IK 不够。
  - 横在身前的小臂要按肚子和衣服的厚度往前让，否则整条陷进身体，只露一只手。
  - 贴脸的手远看没问题，近看才发现低了两三厘米，要拉近看脸部特写。
  - 击掌从招呼片段的中途接入，手一下子甩起来（4.5 米/秒）；改从刚离手的一刻接（`clip.userData.start`），降到 2.6 米/秒。
- 验证：七个角色每个动作抽帧，部分动作加看过渡、侧面和脸部近景；真实播放时脚滑动不超过 0.1 毫米。`flutter test` 732 条、`test/*.cjs` 167 条全过，正式版已构建，没有提交 git。

## 96. 提交 4.21.2 并发布 Windows 安装包（2027-01-01）

- 按用户要求把第 92～95 条的改动一起提交，推送到 GitHub 和 Gitee 的 `master`，标签 `version_4.21.2`。旧的演示 mp4 和 `Mma Kick.fbx` 没有提交。
- 安装包放在 GitHub 发布页（<https://github.com/chengfang77777-cell/ai-girlfriend/releases/tag/version_4.21.2>），是免安装的 zip，内含 VC++ 运行库和模型署名文件；不放进仓库。README 中英文版的安装说明同步更新。
- **发布前要查**：`lib/core/secrets.dart` 不在仓库里但会编进程序，打包前要确认里面是空的；发布目录里的模型要和仓库里的一致，不能混进不可分发的旧模型。

## 97. 4.21.3：节假日、麦克风、日志隐私、陪学记忆（2027-01-01 14:10）

- **节假日**：新文件 `holidays.dart`，2026、2027 年照国务院通知写（含调休），没公布的年份只认法定节日当天。她的作息、聊天情境和你的课表提醒都从这里查；寒暑假按春节前三周到元宵后、7 月 8 日到 8 月底估算，四个学生角色另有一张假期作息。**每年 11 月左右要往 `_official` 和 `_makeup` 里加下一年的安排。**
- **麦克风没声音**：按键说话录到的全是静音时不等识别，当场让角色开口提醒（`voice_trouble.dart`，同一问题最多说两遍，不进聊天记录、不弹系统通知）。设置的「声音」里新增麦克风选择和音量测试（`mic_tile.dart`）。
- **日志**：`voice.log` 只记字数，不记说话内容；启动时把旧日志里的原话去掉。
- **陪学**：对话攒着，安静 60 秒、收起陪学或下次启动时整理进长期记忆，“记住……”和日程当场记；陪学时也能用到已有记忆、日程和课表。语音也改成话音刚落就开始想。
- **教训**：
  - waveIn 的设备序号会随拔插变，要用 `DRV_QUERYFUNCTIONINSTANCEID` 取到的端点编号存设置。
  - `functiondiscoverykeys_devpkey.h` 必须放在 `mmdeviceapi.h` 后面。
  - 构建和运行写在同一条命令里时要用 `&&`：构建失败后误运行了上次留下的旧探针。
- 验证：`flutter test` 760 条、`test/*.cjs` 167 条全过，`flutter analyze` 无 error；实机列出 4 个麦克风，并能按设备打开笔记本自带的那个。没有在真实窗口里走一遍，陪学的提速和角色开口提醒只在测试里验证过。正式版已构建，没有提交 git。


## 98. 4.22.0：贴图显存降到四分之一、静坐姿势按角色区分、小满粉色美甲（2027-01-01 16:00）

- **省显存**：人物和房间的贴图在加载时用显卡现压成 BC7（`assets/web/js/gpu-textures.js`），安装包不变大，自己导入的模型也生效；显卡不支持、尺寸不合适、压失败时用原图。苏晚房间实测显卡专用显存 872 → 642 MB，贴图本身 312 → 78 MB。七个角色都量了压缩前后的画面差（平均差多在 1/255 左右，差得多的像素不到 1%，拉姆那间是壁炉火苗在动）；苏晚、拉姆的对比图肉眼看不出差别。
  - 又小又带透明边的贴图（睫毛、眼线、眉毛）压了会发毛，保留原样。
  - 更新后第一次打开要多花约 3 秒编译着色器，之后有缓存，加载约 1.7 秒。
- **静坐姿势**：苏晚两手相叠，小满撑着桌沿前倾，夏柠右手搭在左小臂上，沈知意一手侧放，温念两手蜷着并排，拉姆手腕交叠，蕾姆两手叠在围裙前。在 `room_<id>.py` 的 `rest` 里改。
  - 每段动作都从静坐姿势起、回到静坐姿势，所以改 `rest` 后**这个角色的全部动作都要重算**。这次 108 段已全部重算。
  - 两手相叠时，下面那只手要动，上面那只会先让开（`stage.py` 的 `yielding`）。
- **小满**：粉色甲油，写在 `tool/prepare_xiaoman.py` 的 `nails`；现用模型只替换了指甲那一块贴图。
- **教训**：Windows 的着色器编译器对循环里的函数调用很敏感，同一段逻辑换写法，编译时间从 11 秒到 2 秒不等，还可能直接编译失败；两拨颜色要放在一个循环里算。
- 房间贴图里烘焙的日光影子还是按旧坐姿算的，没有重新烘焙。
- 验证：`flutter test` 760 条、`test/*.cjs` 172 条全过，`flutter analyze` 无 error；七个房间在后台页面里验证了静坐全程、拿放杯子、击掌、休息后唤醒、切换到夜晚。没有在应用的真实窗口里走一遍。正式版已构建，没有提交 git。


## 99. 4.22.0：五个人的静坐姿势重做，小臂和手肘真正落在桌上（2027-01-01 17:20）

- **问题**：上一版里苏晚、夏柠、沈知意、温念、拉姆的手肘都吊在桌沿外面，只有手掌搭着桌子，看着悬空、发累。坐直时肩膀离桌面 23 厘米，上臂只有 21 厘米左右，手肘本来就够不到桌面，只换手型没有用。
- **改法**：静坐时身体靠向桌子，整条小臂搁在桌上，手肘钉在原处不滑。苏晚两臂交叠趴着，夏柠一手按着笔记本、一手横放，沈知意斜靠着、手搁在酒杯边，温念两手叠着趴低一点，拉姆抱着胳膊趴在桌上。蕾姆和小满没动。
  - 靠多少在 `room_<id>.py` 的 `rest.body` 里调，手臂怎么放在 `L`、`R` 里调；改了要重算这个角色的全部动作。
  - 拍手、伸懒腰、写字、翻书、托腮、摸猫这些先坐起来再做（`stage.py` 的 `UPRIGHT`），喝东西、招手、看窗外就靠着桌子做。
  - 拉姆托腮和想事情改用左手，右手平时搭在左臂上。
- 坐在桌边时，听你说话不再把上身往前凑（`vrm_viewer.html`），不然小臂会陷进桌面约 1 厘米；侧头、点头照旧。
- 验证：五个人 79 段动作全部重算并逐段查碰撞，抽帧看了静坐全程（正面、侧面）、喝东西、托腮、写字、翻书、摸猫、打瞌睡、伸懒腰、拍手、招手、击掌、休息后唤醒、切到夜晚。还剩几处约 1 厘米的轻微接触：苏晚、夏柠抱胳膊时食指尖压进袖子，苏晚合掌，沈知意托腮时衣服挨着桌沿、招手起落时肘部各 1 帧。`flutter test` 760 条、`test/*.cjs` 172 条全过，analyze 无 error，正式版已构建。没有在应用的真实窗口里走一遍，没有提交 git。


## 100. 4.22.0：苏晚、夏柠、沈知意、温念的坐姿改成坐直、双手分开放桌上（2027-01-01 21:44）

- **经过**：先照拉姆的样子做成趴在桌上、两手相叠，用户看了觉得“弓在一起”“整个人萎缩着”，要求舒展一点、双手张开放在桌上。现在是最终版，取代第 99 条里这四个人的坐姿。拉姆、蕾姆、小满没动。
- **坐姿**（`room_<id>.py` 的 `rest`）：上身前倾从二十多度收到 5～9 度，肩膀往后打开，两手分开平放，小臂前半截搭在桌沿上。苏晚左手斜放在稿纸上，夏柠坐得最直、左手按着笔记本，沈知意右手在酒杯旁（左臂后来改成横放，见第 101 条），温念歪着头、两手摊开。
- **`stage.py`**：有 `body` 的人也能用 `flat`（手肘不钉在桌上）；`back_off='R'` 让右手先收回桌沿再抬，不从杯子上扫过去；`rest` 里的 `out_r` 让静坐时右手往外挪，不碰杯子；`chin_lift` 放下托腮的手时多抬一点。托腮、想事情时另一条小臂横放在桌上（`chin_rest`），沈知意用左手托腮，酒杯往外挪了 2 厘米多。
- **温念的开衫**：胳膊往前抬时，肩前会露出里面的白内搭。`prepare_wennian.py` 把肩前的内搭和皮肤往里收，被开衫盖住的几片去掉。`iyashi.vrm` 只替换了这几段几何数据，贴图没动。
- **教训**：手肘要落到桌面就得大幅前倾，看着就是缩着的。坐直时让小臂搭在桌沿、手平放，既不悬空也不弓背。
- 验证：四个人 63 段全部重算并逐段查碰撞，正面、左侧、右侧各抽 7 帧，可疑处拍近景。还剩的轻微接触：苏晚、夏柠抱胳膊时指尖压着袖子约 10 毫米，苏晚合掌时掌根约 5 毫米，沈知意手托到脸上的一瞬间约 7 毫米、拇指贴着高领约 10 毫米，夏柠和沈知意的手擦过笔 1～2 帧（最多 3 毫米），温念喝东西时袖子过桌沿。击掌、休息后叫醒、切夜晚流程正常；`flutter test` 760 条、`test/*.cjs` 172 条全过，analyze 无 error，正式版已构建并核对过产物。没有在应用的真实窗口里走一遍，没有提交 git。


## 101. 4.22.0：沈知意左臂横放，夏柠翻书重做，温念换内搭、不再举手欢呼（2027-01-01 22:30）

- **沈知意**：左小臂连手肘横过来平放在桌上，右手仍在酒杯旁。身体前倾 15 度、左肩放低一点，手肘刚好落到桌面。`stage.py` 支持一只手 `fore`（小臂落桌）、另一只 `flat`。16 段全部重算。
- **夏柠翻书**（`room_xianing.py` 的 `read`）：原来的书页是一块不会弯的硬板，由左手捏着来回翻。现在右手从外侧捏起纸边带过书脊，松手后纸自己落下；左手先让开，落平了再按上去；看一会儿再翻下一页。`room-scene.js` 的 `turningPage` 按翻动的进度把纸弯起来（`pageCurve`），两面直接用桌上那本书的贴图，平躺时和书一模一样，所以能一直往后翻。动作脚本里的 `page_at` 和它是同一个算法，要改得一起改。
- **温念内搭**：原来整片奶白，夜里灯光一暖就和皮肤一个颜色。换成白底可可色横条纹的圆领针织衫，领口抬高，胸前的褶皱明暗减弱。`iyashi.vrm` 只换了内搭的颜色和起伏两张贴图，以及暗部颜色。
- **温念的动作**：`cheer`（握拳举过头）在聊天和拍照里都换成双手合在胸前的开心动作（`vrm_viewer.html` 的 `QUIET_ACTIONS`），提示词和拍照页也不给她列这一项（`Character.canCheer`）。别的角色不变。
- **教训**：捏纸时拇指在手的侧面，不在掌心那边。手要跟着纸边的倾角转，纸边拖在后面、纸背拱起来，手才不用拧过头，也不会穿过纸面。`flutter analyze` 这次漏报了一个空值错误，是测试编译不过才发现的；以后用 `dart analyze lib test` 再核一遍。
- 验证：沈知意 16 段和翻书重新查碰撞，正面、左侧抽帧，翻书拍了白天夜晚和手部近景；温念看了坐着、伸懒腰、站立、白天夜晚。剩下的轻微接触：沈知意托腮时手贴脸约 7 毫米、拇指贴着高领约 10 毫米，手擦过笔 1 帧。三个人的击掌、休息后叫醒、切夜晚正常；`flutter test` 761 条、`test/*.cjs` 174 条全过，`dart analyze` 无 error。正式版已构建（2027-01-01 22:54），产物里的页面、模型、房间共 400 个文件与源文件一致。没有在应用的真实窗口里走一遍，没有提交 git。


## 102. 4.22.0：夏柠翻书重写，只用左手，不再一顿一顿（2027-01-02）

- **经过**：用户先说翻书“太僵硬了，跟机器人一样”，改成右手翻、左手接以后，又要求“只用左手去翻书比较正常”。现在是最终版，第 101 条里翻书的动作和弯曲算法以这条为准。
- **僵硬的原因**：进度用 `track` 写，它每到一个关键点就停一下，翻一页纸的速度中途两次归零；手捏成圈整只转，松手后先刹停再往回收，两次翻页一模一样。
- **动作**（`room_xianing.py` 的 `Turn`、`holding_page`、`read`）：右手一直搁在桌上。左手从左页伸到右页靠自己这边的纸角，食指在上、拇指从底下挑起来，掌心朝下带过书脊；松手后往自己这边让开，纸飘落，再按上去抹平。第二次先捏着纸角把剩下两行看完再翻，比第一次快。看书时眼睛按行移动，头随左右页转。
- **纸**（`room-scene.js` 的 `pageCurve`、`turningPage`）：除了翻几成，还有“弯多少”和“斜多少”，逐帧记在 motion.json 书页那一行的缩放里（1 = 不弯、不斜）。挑起时纸边领先，飘落时纸边拖在后面。`page_at` 是同一个算法，要改得一起改。
- **`rig.py` 新增 `flow`**：一口气经过所有关键点、中间不停。连贯的动作用 `flow`，要停住才用 `track`。
- **教训**：书在哪只手边，就用哪只手翻，另一只手跨过身体去够会很别扭。捏纸用拇指肚贴着食指侧面（`side_pinch`）；纸角刚翘起时手不能完全跟着纸转，不然掌心朝外翻。
- 验证：翻书查碰撞 0 问题；逐帧算纸和手，只有捏着的指肚压进纸 1～3 毫米，松手以后两只手都不碰纸。看了正面、她自己的视角、手部近景和夜晚，录了整段 30 帧视频。击掌、休息后叫醒、切夜晚正常。新增一条测试：纸翻起来后中途不能停。`flutter test` 761 条、`test/*.cjs` 175 条全过，`dart analyze` 无 error。正式版已构建，页面、模型、房间共 400 个文件与源文件一致。没有在应用的真实窗口里走一遍，没有提交 git。


## 103. 认出百炼新的“免费额度用完”提示，备用模型会往后轮（2027-01-02 17:40）

- **经过**：用户收到阿里云短信，说 `deepseek-v4.1-flash-1214` 的免费额度用完了。设置里显示的约 56 万是 10 月版 `deepseek-v4.1-flash-1017` 的，两个模型分开算，显示没有错。
- **查到的问题**
  - 百炼兼容接口现在返回 403、错误码 `insufficient_quota`、说明 `Free quota exhausted…"use free tier only"…`，不再是 `AllocationQuota.FreeTierOnly`。应用认不出来，当成“密钥无效”，轮到它时不会自动换下一个，只会报错。
  - 主力卡住时的备用固定是排在最前面的那个模型。它用完以后，就等于没有备用了，重启也一样。
- **改法**：`llm_provider.dart` 新增 `isFreeTierExhausted`，新旧写法都认，聊天、看图、语音合成、语音识别共用；`chat_provider.dart` 的备用改成每次现挑第一个还免费的，当场用完就由下一个接着答。
- **验证**：真实接口（设置的副本）：1214 被拒、没扣费，“测试连接”说的是额度用完；主力是 1214 时，同一句话由 Kimi K3.1 Pro 答完；备用从 1214 换到 Kimi。`flutter test` 762 条全过（新增 1 条、补强 1 条），`dart analyze lib test` 无 error。
- **没验证**：语音合成、识别的新写法没有真实遇到过，只是一起认上了；百炼命令行的控制台登录过期，没能核对其他模型的实际余额。
- **没做**：应用开着，正式版还没重新构建。没有提交 git。
- **教训**：靠服务端的错误码做判断，对方改了写法就会悄悄失效；额度真用完时，要用真实返回再核对一遍。

## 104. 小满拿手机重做，七个房间的窗外换成实景（2027-01-02 18:33）

- **小满打游戏（`sit_game`）**：原来手指穿进手机、两手凭空出现在机身两侧。现在左手捏起左边翘起来，带到身前，右手接住，左手再往里握实；四指横扣背面，拇指在屏幕上滑、点；赢了松口气，放回桌上。
- **窗外**：原来是平涂色块加模糊，夜里只剩剪影。现在用 Blender 在本机搭真的景，渲染成图片，云、星月、雾气、光晕再合上去。
  - 苏晚林荫道和宿舍楼，小满操场看台和球馆，夏柠钟楼和银杏，沈知意江景，温念红瓦小区和晾着的床单，拉姆喷泉花园，蕾姆菜地和石头小屋。
  - 白天、傍晚、夜晚、深夜各一张，深夜单独渲染：满月，亮灯少。以前深夜和夜晚是同一张。
  - 脚本：`tool/room_author/outside.py`（搭景、渲染）和 `outside_post.py`（合成，末尾加 `install` 直接放进 `assets/scenes`）。`pack.py` 不再收旧的窗外图，免得重烘房间时把新的盖掉。
- **占用**：应用里仍然只贴一张图，从 1480×920 换成 1776×1104。沈知意房间夜晚交替各测两次：旧 28%～31%，新 26%～27%，差别属于测量波动；帧率都是 60；显存多约 8 MB。这是在无窗口浏览器里测的，不是应用本身。
- **教训**
  - 窗外只有下半截露在窗里，先算清每扇窗露出图的哪一块再摆景，不然月亮、钟楼、操场全在看不见的地方。
  - 拇指“抬起来”不要单独求解一个姿势：会解到另一种弯法，一帧跳 25°。在当前姿势上整根仰几度就行。
  - Blender 渲染和浏览器截图同时跑会抢显存，截图会卡死，要错开。
- **验证**：小满动作碰撞 0 问题，最快的关节每帧 8°；看了正面、两侧、俯视和 12 秒视频。窗外看了七间房的三个时段，抽查了两间的深夜、雨阴雪和斜视角接缝。小满击掌、休息后叫醒、切夜晚正常。`flutter test` 762 条、`test/*.cjs` 175 条全过，`dart analyze lib test` 无 error。
- **已构建正式版**，第 103 条的修复一起进去了；页面、模型、房间共 400 个文件与源文件一致。没有在应用的真实窗口里走一遍，没有提交 git。

## 105. 提交 4.22.0 并发布 Windows 安装包（2027-01-02）

- 按用户要求把第 97～104 条的改动一起提交，标签 `version_4.22.0`，推送到远程 `master`，安装包放在 GitHub 发布页（<https://github.com/chengfang77777-cell/ai-girlfriend/releases/tag/version_4.22.0>）。README 中英文版的版本号和文件名同步更新。
- 旧的演示 mp4 和 `Mma Kick.fbx` 仍然没有提交。
- 发布前查过：`secrets.dart` 是空的，待提交内容里没有密钥，包里的模型和仓库里的一致，不可再分发的旧模型没有进历史。
