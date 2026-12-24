import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';

/// 数据文件现在是什么样子。
enum HiveFileKind {
  /// 没有文件，或者是空的
  empty,

  /// 没有加密
  plain,

  /// 用现在这把钥匙加密的
  encrypted,

  /// 两种都不是：钥匙不对，或者文件开头就坏了
  unreadable,
}

/// 打开数据库之前先只读地认一遍文件。
///
/// Hive 遇到校验不对的记录会把后面的内容整个截掉。钥匙不对时第一条就对不上，
/// 于是整个文件被清空（2026-12-23 真的发生过）。所以认不出来的文件不能交给它打开。
class HiveFileReport {
  const HiveFileReport(this.kind, {this.goodBytes = 0, this.totalBytes = 0});

  final HiveFileKind kind;

  /// 从头开始连续完好的字节数
  final int goodBytes;
  final int totalBytes;

  /// 末尾有写坏的记录（例如写到一半断电），前面的都是好的
  bool get tailDamaged =>
      (kind == HiveFileKind.plain || kind == HiveFileKind.encrypted) &&
      goodBytes < totalBytes;

  static Future<HiveFileReport> inspect(File file, {HiveCipher? cipher}) async {
    if (!await file.exists()) return const HiveFileReport(HiveFileKind.empty);
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return const HiveFileReport(HiveFileKind.empty);
    if (cipher != null) {
      final good = _goodPrefix(bytes, cipher.calculateKeyCrc());
      if (good > 0) {
        return HiveFileReport(HiveFileKind.encrypted,
            goodBytes: good, totalBytes: bytes.length);
      }
    }
    final good = _goodPrefix(bytes, 0);
    return HiveFileReport(
        good > 0 ? HiveFileKind.plain : HiveFileKind.unreadable,
        goodBytes: good,
        totalBytes: bytes.length);
  }

  /// 每条记录：4 字节长度（含自己）+ 内容 + 4 字节校验。
  static int _goodPrefix(Uint8List bytes, int seed) {
    final data = ByteData.sublistView(bytes);
    var offset = 0;
    while (offset + 8 <= bytes.length) {
      final length = data.getUint32(offset, Endian.little);
      if (length < 8 || offset + length > bytes.length) break;
      final end = offset + length - 4;
      if (_crc(bytes, offset, end, seed) !=
          data.getUint32(end, Endian.little)) {
        break;
      }
      offset += length;
    }
    return offset;
  }

  static final List<int> _table = [
    for (var n = 0; n < 256; n++)
      () {
        var c = n;
        for (var k = 0; k < 8; k++) {
          c = c.isOdd ? 0xEDB88320 ^ (c >> 1) : c >> 1;
        }
        return c;
      }()
  ];

  static int _crc(Uint8List bytes, int start, int end, int seed) {
    var crc = seed ^ 0xffffffff;
    for (var i = start; i < end; i++) {
      crc = _table[(crc ^ bytes[i]) & 0xff] ^ (crc >> 8);
    }
    return crc ^ 0xffffffff;
  }
}

/// 数据文件认不出来。这时文件没有被改动过。
class DataUnreadableException implements Exception {
  const DataUnreadableException(this.reason);
  final String reason;

  @override
  String toString() => reason;
}
