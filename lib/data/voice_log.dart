import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// 语音对话的诊断日志：每句话什么时候开口、说了多久、音量多大、识别用了多久、
/// 怎么处理的，她什么时候开始出声……出了“没听见”“很慢”这类问题时看它。
///
/// 写在“文档/ai_girlfriend_logs/voice.log”，超过 1 MB 时把旧的改名为 voice.1.log
/// （只留一份旧的）。不记录任何密钥，
/// 也不记录你说了什么：聊天记录是加密存的，日志是明文，只写字数。没有调用 [init]（单元测试）时只走 debugPrint。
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
      for (final old in [
        file,
        File('${dir.path}${Platform.pathSeparator}voice.1.log'),
      ]) {
        await _scrub(old);
      }
      _written = await file.exists() ? await file.length() : 0;
      _file = file;
      write('---- 启动 ----');
    } catch (error) {
      debugPrint('[VoiceLog] unavailable: $error');
      _file = null;
    }
  }

  /// 4.21.3 以前会把你说的话写进日志：把那些原话去掉，别的留着。
  @visibleForTesting
  static String withoutWords(String text) {
    String count(Match m) => '（${m[2]!.length} 个字）';
    return text
        .replaceAllMapped(RegExp(r'(识别|听出你在说|补发)「([^\n]*?)」(?=（|，打断她|$)', multiLine: true),
            (m) => '${m[1]}${count(m)}')
        .replaceAllMapped(
            RegExp(r'(\[回复\] 发出：)(?!（?\d+ 个字）?$)([^\n]*)$', multiLine: true),
            (m) => '${m[1]}${count(m)}')
        .replaceAllMapped(RegExp(r'(\[提醒\] 课表)：([^\n]*)$', multiLine: true),
            (m) => '${m[1]}或作业');
  }

  static Future<void> _scrub(File file) async {
    try {
      if (!await file.exists()) return;
      final text =
          utf8.decode(await file.readAsBytes(), allowMalformed: true);
      final clean = withoutWords(text);
      if (clean != text) await file.writeAsString(clean, flush: true);
    } catch (error) {
      debugPrint('[VoiceLog] scrub failed: $error');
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
