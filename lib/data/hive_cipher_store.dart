import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import 'desktop_bridge.dart';
import 'hive_file.dart';

/// 本地 Hive 数据库 AES-256 加密密钥托管。
///
/// Windows 上优先通过 [DesktopBridge] 调用 DPAPI（仅当前 Windows 用户可解）加密保存密钥；
/// 若运行环境不支持 DPAPI，则退回本地受限密钥文件。严禁在日志中输出密钥原文。
class HiveCipherStore {
  HiveCipherStore({
    DesktopBridge? bridge,
    Future<Directory> Function()? directoryProvider,
  })  : _bridge = bridge,
        _directoryProvider =
            directoryProvider ?? getApplicationDocumentsDirectory;

  final DesktopBridge? _bridge;
  final Future<Directory> Function() _directoryProvider;

  static const _dpapiFileName = 'hive_key.dpapi';
  static const _rawFileName = 'hive_key.bin';
  static const _migratedFlagName = '.hive_encrypted_v1';

  Future<Directory> resolveKeyDir() async {
    final base = await _directoryProvider();
    final dir = Directory('${base.path}${Platform.pathSeparator}ai_girlfriend_sec');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 读取已经完成加密迁移的 Box 名称集合。
  Future<Set<String>> migratedBoxes() async {
    final dir = await resolveKeyDir();
    final file = File('${dir.path}${Platform.pathSeparator}$_migratedFlagName');
    if (!await file.exists()) return <String>{};
    final content = await file.readAsString();
    final lines = content
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    return lines;
  }

  Future<void> markBoxMigrated(String name) async {
    final current = await migratedBoxes();
    if (!current.add(name)) return;
    final dir = await resolveKeyDir();
    final flag = File('${dir.path}${Platform.pathSeparator}$_migratedFlagName');
    await flag.writeAsString('${current.join('\n')}\n', flush: true);
  }

  /// 读取既有 AES-256 密钥；首次使用时自动生成并安全持久化。
  Future<HiveAesCipher> loadOrCreateCipher() async {
    final keyBytes = await _loadOrCreateKeyBytes();
    return HiveAesCipher(keyBytes);
  }

  Future<List<int>> _loadOrCreateKeyBytes() async {
    final dir = await resolveKeyDir();
    final dpapiFile = File('${dir.path}${Platform.pathSeparator}$_dpapiFileName');
    final rawFile = File('${dir.path}${Platform.pathSeparator}$_rawFileName');
    final bridge = _bridge;
    final canDpapi = bridge != null && bridge.isSupported;

    if (canDpapi && await dpapiFile.exists()) {
      final cipher = await dpapiFile.readAsBytes();
      final plain = await bridge.unprotectBytes(cipher);
      if (plain != null && plain.length == 32) {
        return plain;
      }
      debugPrint('[HiveCipher] DPAPI unprotect failed or invalid length');
    }

    if (await rawFile.exists()) {
      final raw = await rawFile.readAsBytes();
      if (raw.length == 32) {
        // 如果此前降级存了明文密钥而现在 DPAPI 可用，自动升级到 DPAPI 托管
        if (canDpapi) {
          final protected = await bridge.protectBytes(Uint8List.fromList(raw));
          if (protected != null && protected.isNotEmpty) {
            await dpapiFile.writeAsBytes(protected, flush: true);
            await _tryDeleteSilent(rawFile);
          }
        }
        return raw;
      }
    }

    // 有钥匙却解不开（换了 Windows 账户、文件坏了）：不能悄悄换一把新的，
    // 否则原来加密的数据就再也打不开了
    if (await dpapiFile.exists() || await rawFile.exists()) {
      throw const DataUnreadableException('数据的钥匙解不开，可能换过 Windows 账户或电脑');
    }

    final fresh = Hive.generateSecureKey();
    if (canDpapi) {
      final protected = await bridge.protectBytes(Uint8List.fromList(fresh));
      if (protected != null && protected.isNotEmpty) {
        await dpapiFile.writeAsBytes(protected, flush: true);
        return fresh;
      }
    }
    await rawFile.writeAsBytes(fresh, flush: true);
    return fresh;
  }

  Future<void> _tryDeleteSilent(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
