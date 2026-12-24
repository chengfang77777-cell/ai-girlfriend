import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/backup_service.dart';
import 'package:ai_girlfriend/data/secret_box.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ai_gf_data_'));
  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  Message message(String id, int minute, {String who = 'preset_01'}) => Message(
      id: id,
      characterId: who,
      role: 'user',
      content: '第 $minute 分钟说的话',
      timestamp: DateTime(2026, 12, 1, 10).add(Duration(minutes: minute)));

  File file(String box) => File('${dir.path}/$box.hive');

  Future<StorageService> open() async {
    await Hive.close();
    Hive.init(dir.path);
    final storage = StorageService();
    await storage.init();
    return storage;
  }

  group('密钥加密', () {
    test('加密后能原样解回，密文里看不出原文；坏掉的密文解出 null', () {
      const box = SecretBox();
      final sealed = box.seal('test-key-中文-123')!;
      expect(sealed, startsWith(SecretBox.prefix));
      expect(sealed, isNot(contains('test-key')));
      expect(box.open(sealed), 'test-key-中文-123');
      expect(box.open('${SecretBox.prefix}AAAA'), isNull);
      expect(box.open('没加密的'), isNull);
    }, skip: !Platform.isWindows);

    test('以前存的明文密钥：打开后照常能用，文件里不再有明文，重开还在', () async {
      const plain = 'plain-test-key-0001';
      Hive.init(dir.path);
      final old = await Hive.openBox<dynamic>(AppConstants.settingsBox);
      await old.put(AppConstants.apiKeyKey, plain);
      await old.put('apikey.chat.deepseek', plain);
      await old.put('theme_mode', 'dark');

      var storage = await open();
      expect(storage.migratedSecrets, isTrue);
      expect(storage.getSetting<String>('apikey.chat.deepseek'), plain);
      expect(storage.apiKey, plain);
      await storage.flush();
      expect(String.fromCharCodes(file('settings').readAsBytesSync()),
          isNot(contains(plain)));

      storage = await open();
      expect(storage.migratedSecrets, isFalse);
      expect(storage.apiKey, plain);
      expect(storage.getSetting<String>('theme_mode'), 'dark');

      // 新存的也是密文；清空就真的删掉
      await storage.setSetting('apikey.tts.qwen', 'another-test-key');
      await storage.flush();
      expect(String.fromCharCodes(file('settings').readAsBytesSync()),
          isNot(contains('another-test-key')));
      await storage.setSetting('apikey.tts.qwen', '');
      expect(storage.getSetting<String>('apikey.tts.qwen'), isNull);
    }, skip: !Platform.isWindows);
  });

  group('聊天记录', () {
    test('还没读过这个角色的记录就先加一条：旧的也都看得见，顺序对', () async {
      var storage = await open();
      await storage.addMessages([message('a', 1), message('b', 2)]);
      storage = await open();
      await storage.addMessage(message('c', 3));
      expect(storage.getMessages('preset_01').map((m) => m.id),
          ['a', 'b', 'c']);
    });

    test('撤销删除：放回原来的位置，不是接在最后', () async {
      final storage = await open();
      await storage
          .addMessages([message('a', 1), message('b', 2), message('c', 3)]);
      final removed = storage.getMessages('preset_01')[1];
      await storage.deleteMessage('b');
      await storage.addMessage(removed);
      expect(storage.getMessages('preset_01').map((m) => m.id),
          ['a', 'b', 'c']);
    });

    test('超过 5000 条也不删旧的', () async {
      final storage = await open();
      await storage
          .addMessages([for (var i = 0; i < 5200; i++) message('m$i', i)]);
      expect(storage.getMessages('preset_01'), hasLength(5200));
    });
  });

  group('备份', () {
    var now = DateTime(2026, 12, 1, 9);
    BackupService service() => BackupService(dir.path, clock: () => now);
    void write(String text) {
      for (final box in BackupService.boxes) {
        file(box).writeAsStringSync('$box:$text');
      }
    }

    test('第一次运行没有数据：不备份也不报错', () async {
      expect(await service().dailyIfNeeded(), isNull);
      expect(service().list(), isEmpty);
    });

    test('一天只自动备份一次；手动的不受限制', () async {
      now = DateTime(2026, 12, 1, 9);
      write('一');
      expect(await service().dailyIfNeeded(), isNotNull);
      expect(await service().dailyIfNeeded(), isNull);
      expect(await service().create(BackupReason.manual), isNotNull);
      expect(await service().create(BackupReason.manual), isNotNull,
          reason: '同一秒里点两次也各留一份');
      now = DateTime(2026, 12, 2, 0, 1);
      expect(await service().dailyIfNeeded(), isNotNull);
      expect(service().list(), hasLength(4));
      expect(service().list().first.time, now, reason: '新的在前');
    });

    test('只留最近两周，但聊天最多的那份一直留着', () async {
      now = DateTime(2026, 12, 1, 9);
      write('很长很长很长很长很长的聊天记录');
      final fullest = (await service().dailyIfNeeded())!;
      write('坏');
      for (var day = 2; day <= 30; day++) {
        now = DateTime(2026, 12, day, 9);
        await service().dailyIfNeeded();
      }
      final kept = service().list();
      expect(kept, hasLength(BackupService.keepDaily + 1));
      expect(kept.last.name, fullest.name);
    });

    test('换回旧备份：下次打开时换上，换之前的数据也留了一份', () async {
      now = DateTime(2026, 12, 1, 9);
      write('旧的');
      final old = (await service().create(BackupReason.manual))!;
      now = DateTime(2026, 12, 5, 9);
      write('新的');
      await service().requestRestore(old);
      expect(file('messages').readAsStringSync(), 'messages:新的',
          reason: '数据库开着时不动文件');

      expect((await service().applyPendingRestore())!.name, old.name);
      expect(file('messages').readAsStringSync(), 'messages:旧的');
      final before = service()
          .list()
          .firstWhere((b) => b.reason == BackupReason.beforeRestore);
      expect(File('${before.path}/messages.hive').readAsStringSync(),
          'messages:新的');
      expect(await service().applyPendingRestore(), isNull, reason: '只换一次');
    });

    test('要换回的备份不见了：数据原样不动', () async {
      now = DateTime(2026, 12, 1, 9);
      write('现在');
      final gone = (await service().create(BackupReason.manual))!;
      await service().requestRestore(gone);
      Directory(gone.path).deleteSync(recursive: true);
      expect(await service().applyPendingRestore(), isNull);
      expect(file('messages').readAsStringSync(), 'messages:现在');
    });
  });
}
