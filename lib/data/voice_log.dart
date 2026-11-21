import 'dart:io';

import 'package:flutter/foundation.dart';

/// 语音对话的诊断日志：每句话什么时候开口、说了多久、音量多大、识别用了多久、
/// 怎么处理的，她什么时候开始出声……出了“没听见”“很慢”这类问题时看它。
///
/// 写在“文档/ai_girlfriend_logs/voice.log”，超过 1 MB 时把旧的改名为 voice.1.log
/// （只留一份旧的）。不记录任何密钥。没有调用 [init]（单元测试）时只走 debugPrint。
class VoiceLog {
  VoiceLog._();

  static File? _file;
  static const _maxBytes = 1024 * 1024;
  static int _written = 0;

  /// 日志文件所在目录（给设置页“打开日志”用）；没初始化时为 null。
  static String? get directory => _file?.parent.path;

  static Future<void> init(String documentsPath) async {
    try {
      final dir = Directory('$documentsPath${Platform.pathSeparator}ai_girlfriend_logs');
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}voice.log');
      _written = await file.exists() ? await file.length() : 0;
      _file = file;
      write('---- 启动 ----');
    } catch (error) {
      debugPrint('[VoiceLog] unavailable: $error');
      _file = null;
    }
  }

  static String _stamp(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = t.millisecond.toString().padLeft(3, '0');
    return '${t.month}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}.$ms';
  }

  static void write(String line) {
    debugPrint('[Voice] $line');
    final file = _file;
    if (file == null) return;
    try {
      if (_written > _maxBytes) {
        final old = File('${file.parent.path}${Platform.pathSeparator}voice.1.log');
        if (old.existsSync()) old.deleteSync();
        file.renameSync(old.path);
        _written = 0;
      }
      final text = '${_stamp(DateTime.now())} $line\n';
      file.writeAsStringSync(text, mode: FileMode.append, flush: false);
      _written += text.length * 3;
    } catch (_) {
      // 日志写不进去不影响聊天
    }
  }
}
