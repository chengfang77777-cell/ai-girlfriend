// Opt-in real-machine probe: a reminder set before the app was opened, and one that comes
// due while it runs, both reach the chat and the Windows notification area.
//
// Runs the real app on an empty temporary store with the companion ON and no model keys:
// nothing is sent anywhere, she uses the plain wording. Shows two notifications.
//
//   flutter run --profile -d windows -t tool/windows_reminder_probe.dart
//
// Result: <Documents>/windows-reminder-probe.log, exit code 0 on PASS.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/reminder_service.dart';
import 'package:ai_girlfriend/main.dart' as app;

import 'windows_room_probe.dart' show until;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-reminder-probe.log');
  await output.writeAsString('Reminders\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  var code = 0;
  final store = Directory.systemTemp.createTempSync('ai_gf_reminder_store_');
  try {
    Hive.init(store.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => store);
    await storage.setSetting(AppConstants.onboardedKey, true);
    final reminders = ReminderService(storage);
    final now = DateTime.now();
    await reminders.add('交作业（测试）', now.subtract(const Duration(hours: 1)));
    final due = now.add(const Duration(seconds: 25));
    await reminders.add('关火（测试）', due, minutes: 1);
    app.globalStorageService = storage;
    app.companionAutoStart = true;
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(createDesktopBridge()),
    ], child: const app.AiGirlfriendApp()));
    for (final what in ['交作业', '关火']) {
      late String line;
      await until(() {
        final said = storage.messagesBox.values
            .where((m) => m.content.contains(what))
            .firstOrNull;
        if (said != null) line = said.content;
        return said != null;
      }, timeout: const Duration(seconds: 60));
      await log('$what: "$line"');
    }
    final late = DateTime.now().difference(due).inMilliseconds / 1000;
    await log('second one ${late.toStringAsFixed(1)} s after its time');
    if (reminders.all().isNotEmpty) throw StateError('Still in the list');
    if (late > 8) throw StateError('Too late');
    await Future<void>.delayed(const Duration(seconds: 2));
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
