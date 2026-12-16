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
