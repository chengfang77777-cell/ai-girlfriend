import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/companion/daily_life.dart';
import 'package:ai_girlfriend/domain/companion/mood_service.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  group('心情和亲密度', () {
    late MemoryStorage storage;
    late DateTime now;
    late MoodService mood;

    setUp(() {
      storage = MemoryStorage();
      now = DateTime(2026, 11, 16, 20, 0);
      mood = MoodService(storage, clock: () => now);
    });

    test('第一次用时亲密度按聊过几天起步，最多 60', () {
      expect(mood.load('c1').closeness, MoodService.startCloseness);
      final history = [
        for (var d = 0; d < 40; d++)
          Message(
              id: '$d',
              characterId: 'c1',
              role: 'user',
              content: '在吗',
              timestamp: DateTime(2026, 9, 1).add(Duration(days: d))),
      ];
      expect(mood.load('c1', history: history.take(5).toList()).closeness, 30);
      expect(mood.load('c1', history: history).closeness, 60);
    });

    test('被凶一下掉下去，按时间慢慢回到平常；生气比开心消得慢', () async {
      await mood.afterExchange('c1', userText: '你给我闭嘴', herEmotion: 'angry');
      final angry = mood.load('c1');
      expect(angry.valence, lessThan(-0.45));
      expect(angry.tone, 'angry');
      expect(MoodService.moodLabel(angry), '还在生气');

      now = now.add(MoodService.sulkHalfLife);
      final later = mood.load('c1');
      expect(later.valence, closeTo(MoodService.baseline + (angry.valence - MoodService.baseline) / 2, 0.001));
      now = now.add(const Duration(hours: 4));
      expect(mood.load('c1').tone, '');
      expect(MoodService.moodLabel(mood.load('c1')), '平常');
    });

    test('亲密度一天最多涨 3；说伤人的话会掉', () async {
      for (var i = 0; i < 30; i++) {
        await mood.afterExchange('c1', userText: '好可爱', herEmotion: 'happy');
      }
      expect(mood.load('c1').closeness, closeTo(MoodService.startCloseness + 3, 1e-9));
      now = now.add(const Duration(days: 1));
      await mood.afterExchange('c1', userText: '早', herEmotion: 'neutral');
      expect(mood.load('c1').closeness, closeTo(MoodService.startCloseness + 3 + 1.2, 1e-9));
      await mood.afterExchange('c1', userText: '滚', herEmotion: 'angry');
      expect(mood.load('c1').closeness, closeTo(MoodService.startCloseness + 3 + 1.2 - 2, 1e-9));
    });

    test('还在生气时她这句的笑脸收成平静；你在道歉、哄她时不收；害羞不收', () async {
      await mood.afterExchange('c1', userText: '闭嘴', herEmotion: 'angry');
      final state = mood.load('c1');
      expect(MoodService.filterEmotion(state, 'happy', '在干嘛'), 'neutral');
      expect(MoodService.filterEmotion(state, 'happy', '对不起'), 'happy');
      expect(MoodService.filterEmotion(state, 'shy', '在干嘛'), 'shy');
      expect(MoodService.filterEmotion(mood.load('c2'), 'happy', '在干嘛'), 'happy');
    });

    test('写进情境：生气时让她冷一点，平常时只说亲密度', () async {
      expect(MoodService.describe(mood.load('c1'), now), startsWith('你们的亲密度：刚在一起不久'));
      await mood.afterExchange('c1', userText: '讨厌你', herEmotion: 'angry');
      final text = MoodService.describe(mood.load('c1'), now);
      expect(text, contains('你现在还在生我的气（我刚才对你说了很伤人的话）'));
      expect(text, contains('别装作没事'));
    });
  });

  group('她的作息', () {
    final presets = {for (final c in PresetCharacters.getPresets()) c.id: c};

    test('每个预设角色都有工作日的表；时间对得上人设', () {
      final wed = DateTime(2026, 11, 18); // 周三
      final suwan = presets['preset_01']!;
      expect(DailyLife.at(suwan, wed.add(const Duration(hours: 3))).asleep, isTrue);
      expect(DailyLife.at(suwan, wed.add(const Duration(hours: 7, minutes: 45))).doing,
          contains('热美式'));
      final noon = DailyLife.at(suwan, wed.add(const Duration(hours: 12, minutes: 20)));
      expect(noon.doing, startsWith('吃午饭'));
      expect(noon.busy, isFalse);
      expect(noon.earlier, hasLength(2), reason: '今天早些时候做过的两件事');

      final shen = presets['preset_04']!;
      final work = DailyLife.at(shen, wed.add(const Duration(hours: 10)));
      expect(work.busy, isTrue);
      expect(work.doing, startsWith('在公司'));

      // 温念睡得早：23:30 以后、7 点以前都在睡
      final wen = presets['preset_05']!;
      expect(DailyLife.at(wen, wed.add(const Duration(hours: 23, minutes: 40))).asleep, isTrue);
      expect(DailyLife.at(wen, wed.add(const Duration(hours: 6))).asleep, isTrue);
      expect(DailyLife.at(wen, wed.add(const Duration(hours: 7, minutes: 10))).asleep, isFalse);
    });

    test('同一天里怎么问都一样，换一天会换说法；周末有周末的安排', () {
      final xiaoman = presets['preset_02']!;
      final day = DateTime(2026, 11, 18, 19, 45);
      final a = DailyLife.at(xiaoman, day).doing;
      expect(DailyLife.at(xiaoman, day.add(const Duration(minutes: 30))).doing, a);
      final week = {
        for (var d = 0; d < 8; d++)
          DailyLife.at(xiaoman, DateTime(2026, 11, 2, 19, 45).add(Duration(days: 7 * d))).doing
      };
      expect(week.length, greaterThan(1));
      final saturday = DailyLife.at(xiaoman, DateTime(2026, 11, 21, 11, 0));
      expect(saturday.doing, '睡到自然醒');
      // 拉姆、蕾姆在宅邸里，周末和平时一样
      final rem = presets['preset_07']!;
      expect(DailyLife.at(rem, DateTime(2026, 11, 21, 6, 30)).doing, '准备早饭');
    });

    test('写进情境：睡着的时间告诉她是被吵醒的；在忙的时候是抽空回', () {
      final suwan = presets['preset_01']!;
      final night = DailyLife.describe(suwan, DateTime(2026, 11, 18, 2, 0));
      expect(night, contains('这个点你本来已经睡了'));
      expect(night, isNot(contains('现在你在')));
      final busy = DailyLife.describe(presets['preset_04']!, DateTime(2026, 11, 18, 15, 0));
      expect(busy, contains('现在你在：在公司'));
      expect(busy, contains('抽空回我'));
      expect(busy, contains('接下来：19:00'));
    });
  });
}
