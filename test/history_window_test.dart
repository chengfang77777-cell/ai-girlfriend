import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

List<Message> history(int count) => [
      for (var i = 0; i < count; i++)
        Message(
            id: '$i',
            characterId: 'c',
            role: i.isEven ? 'user' : 'assistant',
            content: '第 $i 条',
            timestamp: DateTime(2026, 11, 13, 0, 0, i)),
    ];

void main() {
  test('历史不超过 30 条时全带上', () {
    expect(DeepSeekApi.recentWindow(history(30)), hasLength(30));
    expect(DeepSeekApi.recentWindow(history(3)), hasLength(3));
  });

  test('超过 30 条时按 10 条一档往前裁，保留 20~29 条且都是最新的', () {
    expect(DeepSeekApi.recentWindow(history(31)), hasLength(21));
    expect(DeepSeekApi.recentWindow(history(39)), hasLength(29));
    expect(DeepSeekApi.recentWindow(history(40)), hasLength(20));
    expect(DeepSeekApi.recentWindow(history(57)).last.content, '第 56 条');
  });

  test('连续几轮里开头那条不变（前缀缓存才能命中）', () {
    final firsts = {
      for (var n = 31; n <= 39; n++) DeepSeekApi.recentWindow(history(n)).first.id,
    };
    expect(firsts, hasLength(1));
  });
}
