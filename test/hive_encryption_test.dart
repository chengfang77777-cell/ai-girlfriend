import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _FakeDpapiBridge extends NoopDesktopBridge {
  @override
  bool get isSupported => true;

  @override
  Future<Uint8List?> protectBytes(Uint8List plain) async =>
      Uint8List.fromList([0xAA, ...plain.map((b) => b ^ 0x5A)]);

  @override
  Future<Uint8List?> unprotectBytes(Uint8List cipher) async {
    if (cipher.isEmpty || cipher.first != 0xAA) return null;
    return Uint8List.fromList(cipher.skip(1).map((b) => b ^ 0x5A).toList());
  }
}

bool _containsBytes(List<int> haystack, List<int> needle) {
  if (needle.isEmpty || haystack.length < needle.length) return false;
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var matched = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        matched = false;
        break;
      }
    }
    if (matched) return true;
  }
  return false;
}

void main() {
  test('明文 Hive 数据无损迁移为 DPAPI 托管的 AES-256 加密 Box，落盘不再包含明文', () async {
    final tempDir = await Directory.systemTemp.createTemp('hive_enc_test_');
    addTearDown(() async {
      await Hive.close();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Hive.init(tempDir.path);
    try {
      Hive.registerAdapter(CharacterAdapter());
      Hive.registerAdapter(MessageAdapter());
    } catch (_) {}

    // 1. 构造旧版明文数据
    final oldSettings = await Hive.openBox(AppConstants.settingsBox);
    await oldSettings.put('user_profile_name', '阿哲');
    await oldSettings.put('apikey.chat.deepseek', 'sk-secret-test');
    await oldSettings.close();

    final oldMsgs = await Hive.openBox<Message>(AppConstants.messagesBox);
    await oldMsgs.put(
      'm1',
      Message(
        id: 'm1',
        characterId: 'preset_01',
        role: 'user',
        content: '明文历史消息',
        timestamp: DateTime(2026, 11, 20, 21, 0),
      ),
    );
    await oldMsgs.close();

    final settingsHive = File(
        '${tempDir.path}${Platform.pathSeparator}${AppConstants.settingsBox}.hive');
    final plainBytes = await settingsHive.readAsBytes();
    expect(_containsBytes(plainBytes, utf8.encode('sk-secret-test')), isTrue);

    // 2. 用带 DPAPI 的 StorageService 初始化，应自动完成无损迁移
    final bridge = _FakeDpapiBridge();
    final storage = StorageService();
    await storage.init(
      bridge: bridge,
      keyDirectoryProvider: () async => tempDir,
      enableEncryption: true,
    );

    expect(storage.getSetting<String>('user_profile_name'), '阿哲');
    expect(storage.getSetting<String>('apikey.chat.deepseek'), 'sk-secret-test');
    expect(storage.getMessages('preset_01').map((m) => m.content), ['明文历史消息']);

    // 验证落盘密钥已走 DPAPI（不是明文 hive_key.bin）
    final dpapiFile = File('${tempDir.path}${Platform.pathSeparator}'
        'ai_girlfriend_sec${Platform.pathSeparator}hive_key.dpapi');
    final rawFile = File('${tempDir.path}${Platform.pathSeparator}'
        'ai_girlfriend_sec${Platform.pathSeparator}hive_key.bin');
    expect(await dpapiFile.exists(), isTrue);
    expect(await rawFile.exists(), isFalse);

    // 3. 关闭后验证磁盘原始字节不再包含明文密钥与消息
    await storage.dispose();
    final encryptedBytes = await settingsHive.readAsBytes();
    expect(
        _containsBytes(encryptedBytes, utf8.encode('sk-secret-test')), isFalse);
    expect(_containsBytes(encryptedBytes, utf8.encode('阿哲')), isFalse);

    final msgsHive = File(
        '${tempDir.path}${Platform.pathSeparator}${AppConstants.messagesBox}.hive');
    final encryptedMsgBytes = await msgsHive.readAsBytes();
    expect(_containsBytes(encryptedMsgBytes, utf8.encode('明文历史消息')), isFalse);

    // 4. 再次使用同一 bridge 启动，能正常解出加密数据
    final storage2 = StorageService();
    await storage2.init(
      bridge: bridge,
      keyDirectoryProvider: () async => tempDir,
      enableEncryption: true,
    );
    expect(storage2.getSetting<String>('apikey.chat.deepseek'), 'sk-secret-test');
    expect(storage2.getMessages('preset_01').length, 1);
    await storage2.dispose();
  });
}
