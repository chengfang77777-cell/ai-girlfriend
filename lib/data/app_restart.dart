import 'dart:io';

import 'desktop_bridge.dart';

/// 重新启动应用（恢复备份后用）。新的那个带 `--restarted`，会等这一个完全退出、
/// 放开数据文件之后再往下走（见 windows/runner/main.cpp 的 ClaimSingleInstance）。
Future<void> restartApp(DesktopBridge bridge) async {
  await Process.start(Platform.resolvedExecutable, const ['--restarted'],
      mode: ProcessStartMode.detached);
  await bridge.quit();
}

/// 在资源管理器里打开一个文件夹。
Future<void> openFolder(String path) async {
  final folder = Directory(path);
  if (!folder.existsSync()) await folder.create(recursive: true);
  await Process.start('explorer', [path], mode: ProcessStartMode.detached);
}
