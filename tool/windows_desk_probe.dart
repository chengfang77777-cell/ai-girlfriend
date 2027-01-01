// Opt-in real-machine probe (Windows): starts the real app on an empty store in
// a temporary folder and then does what it is told through a command file, so a
// script outside can check the tray menu, the desktop pet and page changes on
// real pixels. No model key, no real chat history, sound muted.
//
//   flutter build windows --profile -t tool/windows_desk_probe.dart
//   PROBE_OUT=<folder> build/windows/x64/runner/Profile/ai_girlfriend.exe
//
// Write one command per line to <PROBE_OUT>/cmd.txt (the file is removed when
// read); answers are appended to <PROBE_OUT>/desk.log.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

Element? _find(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (match(e)) {
      found = e;
    } else {
      e.visitChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['PROBE_OUT']!;
  final logFile = File('$out/desk.log')..writeAsStringSync('');
  void log(String text) =>
      logFile.writeAsStringSync('$text\n', mode: FileMode.append, flush: true);
  final temp = Directory.systemTemp.createTempSync('ai_gf_desk_');
  final frames = <FrameTiming>[];
  WidgetsBinding.instance.addTimingsCallback(frames.addAll);
  try {
    Hive.init(temp.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => temp);
    await storage.setSetting(AppConstants.onboardedKey, true);
    app.globalStorageService = storage;
    app.companionAutoStart = false;
    final bridge = createDesktopBridge();
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const app.AiGirlfriendApp()));
    while (_find((e) => e.widget is HomePage) == null) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final container = ProviderScope.containerOf(
        _find((e) => e.widget is HomePage)!,
        listen: false);
    final companion = container.read(companionControllerProvider);
    await companion.updateSettings(companion.settings
        .copyWith(proactive: false, pushToTalkKey: 0, hideInFullscreen: false));
    await companion.start();
    Future<dynamic> js(String text) async {
      final dynamic avatar =
          (_find((e) => e.widget is AvatarDisplay)! as StatefulElement).state;
      return avatar.windowsController.executeScript(text);
    }

    while (true) {
      try {
        if (await js('!!window.currentVrm?.expressionManager') == true) break;
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    await Future<void>.delayed(const Duration(seconds: 3));
    log('ready $pid');

    Future<String> run(String line) async {
      final at = line.indexOf(' ');
      final name = at < 0 ? line : line.substring(0, at);
      final rest = at < 0 ? '' : line.substring(at + 1);
      switch (name) {
        case 'set':
          // One companion setting, e.g. `set pet_mode true`.
          final parts = rest.split(' ');
          final value = jsonDecode(parts[1]);
          final now = companion.settings;
          await companion.updateSettings(switch (parts[0]) {
            'pet_mode' => now.copyWith(petMode: value as bool),
            'pet_see_through' => now.copyWith(petSeeThrough: value as bool),
            _ => throw ArgumentError(parts[0]),
          });
          return 'ok';
        case 'toggle':
          await companion.toggleWindow();
          return 'hidden=${companion.windowHidden}';
        case 'rect':
          final r = await bridge.windowRect();
          return jsonEncode(
              r == null ? null : [r.x, r.y, r.width, r.height, r.visible]);
        case 'js':
          return '${await js(rest)}';
        case 'character':
          container.read(currentCharacterIdProvider.notifier).state = rest;
          return 'ok';
        case 'tap':
          // Presses the button whose tooltip is given.
          final target = _find((e) =>
              e.widget is Tooltip && (e.widget as Tooltip).message == rest);
          if (target == null) return 'no such button';
          VoidCallback? action;
          void visit(Element e) {
            final w = e.widget;
            if (action == null && w is InkWell) action = w.onTap;
            e.visitChildren(visit);
          }

          target.visitChildren(visit);
          frames.clear();
          action?.call();
          return action == null ? 'disabled' : 'ok';
        case 'back':
          frames.clear();
          await Navigator.of(_find((e) => e.widget is Scaffold)!).maybePop();
          return 'ok';
        case 'frames':
          String ms(Duration d) => (d.inMicroseconds / 1000).toStringAsFixed(1);
          final slow = [
            for (final f in frames)
              '${ms(f.buildDuration)}/${ms(f.rasterDuration)}'
          ];
          return '${frames.length} frames, build/raster ms: ${slow.take(40).join(' ')}';
        case 'quit':
          exit(0);
      }
      return 'unknown $name';
    }

    final command = File('$out/cmd.txt');
    while (true) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      if (!command.existsSync()) continue;
      final List<String> lines;
      try {
        lines = command.readAsLinesSync();
        command.deleteSync();
      } on FileSystemException {
        continue; // still being written
      }
      for (final line in lines) {
        if (line.trim().isEmpty) continue;
        try {
          log('> $line\n${await run(line.trim())}');
        } catch (error) {
          log('> $line\nERROR $error');
        }
      }
      log('done');
    }
  } catch (error, stack) {
    log('ERROR $error\n$stack');
    exit(1);
  }
}
