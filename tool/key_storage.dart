// 给接口探针用：打开用户设置的临时副本，拿到能读密钥的存储。
//
// 只复制，不改原文件；副本用完就删。密钥只留在内存里，不打印。
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/hive_cipher_store.dart';
import 'package:ai_girlfriend/data/hive_file.dart';
import 'package:ai_girlfriend/data/secret_box.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:hive/hive.dart';

/// 用当前 Windows 账户解开数据库的钥匙（和应用里的原生代码是同一种加密）。
class _DpapiBridge extends NoopDesktopBridge {
  @override
  bool get isSupported => true;

  @override
  Future<Uint8List?> unprotectBytes(Uint8List cipher) async {
    final process = await Process.start('powershell', [
      '-NoProfile',
      '-Command',
      r'Add-Type -AssemblyName System.Security; '
          r'$b=[Convert]::FromBase64String([Console]::In.ReadToEnd().Trim()); '
          r'[Convert]::ToBase64String([Security.Cryptography.ProtectedData]::Unprotect($b,$null,"CurrentUser"))',
    ]);
    process.stdin.write(base64Encode(cipher));
    await process.stdin.close();
    final out = await process.stdout.transform(utf8.decoder).join();
    if (await process.exitCode != 0) return null;
    return base64Decode(out.trim());
  }
}

/// 设置的临时副本：[ApiKeys] 能照常读到密钥，写入只落在副本上。
class CopiedSettings implements StorageService {
  CopiedSettings._(this._box, this._dir);

  final Box<dynamic> _box;
  final Directory _dir;

  static Future<CopiedSettings> open(String documents) async {
    final dir = await Directory.systemTemp.createTemp('key_storage_');
    final file = await File('$documents/settings.hive')
        .copy('${dir.path}/settings.hive');
    final keyDir = Directory('${dir.path}/ai_girlfriend_sec')..createSync();
    for (final name in ['hive_key.dpapi', 'hive_key.bin']) {
      final key = File('$documents/ai_girlfriend_sec/$name');
      if (key.existsSync()) key.copySync('${keyDir.path}/$name');
    }
    final cipher = await HiveCipherStore(
            bridge: _DpapiBridge(), directoryProvider: () async => dir)
        .loadOrCreateCipher();
    final report = await HiveFileReport.inspect(file, cipher: cipher);
    if (report.kind == HiveFileKind.unreadable) {
      throw StateError('设置文件的副本读不出来');
    }
    Hive.init(dir.path);
    final box = await Hive.openBox<dynamic>('settings',
        encryptionCipher:
            report.kind == HiveFileKind.encrypted ? cipher : null);
    return CopiedSettings._(box, dir);
  }

  Iterable<String> get keys => _box.keys.whereType<String>();

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    var value = _box.get(key);
    if (value is String && value.startsWith(SecretBox.prefix)) {
      value = const SecretBox().open(value);
    }
    return value as T? ?? defaultValue;
  }

  @override
  Future<void> setSetting(String key, dynamic value) => _box.put(key, value);

  Future<void> dispose() async {
    await _box.close();
    await Hive.close();
    await _dir.delete(recursive: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
