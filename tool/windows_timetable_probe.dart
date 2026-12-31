// Opt-in real-machine probe: a class that is about to start is announced by her and by a
// Windows notification, then the timetable and memory pages are drawn to pictures.
//
// Runs the real app on an empty temporary store with the companion ON and no model keys:
// nothing is sent anywhere, she uses the plain wording. Shows one notification.
//
//   flutter run --profile -d windows -t tool/windows_timetable_probe.dart
//
// Result: <Documents>/windows-timetable-probe.log, exit code 0 on PASS.
// Pictures: <Documents>/windows-timetable-probe-<name>.png
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/domain/companion/timetable_service.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/pages/memory_page.dart';
import 'package:ai_girlfriend/presentation/pages/timetable_page.dart';

import 'windows_room_probe.dart' show findElement, until;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-timetable-probe.log');
  await output.writeAsString('Timetable\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  var code = 0;
  final store = Directory.systemTemp.createTempSync('ai_gf_timetable_store_');
  try {
    Hive.init(store.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => store);
    await storage.setSetting(AppConstants.onboardedKey, true);
    final now = DateTime.now();
    final service = TimetableService(storage);
    final soon = now.hour * 60 + now.minute + 12;
    if (soon > 23 * 60) throw StateError('Too close to midnight, run it later');
    Course at(String name, int day, int from, {String room = '', Set<int> weeks = const {}}) =>
        Course(id: '$name$day$from', name: name, weekday: day, from: from,
            to: from + 1, room: room, weeks: weeks);
    await service.save(Timetable(firstMonday: Timetable.mondayFor(17, now), courses: [
      Course(id: 'soon', name: '高等数学（测试）', weekday: now.weekday, start: soon,
          end: soon + 45, room: '教3-201'),
      at('大学物理', 1, 3, room: '教1-105', weeks: {15, 17}),
      at('大学英语', 2, 1, room: '教2-101'),
      at('体育', 3, 5, room: '田径场', weeks: {16, 18}),
      at('大学物理实验', 5, 7, room: '实验楼B302'),
    ]));
    await service.addHomework('大物实验报告（测试）', now.add(const Duration(days: 3)));
    final memory = MemoryService(storage);
    await memory.remember('preset_02', '不吃香菜', category: MemoryCategories.preference);
    await memory.remember('preset_02', '在读大三', category: MemoryCategories.basic);
    app.globalStorageService = storage;
    app.companionAutoStart = true;
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(createDesktopBridge()),
    ], child: const app.AiGirlfriendApp()));
    late String line;
    await until(() {
      final said = storage.messagesBox.values
          .where((m) => m.content.contains('高等数学'))
          .firstOrNull;
      if (said != null) line = said.content;
      return said != null;
    }, timeout: const Duration(seconds: 50));
    await log('class: "$line"');

    final home = findElement((e) => e.widget is HomePage)!;
    for (final (name, page) in [
      ('timetable', const TimetablePage()),
      ('memory', const MemoryPage()),
    ]) {
      final key = GlobalKey();
      final navigator = Navigator.of(home);
      unawaited(navigator.push(MaterialPageRoute<void>(
          builder: (_) => RepaintBoundary(key: key, child: page))));
      await Future<void>.delayed(const Duration(seconds: 2));
      final box = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final picture = await box.toImage();
      final png = await picture.toByteData(format: ui.ImageByteFormat.png);
      await File('${docs.path}/windows-timetable-probe-$name.png')
          .writeAsBytes(png!.buffer.asUint8List());
      await log('$name page ${picture.width}x${picture.height}');
      navigator.pop();
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    await log('PASS');
  } catch (error) {
    code = 1;
    await log('FAIL $error');
  }
  await Hive.close();
  try {
    store.deleteSync(recursive: true);
  } catch (_) {}
  exit(code);
}
