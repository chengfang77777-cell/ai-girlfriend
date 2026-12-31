// Opt-in real-machine probe for starting the app through its real main().
//
// The documents folder is replaced by PROBE_DOCS, so the real chat history is
// never opened, and the prepared data has no usable model key. PROBE_PHASE:
//   fresh  nothing saved yet: the first-run guide must open
//   old    data written by an older version, with a plain-text key: the home
//          page must open with the old chat, a backup must exist, and the key
//          must be encrypted in the data file and in the backup
//   v33    data written by 3.3 (every box AES-encrypted, key sealed by
//          Windows): nothing may be lost, also on a second start
//   copy   PROBE_DOCS is a copy of the real documents: the home page must open with every
//          message and memory still there. The companion stays off, nothing is sent.
//   stay   opens and stays open for PROBE_SECONDS (to try a second start)
//   restore  asks for the newest backup back and restarts the app by itself
// Result: a line in <PROBE_DOCS>/startup.log per phase.
//
//   flutter build windows --release -t tool/windows_startup_probe.dart
import 'dart:async';
import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/app_restart.dart';
import 'package:ai_girlfriend/data/backup_service.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/hive_cipher_store.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/history_recall.dart';
import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/domain/companion/timetable_service.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/models/character_names.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/pages/onboarding_page.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

const _plainKey = 'not-a-real-key-0001';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

Element? _find<T extends Widget>() {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (e.widget is T) {
      found = e;
    } else {
      e.visitChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> _waitFor<T extends Widget>() async {
  for (var i = 0; i < 150; i++) {
    if (_find<T>() != null) return;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw StateError('$T did not open');
}

bool _contains(File file, String text) =>
    String.fromCharCodes(file.readAsBytesSync()).contains(text);

Future<void> main() async {
  final started = Stopwatch()..start();
  WidgetsFlutterBinding.ensureInitialized();
  final docs = Platform.environment['PROBE_DOCS']!;
  final phase = Platform.environment['PROBE_PHASE'] ?? 'fresh';
  void log(String text) => File('$docs/startup.log')
      .writeAsStringSync('$phase: $text\n', mode: FileMode.append, flush: true);
  PathProviderPlatform.instance = _Paths(docs);
  try {
    if (phase == 'old' ||
        phase == 'v33' && !File('$docs/settings.hive').existsSync()) {
      Hive.init(docs);
      HiveCipher? cipher;
      if (phase == 'v33') {
        final keys = HiveCipherStore(
            bridge: WindowsDesktopBridge(),
            directoryProvider: () async => Directory(docs));
        cipher = await keys.loadOrCreateCipher();
        for (final box in BackupService.boxes) {
          await keys.markBoxMigrated(box);
        }
      }
      final settings = await Hive.openBox<dynamic>(AppConstants.settingsBox,
          encryptionCipher: cipher);
      await settings.put('apikey.asr.mimo', _plainKey);
      await settings.put('companion_proactive', false);
      Hive.registerAdapter(MessageAdapter());
      final messages = await Hive.openBox<Message>(
          AppConstants.messagesBox,
          encryptionCipher: cipher);
      await messages.put(
          'a',
          Message(
              id: 'a',
              characterId: 'preset_07',
              role: 'user',
              content: 'old line',
              timestamp: DateTime(2026, 11, 1)));
      await settings.put(AppConstants.currentCharKey, 'preset_07');
      await Hive.close();
    }
    if (phase == 'copy') {
      // main() would start the companion, which talks to the models on its own
      final bridge = createDesktopBridge();
      Hive.init(docs);
      app.globalStorageService = StorageService();
      await app.globalStorageService.init(bridge: bridge);
      runApp(ProviderScope(overrides: [
        storageServiceProvider.overrideWithValue(app.globalStorageService),
        desktopBridgeProvider.overrideWithValue(bridge),
      ], child: const app.AiGirlfriendApp()));
    } else {
      unawaited(Future<void>.sync(app.main));
    }
    if (phase == 'fresh') {
      await _waitFor<OnboardingPage>();
      log('first-run guide open after ${started.elapsedMilliseconds} ms');
    } else {
      await _waitFor<HomePage>();
      log('home open after ${started.elapsedMilliseconds} ms');
      await Future<void>.delayed(const Duration(seconds: 1));
      final storage = StorageService();
      final lines = storage.getMessages('preset_07').length;
      final backups = BackupService(docs).list();
      if (phase == 'old' || phase == 'v33') {
        await storage.flush();
        final sealed = !_contains(File('$docs/settings.hive'), _plainKey) &&
            backups.isNotEmpty &&
            !_contains(File('${backups.first.path}/settings.hive'), _plainKey);
        final readable =
            storage.getSetting<String>('apikey.asr.mimo') == _plainKey;
        log('old chat lines=$lines backups=${backups.length} '
            'key encrypted=$sealed readable=$readable '
            'character=${storage.currentCharacterId}');
      } else if (phase == 'copy') {
        final memory = MemoryService(storage);
        for (final c in storage.getAllCharacters()) {
          final m = memory.load(c.id);
          final said = storage.getMessages(c.id);
          log('${CharacterNames.nameOf(c)}: ${said.length} messages, '
              '${m.facts.length} facts, ${memory.sharedFacts(c.id).length} shared, '
              'prompt ${memory.render(c.id).length} chars, asks about the past: '
              '${[for (final s in said) if (s.isUser && HistoryRecall.asksPast(s.content)) s.content]}');
        }
        log('all messages=${storage.messagesBox.length}, '
            'timetable empty=${TimetableService(storage).load().isEmpty}');
      } else {
        log('chat lines=$lines backups=${backups.length}');
      }
      if (phase == 'stay' || phase == 'restore') {
        final bridge = ProviderScope.containerOf(_find<HomePage>()!)
            .read(desktopBridgeProvider);
        if (phase == 'restore' && !File('$docs/restored').existsSync()) {
          File('$docs/restored').writeAsStringSync('');
          await storage.clearAllMessages();
          await BackupService(docs).requestRestore(backups.last);
          log('asking for a restart');
          await restartApp(bridge);
          return;
        }
        await Future<void>.delayed(Duration(
            seconds: int.parse(Platform.environment['PROBE_SECONDS'] ?? '8')));
      }
    }
    final errors = File('$docs/ai_girlfriend_logs/app.log');
    log('errors logged: '
        '${errors.existsSync() ? errors.readAsStringSync() : 'none'}');
    await Hive.close();
    exit(0);
  } catch (error, stack) {
    log('FAIL $error\n$stack');
    exit(1);
  }
}
