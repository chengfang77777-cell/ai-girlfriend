import 'dart:io';

import 'package:flutter/foundation.dart';

/// 程序出错的记录：“文档/ai_girlfriend_logs/app.log”，超过 512 KB 时旧的改名留一份。
/// 只记错误和调用位置，不记聊天内容、不记密钥。
class AppLog {
  AppLog._();

  static File? _file;
  static const _maxBytes = 512 * 1024;
  static String? _last;
  static int _repeats = 0;

  static String? get directory => _file?.parent.path;

  static void init(String documentsPath) {
    try {
      final sep = Platform.pathSeparator;
      final dir = Directory('$documentsPath${sep}ai_girlfriend_logs')
        ..createSync(recursive: true);
      final file = File('${dir.path}${sep}app.log');
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        final old = File('${dir.path}${sep}app.1.log');
        if (old.existsSync()) old.deleteSync();
        file.renameSync(old.path);
      }
      _file = File('${dir.path}${sep}app.log');
    } catch (error) {
      debugPrint('[AppLog] unavailable: $error');
      _file = null;
    }
  }

  /// 接管没人处理的异常：写进日志，应用继续运行。
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      error('界面', details.exception, details.stack);
    };
    PlatformDispatcher.instance.onError = (exception, stack) {
      debugPrint('[AppLog] uncaught: $exception');
      error('后台', exception, stack);
      return true;
    };
  }

  static void error(String where, Object exception, StackTrace? stack) {
    final text = '$exception'
        .replaceAll(RegExp(r'(sk-|Bearer\s+)[A-Za-z0-9._\-]{8,}'), '<密钥已隐去>');
    final frames = '${stack ?? ''}'.split('\n').take(12).join('\n');
    // 同一个错误一秒里可能冒出来几十次（布局溢出、动画里抛错）：只记第一次
    final key = '$where|$text';
    if (key == _last) {
      _repeats++;
      return;
    }
    final repeated = _repeats > 0 ? '（上一条又重复了 $_repeats 次）\n' : '';
    _last = key;
    _repeats = 0;
    try {
      _file?.writeAsStringSync(
          '$repeated${DateTime.now().toIso8601String()} [$where] $text\n$frames\n',
          mode: FileMode.append);
    } catch (_) {
      // 日志写不进去不影响使用
    }
  }
}
