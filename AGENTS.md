# 给在这个文件夹里干活的 AI

这份项目由两个 AI（Claude 和 Anti-Gravity）轮流改，**只有这一份**。动手前先读 `D:/AIClaude/first.md` 和 `log.md` 最后几条。

## 先说清楚的事

- 没有用户明确要求，不碰 git：不提交、不推送、不切分支、不 stash。工作区里没提交的改动可能是另一个 AI 做的，不要还原。
- 改完在 `log.md` 末尾加一条，编号接着往下排，写明日期时间、改了什么、怎么验证的、什么没验证。
- 只做 Windows。密钥只在应用设置里，不写进代码、日志和输出。

## 用户的数据，改之前必看

- 聊天、角色、设置在“文档”文件夹的 `messages.hive`、`characters.hive`、`settings.hive`，**整库 AES 加密**，钥匙是 `文档/ai_girlfriend_sec/hive_key.dpapi`（只有这台电脑的这个 Windows 账户解得开）。
- **不要不带钥匙直接 `Hive.openBox` 真实文件**：Hive 会把读不出来的内容当成损坏截掉。2026-12-23 用户的数据就是这样没的（`log.md` 第 51 条）。
- 一律走 `StorageService.init(bridge: ...)`。测试和探针用临时目录，并且传 `keyDirectoryProvider`，不然会用到真钥匙。
- 改存储格式之前，先跑 `test/data_open_test.dart`、`test/hive_encryption_test.dart`、`test/data_safety_test.dart`。

## 构建和检查

- SDK：`D:/AIcursorclaude/flutter3245`（Flutter 3.24.5）。报“找不到 git”时设环境变量 `GIT_DIR=C:/flutter/flutter/.git`，别删 `C:/flutter`。
- 检查：`flutter analyze`（不能有 error）、`flutter test`、`test/*.cjs` 逐个用 `node` 跑。
- 正式版：`flutter build windows --release`，产物在 `build/windows/x64/runner/Release/`。用 `-t tool/...` 构建过探针之后，要再构建一次正式版。
- 实机探针在 `tool/windows_*_probe.dart`，用法写在各文件开头。

## 已经定下的

- 只有点了工作、游戏、看剧陪伴才截屏上传；普通聊天不看屏幕。
- 游戏陪伴：不读游戏内存，只用截图和官方接口；无畏契约不报点、不指挥。每个游戏的看图位置和说话规则在 `lib/domain/companion/game_profile.dart`。
- `Character.name` 不能改（用来对应数据）；7 个预设角色的声音描述不改写；语速固定 1.0；不加程序化动作。
- `AppTheme.*`、`Glass.*` 的颜色是现取的，不能放进 `const`。
- 原生代码的注释写英文。
