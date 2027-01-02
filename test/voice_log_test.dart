import 'dart:io';

import 'package:ai_girlfriend/data/voice_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const old = '12-31 23:31:02.120 [语音输入] 识别「明天「考试」怎么办」（2300 毫秒，峰值音量 812，说完后 210 毫秒出结果）→ 发出\n'
      '12-31 23:31:02.121 [回复] 发出：明天「考试」怎么办\n'
      '12-31 23:31:05.000 [语音输入] 听出你在说「等一下」，打断她\n'
      '12-31 23:31:06.000 [语音输入] 她说完了，补发「好 那就这样」\n'
      '12-31 23:31:07.000 [提醒] 课表：15 分钟后上课：高数（教3）\n'
      '12-31 23:31:08.000 [回复] 语言模型首字 +640ms\n';

  test('旧日志里的原话去掉，时长、延迟、先后都留着', () {
    final clean = VoiceLog.withoutWords(old);
    for (final word in ['考试', '等一下', '那就这样', '高数']) {
      expect(clean, isNot(contains(word)), reason: word);
    }
    expect(clean, contains('识别（9 个字）（2300 毫秒，峰值音量 812，说完后 210 毫秒出结果）→ 发出'));
    expect(clean, contains('[回复] 语言模型首字 +640ms'));
    expect('\n'.allMatches(clean).length, 6);
    // 再来一遍不变，新格式的也不动
    expect(VoiceLog.withoutWords(clean), clean);
    const now = '1-01 12:00:00.000 [回复] 发出：9 个字\n'
        '1-01 12:00:00.000 [语音输入] 识别出 4 个字（900 毫秒，峰值音量 500，说完后 200 毫秒出结果）→ 发出\n';
    expect(VoiceLog.withoutWords(now), now);
  });

  test('启动时清一遍，轮换下来的那份也清', () async {
    final dir = await Directory.systemTemp.createTemp('voice_log');
    addTearDown(() => dir.delete(recursive: true));
    final sep = Platform.pathSeparator;
    final logs = Directory('${dir.path}${sep}ai_girlfriend_logs')..createSync();
    final files = [
      for (final name in ['voice.log', 'voice.1.log'])
        File('${logs.path}$sep$name')..writeAsStringSync(old)
    ];
    await VoiceLog.init(dir.path);
    for (final file in files) {
      final text = file.readAsStringSync();
      expect(text, isNot(contains('考试')));
      expect(text, contains('语言模型首字'));
    }
  });
}
