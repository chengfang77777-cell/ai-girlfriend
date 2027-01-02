import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/companion/daily_life.dart';
import 'package:ai_girlfriend/domain/companion/holidays.dart';
import 'package:ai_girlfriend/domain/companion/timetable_service.dart';
import 'package:ai_girlfriend/domain/companion/world_context.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  group('放假安排', () {
    test('2027 年照国务院通知', () {
      expect(Holidays.of(DateTime(2027, 1, 1)), '元旦');
      expect(Holidays.of(DateTime(2027, 1, 3, 23, 59)), '元旦');
      expect(Holidays.of(DateTime(2027, 1, 4)), isNull);
      expect(Holidays.of(DateTime(2027, 2, 13)), '春节');
      expect(Holidays.isRestDay(DateTime(2027, 1, 31)), isFalse,
          reason: '周日，调休上班');
      expect(Holidays.isRestDay(DateTime(2027, 1, 24)), isTrue);
      expect(Holidays.isRestDay(DateTime(2027, 6, 10)), isFalse);
      // 一年一共放 33 天
      var days = 0;
      for (var d = DateTime(2027); d.year == 2027;
          d = DateTime(d.year, d.month, d.day + 1)) {
        if (Holidays.of(d) != null) days++;
      }
      expect(days, 3 + 9 + 3 + 5 + 1 + 1 + 7);
    });

    test('还没公布的年份只认法定节日', () {
      expect(Holidays.of(DateTime(2028, 1, 25)), '春节', reason: '除夕');
      expect(Holidays.of(DateTime(2028, 1, 28)), '春节', reason: '初三');
      expect(Holidays.of(DateTime(2028, 1, 29)), isNull);
      expect(Holidays.of(DateTime(2028, 4, 4)), '清明节');
      expect(Holidays.of(DateTime(2030, 4, 5)), '清明节');
      expect(Holidays.of(DateTime(2028, 5, 2)), '劳动节');
      expect(Holidays.of(DateTime(2028, 10, 3)), '国庆节');
      expect(Holidays.of(DateTime(2028, 10, 4)), isNull);
    });

    test('寒暑假', () {
      expect(Holidays.schoolBreak(DateTime(2027, 1, 1)), isNull);
      expect(Holidays.schoolBreak(DateTime(2027, 1, 20)), '寒假');
      expect(Holidays.schoolBreak(DateTime(2027, 2, 21)), '寒假');
      expect(Holidays.schoolBreak(DateTime(2027, 2, 22)), isNull);
      expect(Holidays.schoolBreak(DateTime(2027, 8, 31)), '暑假');
      expect(Holidays.schoolBreak(DateTime(2027, 9, 1)), isNull);
    });

    test('写给她看的那一句', () {
      expect(Holidays.describe(DateTime(2026, 12, 31)), '明天开始放元旦假期，放到1月3日');
      expect(Holidays.describe(DateTime(2027, 1, 1)), '今天是元旦假期（1月1日到1月3日）');
      expect(Holidays.describe(DateTime(2027, 1, 3)), contains('最后一天'));
      expect(Holidays.describe(DateTime(2027, 6, 9)), '今天是端午节假期');
      expect(Holidays.describe(DateTime(2027, 1, 31)), contains('调休'));
      expect(Holidays.describe(DateTime(2027, 3, 10)), '');
      expect(WorldContext.buildContextLine(null, now: DateTime(2027, 1, 1)),
          '今天是元旦；今天是元旦假期（1月1日到1月3日）。');
    });
  });

  group('她的作息', () {
    final presets = {for (final c in PresetCharacters.getPresets()) c.id: c};

    test('元旦不上课、不上班', () {
      for (final id in ['preset_01', 'preset_02', 'preset_03', 'preset_04', 'preset_05']) {
        for (var hour = 9; hour < 18; hour++) {
          final now = DateTime(2027, 1, 1, hour, 42);
          final life = DailyLife.at(presets[id]!, now);
          expect(life.busy, isFalse, reason: '$id $hour');
          expect('${life.doing}${life.next}', isNot(contains('上课')), reason: '$id $hour');
        }
        expect(DailyLife.describe(presets[id]!, DateTime(2027, 1, 1, 10, 42)),
            contains('今天放假'));
      }
    });

    test('宅邸里的两个人照常做事', () {
      final life = DailyLife.at(presets['preset_07']!, DateTime(2027, 1, 1, 9));
      expect(life.busy, isTrue);
      expect(DailyLife.describe(presets['preset_07']!, DateTime(2027, 1, 1, 9)),
          isNot(contains('今天放假')));
    });

    test('寒假里没有课；上班的照常上班', () {
      final day = DateTime(2027, 1, 20, 9, 40);
      expect(DailyLife.describe(presets['preset_02']!, day), contains('学校在放寒假'));
      expect(DailyLife.at(presets['preset_02']!, day).busy, isFalse);
      expect(DailyLife.at(presets['preset_04']!, day).busy, isTrue);
    });

    test('自己写的作息：放假时不说在上课', () async {
      final storage = MemoryStorage();
      await DailyLife.saveCustom(storage, 'preset_02', const [
        DailySlot(start: '00:30', flag: 'z', doing: '睡觉'),
        DailySlot(start: '08:00', flag: 'b', doing: '上课'),
        DailySlot(start: '18:00', flag: '-', doing: '吃晚饭'),
      ]);
      final life = DailyLife.at(presets['preset_02']!, DateTime(2027, 1, 1, 10),
          storage: storage);
      expect(life.doing, '做自己的事');
      expect(life.busy, isFalse);
      expect(
          DailyLife.at(presets['preset_02']!, DateTime(2027, 1, 4, 10),
                  storage: storage)
              .doing,
          '上课');
    });
  });

  test('你的课表：放假不提醒上课，也不算在上课', () async {
    final storage = MemoryStorage();
    var now = DateTime(2027, 1, 1, 7, 50);
    final service = TimetableService(storage, clock: () => now);
    await service.save(Timetable(courses: [
      const Course(id: 'a', name: '通信原理', weekday: 5, start: 480, end: 570),
      const Course(id: 'b', name: '高数', weekday: 1, start: 480, end: 570),
    ]));
    expect(await service.takeDue(), isNull);
    expect(service.load().current(DateTime(2027, 1, 1, 8, 30)), isNull);
    expect(service.render(now), contains('今天的课：元旦放假，没课'));
    now = DateTime(2027, 1, 4, 7, 50);
    expect((await service.takeDue())?.subject, '高数');
    expect(service.render(DateTime(2027, 1, 31, 9)), contains('以学校通知为准'));
  });
}
