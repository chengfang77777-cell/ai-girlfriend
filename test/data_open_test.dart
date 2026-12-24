import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/backup_service.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/hive_file.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

/// 假的 Windows 账户加密；[account] 不同就解不开。
class _Bridge extends NoopDesktopBridge {
  _Bridge(this.account);
  final int account;

  @override
  bool get isSupported => true;
  @override
  Future<Uint8List?> protectBytes(Uint8List plain) async =>
      Uint8List.fromList([account, ...plain.map((b) => b ^ account)]);
  @override
  Future<Uint8List?> unprotectBytes(Uint8List cipher) async =>
      cipher.isEmpty || cipher.first != account
          ? null
          : Uint8List.fromList([for (final b in cipher.skip(1)) b ^ account]);
}

/// 数据打不开时绝不能动用户的文件：2026-12-23 旧版带着错的假设打开加密数据，
/// 数据库把它当成损坏的截成了空文件。
void main() {
  late Directory dir;
  final storage = StorageService();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('data_open_');
    Hive.init(dir.path);
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  File boxFile(String box) =>
      File('${dir.path}${Platform.pathSeparator}$box.hive');
  Future<void> open(int account) => storage.init(
      bridge: _Bridge(account), keyDirectoryProvider: () async => dir);
  Message line(String id, String text) => Message(
      id: id,
      characterId: 'preset_01',
      role: 'user',
      content: text,
      timestamp: DateTime(2026, 12, 1, 20));

  Future<Map<String, List<int>>> snapshot() async => {
        for (final box in BackupService.boxes)
          box: await boxFile(box).readAsBytes()
      };

  test('钥匙解不开（换了账户）：报错，三个文件一个字节都不变', () async {
    await open(0x11);
    await storage.addMessage(line('m1', '你还记得吗'));
    await storage.dispose();
    final before = await snapshot();

    await expectLater(open(0x22), throwsA(isA<DataUnreadableException>()));
    await Hive.close();
    expect(await snapshot(), before);

    await open(0x11);
    expect(storage.getMessages('preset_01').single.content, '你还记得吗');
    await storage.dispose();
  });

  test('钥匙文件不见了：加密的数据认不出来，报错而不是清空', () async {
    await open(0x11);
    await storage.addMessage(line('m1', '在吗'));
    await storage.dispose();
    final before = await snapshot();
    final key = Directory('${dir.path}${Platform.pathSeparator}ai_girlfriend_sec');
    final away = await key.rename('${dir.path}${Platform.pathSeparator}away');

    await expectLater(open(0x11), throwsA(isA<DataUnreadableException>()));
    await Hive.close();
    expect(await snapshot(), before);

    await key.delete(recursive: true);
    await away.rename(key.path);
    await open(0x11);
    expect(storage.getMessages('preset_01'), hasLength(1));
    await storage.dispose();
  });

  test('标记说加密过、文件其实没加密（4.0.0 留下的）：照样读得出来并换成加密', () async {
    await open(0x11);
    await storage.dispose();
    await Hive.deleteBoxFromDisk(AppConstants.settingsBox);
    final plain = await Hive.openBox<dynamic>(AppConstants.settingsBox);
    await plain.put('user_profile_name', '阿哲');
    await plain.close();

    await open(0x11);
    expect(storage.getSetting<String>('user_profile_name'), '阿哲');
    await storage.dispose();
    final after = await HiveFileReport.inspect(boxFile(AppConstants.settingsBox));
    expect(after.kind, HiveFileKind.unreadable, reason: '不带钥匙应该读不出来');
  });

  test('只有末尾写坏：前面的都在，坏之前的文件留了一份', () async {
    await open(0x11);
    await storage.addMessage(line('m1', '第一句'));
    await storage.addMessage(line('m2', '第二句'));
    await storage.dispose();
    final file = boxFile(AppConstants.messagesBox);
    final bytes = await file.readAsBytes();
    await file.writeAsBytes(bytes.sublist(0, bytes.length - 5));

    await open(0x11);
    expect(storage.getMessages('preset_01').map((m) => m.content), ['第一句']);
    await storage.dispose();
    expect(dir.listSync().where((f) => f.path.contains('.damaged-')),
        hasLength(1));
  });

  test('从头开始：旧文件和钥匙移到一边，不删', () async {
    await open(0x11);
    await storage.addMessage(line('m1', '旧的'));
    await storage.dispose();
    final folder = await BackupService(dir.path).setAside();
    expect(Directory(folder).listSync(), hasLength(4));

    await open(0x22);
    expect(storage.getMessages('preset_01'), isEmpty);
    await storage.dispose();
  });

  test('备份带着钥匙：换了钥匙以后换回备份仍然打得开', () async {
    final backups = BackupService(dir.path);
    await open(0x11);
    await storage.addMessage(line('m1', '备份里的'));
    await storage.dispose();
    final saved = await backups.create(BackupReason.manual);
    await backups.setAside();
    await open(0x11);
    await storage.dispose();

    await backups.requestRestore(saved!);
    await backups.applyPendingRestore();
    await open(0x11);
    expect(storage.getMessages('preset_01').single.content, '备份里的');
    await storage.dispose();
  });
}
