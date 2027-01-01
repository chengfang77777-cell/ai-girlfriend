import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/timetable_service.dart';
import 'package:ai_girlfriend/presentation/pages/timetable_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  setUp(() => storage = MemoryStorage());
  TimetableService service() => TimetableService(storage);

  Future<void> mount(WidgetTester tester, {double width = 1100}) async {
    tester.view.physicalSize = Size(width, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [storageServiceProvider.overrideWithValue(storage)],
      child:
          MaterialApp(theme: AppTheme.lightTheme, home: const TimetablePage()),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('手动加一节课：写错会提示，存好就出现在课表里，也能删', (tester) async {
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('course-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('course-name')), '高等数学');
    await tester.enterText(find.byKey(const ValueKey('course-start')), '八点');
    await tester.tap(find.byKey(const ValueKey('course-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('格式为 08:00'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('course-start')), '08:00');
    await tester.enterText(find.byKey(const ValueKey('course-end')), '09:40');
    await tester.tap(find.byKey(const ValueKey('course-save')));
    await tester.pumpAndSettle();
    final course = service().load().courses.single;
    expect((course.start, course.end), (480, 580));
    await tester.tap(find.byKey(ValueKey('course-${course.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(service().load().courses, isEmpty);
  });

  testWidgets('粘贴带表头的表格：先核对、选第几周，再存', (tester) async {
    await mount(tester);
    await tester.tap(find.byKey(const ValueKey('timetable-text')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('timetable-paste')),
        '课程名称,星期,开始节数,结束节数,老师,地点,周数\n高等数学,1,3,4,张三,教3,1-16\n大学物理,4,1,2,,,1-15单');
    await tester.tap(find.byKey(const ValueKey('timetable-paste-ok')));
    await tester.pumpAndSettle();
    expect(find.text('识别到 2 节课，请核对'), findsOneWidget);
    final ok = find.byKey(const ValueKey('timetable-import-ok'));
    expect(tester.widget<FilledButton>(ok).onPressed, isNull,
        reason: '没选第几周不能存');
    await tester.tap(find.byKey(const ValueKey('timetable-import-week')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第 3 周').last);
    await tester.pumpAndSettle();
    await tester.tap(ok);
    await tester.pumpAndSettle();
    final table = service().load();
    expect(table.courses, hasLength(2));
    expect(table.weekOf(DateTime.now()), 3);
    expect(find.text('大学物理'), findsOneWidget);
  });

  testWidgets('作业：列出来，勾掉，窄窗口也不溢出', (tester) async {
    await service()
        .addHomework('高数习题', DateTime.now().add(const Duration(days: 2)));
    await service().save(const Timetable(courses: [
      Course(id: 'a', name: '很长很长很长的课程名称实验课', weekday: 1, from: 1, to: 2)
    ]));
    await mount(tester, width: 480);
    expect(find.text('高数习题'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(service().homework().single.done, isTrue);
    expect(find.text('已交'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
