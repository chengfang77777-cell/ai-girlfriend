import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_tools.dart';
import 'package:ai_girlfriend/domain/companion/timetable_import.dart';
import 'package:ai_girlfriend/domain/companion/timetable_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_controller_test.dart' show FakeHost;
import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late DateTime now;
  late TimetableService service;

  // 2026-12-28 是星期一；第一周从 2026-09-07 开始，这天是第 17 周
  final monday = DateTime(2026, 9, 7);
  const math = Course(
      id: 'a',
      name: '高等数学',
      weekday: 1,
      from: 3,
      to: 4,
      weeks: {15, 16, 17, 18},
      room: '教3-201');

  setUp(() {
    storage = MemoryStorage();
    now = DateTime(2026, 12, 28, 9);
    service = TimetableService(storage, clock: () => now);
  });

  Future<void> put(List<Course> courses) => service
      .save(Timetable(courses: courses, firstMonday: monday));

  group('周次', () {
    test('各种写法', () {
      expect(Timetable.parseWeeks('1-4周'), {1, 2, 3, 4});
      expect(Timetable.parseWeeks('1-7周(单),10'), {1, 3, 5, 7, 10});
      expect(Timetable.parseWeeks('2-6双周'), {2, 4, 6});
      expect(Timetable.parseWeeks(''), isEmpty);
      for (final text in ['1 - 16周', '第1周-第16周', '1周-16周', '1~16']) {
        expect(Timetable.weeksText(Timetable.parseWeeks(text)), '1-16周',
            reason: text);
      }
      for (final text in ['1-16周 单周', '单周1-16', '1-16(单周)']) {
        expect(Timetable.weeksText(Timetable.parseWeeks(text)), '1-15周（单）',
            reason: text);
      }
      expect(Timetable.parseWeeks('双周').take(3), [2, 4, 6]);
      expect(Timetable.parseWeeks('1 3 5'), {1, 3, 5});
      for (final text in ['1-16周', '1-15周（单）', '1-3、5周']) {
        expect(Timetable.weeksText(Timetable.parseWeeks(text)), text);
      }
    });

    test('第几周、第一周从哪天开始互相算得回来', () {
      const table = Timetable();
      expect(table.weekOf(now), isNull);
      expect(Timetable.mondayFor(17, now), monday);
      expect(table.copyWith(firstMonday: monday).weekOf(now), 17);
      expect(table.copyWith(firstMonday: monday).weekOf(DateTime(2026, 9, 1)),
          isNull);
    });
  });

  test('这周没有的课不算，连着的两节合成一次，存盘再读一样', () async {
    await put([
      math,
      const Course(id: 'b', name: '体育', weekday: 1, from: 1, to: 1, weeks: {1, 2}),
      const Course(id: 'c', name: '英语', weekday: 1, from: 5, to: 5),
      const Course(id: 'd', name: '英语', weekday: 1, from: 6, to: 6),
    ]);
    final list = service.load().on(now);
    expect([for (final c in list) c.course.name], ['高等数学', '英语']);
    expect(list.first.start, DateTime(2026, 12, 28, 10));
    expect(list.last.end, DateTime(2026, 12, 28, 15, 40));
  });

  test('没写周次的课：学期过了就不算了，免得放假还提醒', () async {
    await put([const Course(id: 'c', name: '英语', weekday: 1, from: 3, to: 4)]);
    final table = service.load();
    expect(table.on(DateTime(2027, 1, 18)), hasLength(1), reason: '第 20 周');
    expect(table.on(DateTime(2027, 1, 25)), isEmpty);
  });

  test('两份课表的第一周不是同一天：合到一起时周次对齐', () {
    expect(Timetable.shift(math, 2)!.weeks, {17, 18, 19, 20});
    expect(Timetable.shift(math, -16)!.weeks, {1, 2});
    expect(Timetable.shift(math, -30), isNull);
  });

  group('到点提醒', () {
    test('上课前提醒一次；上课时不打扰', () async {
      await put([math]);
      expect(await service.takeDue(), isNull);
      now = DateTime(2026, 12, 28, 9, 42);
      final notice = await service.takeDue();
      expect(notice?.title, '18 分钟后上课：高等数学（教3-201）');
      expect(await service.takeDue(), isNull);
      await service.addHomework('高数习题', DateTime(2026, 12, 28, 12));
      now = DateTime(2026, 12, 28, 10, 30);
      expect(await service.takeDue(), isNull, reason: '正在上课');
      now = DateTime(2026, 12, 28, 11, 41);
      expect((await service.takeDue())?.subject, '高数习题', reason: '下课了再说');
    });

    test('已经开始了才打开应用：不补', () async {
      await put([math]);
      now = DateTime(2026, 12, 28, 10, 1);
      expect(await service.takeDue(), isNull);
    });

    test('作业：前一晚和截止前两小时各一次；交了就不提醒', () async {
      final work =
          await service.addHomework('实验报告', DateTime(2026, 12, 30, 23, 59));
      now = DateTime(2026, 12, 29, 20, 0, 5);
      expect((await service.takeDue())?.plain, contains('明天 23:59截止'));
      expect(await service.takeDue(), isNull);
      now = DateTime(2026, 12, 30, 22);
      expect((await service.takeDue())?.plain, contains('还有1小时'));
      expect(await service.takeDue(), isNull);
      // 改了截止时间：重新算
      await service.addHomework('实验报告', DateTime(2027, 1, 2, 12));
      now = DateTime(2027, 1, 1, 21);
      expect(await service.takeDue(), isNotNull);
      await service.setDone(work.id, true);
      now = DateTime(2027, 1, 2, 11);
      expect(await service.takeDue(), isNull);
    });

    test('错过的只补最近一次；今晚才说明天交的不马上念一遍', () async {
      await service.addHomework('论文', DateTime(2026, 12, 30, 12));
      now = DateTime(2026, 12, 30, 11);
      expect(await service.takeDue(), isNotNull);
      expect(await service.takeDue(), isNull);
      now = DateTime(2026, 12, 30, 21);
      await service.addHomework('读后感', DateTime(2027, 1, 9));
      await service.addHomework('读后感', DateTime(2026, 12, 31, 23, 59));
      now = DateTime(2026, 12, 30, 21, 1);
      expect(await service.takeDue(), isNull);
    });
  });

  test('“高数作业交了”对得上是哪一项；分不清时不乱勾', () async {
    await service.addHomework('高数第五章习题', DateTime(2026, 12, 30));
    await service.addHomework('大物实验报告', DateTime(2026, 12, 31));
    expect(await service.finish('作业'), isNull);
    expect(await service.finish('英语作业'), isNull);
    expect(await service.finish('大学英语作业'), isNull);
    expect((await service.finish('高数作业'))?.text, '高数第五章习题');
    expect((await service.finish('报告'))?.text, '大物实验报告', reason: '只剩这一项');
    await service.addHomework('大学物理报告', DateTime(2026, 12, 31));
    expect(await service.finish('英语作文'), isNull, reason: '只剩一项也不能硬套');
  });

  test('写进提示词：平时今天明天，问到别的日子给整周', () async {
    await put([
      math,
      const Course(id: 'x', name: '大学物理', weekday: 4, from: 1, to: 2),
    ]);
    await service.addHomework('高数习题', DateTime(2026, 12, 30, 23, 59));
    now = DateTime(2026, 12, 28, 10, 30);
    final plain = service.render(now);
    expect(plain, contains('第17周'));
    expect(plain, contains('10:00-11:40 高等数学@教3-201（正在上）'));
    expect(plain, contains('后天 23:59截止（还有2天）'));
    expect(plain, isNot(contains('大学物理')));
    expect(service.render(now, query: '周四有什么课'), contains('大学物理'));
    expect(TimetableService(MemoryStorage()).render(now), '');
  });

  group('导入', () {
    test('日历文件：重复规则、单双周、提醒里的同名字段', () {
      const text = 'BEGIN:VCALENDAR\r\n'
          'BEGIN:VEVENT\r\nSUMMARY:高等数学\r\nLOCATION:教3-\r\n 201\r\n'
          'DTSTART;TZID=Asia/Shanghai:20260907T100000\r\n'
          'DTEND;TZID=Asia/Shanghai:20260907T114000\r\n'
          'RRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=3\r\n'
          'BEGIN:VALARM\r\nDTSTART:20200101T000000\r\nEND:VALARM\r\n'
          'END:VEVENT\r\n'
          'BEGIN:VEVENT\r\nSUMMARY:体育\r\nDTSTART:20260909T000000Z\r\n'
          'DTEND:20260909T014000Z\r\nRRULE:FREQ=WEEKLY;UNTIL=20260923\r\nEND:VEVENT\r\n'
          'END:VCALENDAR';
      final found = TimetableImport.parseLocal(text)!;
      expect(found.firstMonday, monday);
      final course = found.courses.first;
      expect(course.room, '教3-201');
      expect(course.weeks, {1, 3, 5});
      expect((course.start, course.end), (600, 700));
      expect(found.courses.last.weeks, {1, 2, 3});
    });

    test('带表头的 CSV', () {
      final found = TimetableImport.parseLocal('课程名称,星期,开始节数,结束节数,老师,地点,周数\n'
          '高等数学,1,3,4,张三,"教3,201",1-16\n大学物理,四,1,2,,,1-15单')!;
      expect(found.courses, hasLength(2));
      expect(found.courses.first.room, '教3,201');
      expect(found.courses.last.weekday, 4);
      expect(found.courses.last.weeks, contains(15));
      expect(TimetableImport.parseLocal('周一 1-2节 高等数学'), isNull);
    });

    test('模型写的 JSON：写到一半断了，前面的照样要；不像话的跳过', () {
      final courses = TimetableImport.fromModel('```json\n{"courses":['
          '{"name":"高等数学","weekday":1,"from":3,"to":4,"start":"","end":"","weeks":"1-16周","room":"教3-201"},'
          '{"name":"高等数学","weekday":1,"from":3,"to":4,"start":"","end":"","weeks":"1-16周","room":"教3-201"},'
          '{"name":"体育","weekday":"星期三","from":0,"to":0,"start":"14:00","end":"15:40"},'
          '{"name":"没写时间","weekday":2,"from":0,"to":0},'
          '{"name":"","weekday":2,"from":1,"to":2},{"name":"断');
      expect([for (final c in courses) c.name], ['高等数学', '体育']);
      expect(courses.last.weekday, 3);
      expect(courses.last.start, 840);
    });
  });

  group('接进陪伴', () {
    late FakeBridge bridge;
    late FakeHost host;
    late CompanionController controller;
    setUp(() async {
      bridge = FakeBridge();
      host = FakeHost();
      controller = CompanionController(
          bridge: bridge,
          storage: storage,
          apiOf: () => null,
          autoPlayOf: () => false,
          clock: () => now)
        ..host = host;
      await controller.start();
    });
    tearDown(() => controller.dispose());

    test('聊天里记作业、说交了，都能撤销', () async {
      final call = CompanionToolParser.parse({
        'name': 'add_homework',
        'args': {'text': '高数习题', 'date': '2025-12-30'}
      })!;
      final added = await controller.runReminderTool(call, 'c1');
      expect(added.notice, contains('后天 23:59'));
      final done = await controller.runReminderTool(
          CompanionToolParser.parse({
            'name': 'finish_homework',
            'args': {'text': '高数习题'}
          })!,
          'c1');
      expect(service.homework().single.done, isTrue);
      await done.undo!();
      expect(service.homework().single.done, isFalse);
      await added.undo!();
      expect(service.homework(), isEmpty);
      expect(
          CompanionToolParser.parse({
            'name': 'add_homework',
            'args': {'text': '高数习题'}
          }),
          isNull,
          reason: '没说哪天交');
    });

    test('年底说明年一月交的，年份写成今年也对；改截止时间能撤销回去', () async {
      Future<({String notice, Future<void> Function()? undo})> add(
              String date) =>
          controller.runReminderTool(
              CompanionToolParser.parse({
                'name': 'add_homework',
                'args': {'text': '论文', 'date': date}
              })!,
              'c1');
      await add('2026-01-03');
      expect(service.homework().single.due, DateTime(2027, 1, 3, 23, 59));
      final changed = await add('2027-01-08');
      expect(changed.notice, contains('改了截止时间'));
      await changed.undo!();
      expect(service.homework().single.due, DateTime(2027, 1, 3, 23, 59));
      expect((await add('2026-12-20')).notice, contains('已经过了'));
    });

    test('上课前她开口；上课时算安静', () async {
      await put([math]);
      now = DateTime(2026, 12, 28, 9, 45);
      await controller.tickNow();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(storage.messages.last.content, contains('高等数学'));
      expect(controller.inClass(DateTime(2026, 12, 28, 10, 30)), isTrue);
      expect(controller.inClass(DateTime(2026, 12, 28, 11, 45)), isFalse);
    });
  });
}
