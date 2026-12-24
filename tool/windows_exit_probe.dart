// Opt-in real-machine probe for how long the app takes to quit (Windows).
//
// Runs the real app on the real store with the companion OFF (nothing is sent,
// nothing is written to the chat history), waits until the avatar has loaded
// and the background gesture pre-build is done, then closes the main window the
// normal way (WM_CLOSE, the same path as the tray's "退出" and the close button)
// and lets the app shut itself down. It does not call exit().
//
//   flutter run --profile -d windows -t tool/windows_exit_probe.dart
//     [--dart-define=EXIT_COMPANION=true]   also start the companion (tray,
//         push-to-talk, timers) with the language / vision models overridden
//         to "not configured", so she cannot speak or write to the chat
//     [--dart-define=EXIT_NATIVE=mic,tray,ptt]   only switch on those native
//         pieces of the desktop bridge (the microphone data is dropped)
//
// Writes "QUIT <epoch ms>" to <Documents>/windows-exit-probe.log right before
// closing; an outside script times how long the window and the process take
// to go away after that and reads the exit code (0xC000041D = a crash inside
// a window callback; launched outside `flutter run`, Windows Error Reporting
// then holds the process for several seconds). To see it the way a user does,
// build it with `flutter build windows --release -t tool/windows_exit_probe.dart`
// and start the exe directly.
//
// 2026-11-16: this found A11 (7-8 s to quit): the vendored webview_windows
// plugin unregistered its channel and texture from its destructor after the
// engine was gone; fixed in packages/webview_windows/windows/.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';

Element? findElement(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (match(e)) {
      found = e;
      return;
    }
    e.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

Future<void> until(FutureOr<bool> Function() ready,
    {Duration timeout = const Duration(seconds: 120)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('Probe timed out');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = await getApplicationDocumentsDirectory();
  final output = File('${documents.path}/windows-exit-probe.log');
  await output.writeAsString('App exit time\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  final bridge = createDesktopBridge();
  try {
    await Hive.initFlutter();
    final storage = StorageService();
    await storage.init(bridge: bridge);
    app.globalStorageService = storage;
    // The companion stays off: this probe runs on the real chat history.
    app.companionAutoStart = false;

    // --dart-define=EXIT_COMPANION=1：像真实应用一样把陪伴开起来（托盘、按键说话、定时器），
    // 但语言模型、识图模型都换成“没配置”：她没法开口，也没法往聊天记录里写东西。
    const companion = bool.fromEnvironment('EXIT_COMPANION');
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
      if (companion) llmApiProvider.overrideWithValue(null),
      if (companion) visionApiProvider.overrideWithValue(null),
    ], child: const app.AiGirlfriendApp()));

    await until(() => findElement((e) => e.widget is HomePage) != null);
    await until(() => findElement((e) => e.widget is AvatarDisplay) != null);
    final dynamic avatar =
        (findElement((e) => e.widget is AvatarDisplay)! as StatefulElement)
            .state;
    Future<dynamic> js(String code) =>
        avatar.windowsController.executeScript(code) as Future<dynamic>;
    await until(() async {
      try {
        return await js('!!currentVrm?.expressionManager') == true;
      } catch (_) {
        return false;
      }
    });
    await log('model ready');
    await Future<void>.delayed(const Duration(seconds: 6));
    await until(() async => await js('window._prebuildLeft === 0') == true,
        timeout: const Duration(seconds: 180));
    // --dart-define=EXIT_NATIVE=mic,tray,ptt：先打开陪伴开着时用到的原生部分（只打开，不听也不发），
    // 看是哪一样让退出变慢。麦克风的数据没人订阅，直接丢掉。
    const native = String.fromEnvironment('EXIT_NATIVE');
    if (native.contains('mic')) await log('mic: ${await bridge.micStart()}');
    if (native.contains('tray')) {
      await bridge.setTray(
          enabled: true,
          tooltip: 'AI 女友',
          items: const [TrayItem('quit', '退出')]);
      await log('tray on');
    }
    if (native.contains('ptt')) {
      await bridge.setPushToTalkKey(0xA3);
      await log('ptt on');
    }
    if (companion) {
      final home = findElement((e) => e.widget is HomePage)!;
      final controller =
          ProviderScope.containerOf(home).read(companionControllerProvider);
      await controller.start();
      // 开放麦设置开着的话 start() 会打开麦克风；马上关掉（不改存盘的设置），这一会儿不听你说话
      await controller.voice.setOpenMic(false);
      await log('companion started');
    }
    await Future<void>.delayed(const Duration(seconds: 3));
    await log('QUIT ${DateTime.now().millisecondsSinceEpoch}');
    await bridge.quit();
  } catch (error, stack) {
    await log('FAIL: $error\n$stack');
    exit(1);
  }
}
