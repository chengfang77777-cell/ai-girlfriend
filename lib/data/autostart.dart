import 'dart:io';

import 'package:flutter/foundation.dart';

/// 开机自启：在当前用户的 `Run` 注册表项里登记本应用（只影响当前用户，不需要管理员权限）。
class Autostart {
  const Autostart._();

  static const _key = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const _name = 'AiGirlfriend';
  static bool? _cached;

  static bool? get cached => _cached;

  static String get _reg {
    final root = Platform.environment['SystemRoot'] ?? r'C:\Windows';
    return '$root\\System32\\reg.exe';
  }

  /// 单元测试里不碰注册表（`flutter test` 会设置 FLUTTER_TEST 环境变量）。
  static bool get _available =>
      Platform.isWindows && !Platform.environment.containsKey('FLUTTER_TEST');

  static Future<bool> isEnabled() async {
    if (!_available) return false;
    try {
      final result = await Process.run(_reg, ['query', _key, '/v', _name])
          .timeout(const Duration(seconds: 3));
      return _cached = result.exitCode == 0;
    } catch (error) {
      debugPrint('[Autostart] query failed: $error');
      return _cached ?? false;
    }
  }

  /// 返回设置后的实际状态。
  static Future<bool> setEnabled(bool enabled) async {
    if (!_available) return false;
    try {
      final arguments = enabled
          ? [
              'add',
              _key,
              '/v',
              _name,
              '/t',
              'REG_SZ',
              '/d',
              '"${Platform.resolvedExecutable}"',
              '/f',
            ]
          : ['delete', _key, '/v', _name, '/f'];
      await Process.run(_reg, arguments).timeout(const Duration(seconds: 3));
    } catch (error) {
      debugPrint('[Autostart] update failed: $error');
    }
    return isEnabled();
  }
}
