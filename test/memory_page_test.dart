import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/domain/companion/mood_service.dart';
import 'package:ai_girlfriend/domain/companion/reminder_service.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/presentation/pages/memory_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

class _Storage extends MemoryStorage {
  @override
  Character? getCharacter(String id) =>
      id == testCharacter.id ? testCharacter : null;
}

void main() {
  late _Storage storage;
  final now = DateTime.now();
  String dateKey(DateTime day) => MemoryService.dateKey(day);

  setUp(() {
    storage = _Storage();
    storage.values['companion_memory_v1:c1'] = {
      'summary': '我们认识快一个月了。',
      'facts': [
        '养了一只叫团子的猫',
        {
          'id': 'f1',
          'text': '不吃香菜',
          'category': MemoryCategories.preference,
          'created': DateTime(now.year, 3, 4).millisecondsSinceEpoch,
          'pinned': true,
        },
      ],
      'events': [
        {
          'id': 'e1',
          'text': '面试',
          'date': dateKey(now.add(const Duration(days: 1))),
          'part': 'afternoon',
        },
      ],
      'diary': {dateKey(now): '今天他说起了团子。'},
    };
  });

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        currentCharacterIdProvider.overrideWith((ref) => testCharacter.id),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme, home: const MemoryPage()),
    ));
    await tester.pumpAndSettle();
  }

  MemoryService memory() => MemoryService(storage);

  testWidgets('到点叫你的事列得出来、可以取消', (tester) async {
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 21, 30);
    await ReminderService(storage).add('吃药', tomorrow);
    await mount(tester);
    expect(find.text('吃药'), findsOneWidget);
    expect(find.text('明天 21:30'), findsOneWidget);
    await tester.tap(find.byTooltip('取消这条提醒'));
    await tester.pumpAndSettle();
    expect(find.text('吃药'), findsNothing);
    expect(ReminderService(storage).all(), isEmpty);
  });

  testWidgets('别的角色知道的基本情况也列出来，在这里能改掉', (tester) async {
    storage.characters['c2'] = testCharacter.copyWith(id: 'c2', name: '小白');
    await memory().remember('c2', '在读大三', category: MemoryCategories.basic);
    await mount(tester);
    expect(find.text('她也知道的'), findsOneWidget);
    await tester.tap(find.text('在读大三'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('让她忘掉'));
    await tester.pumpAndSettle();
    expect(find.text('在读大三'), findsNothing);
    expect(memory().load('c2').facts, isEmpty);
  });

  testWidgets('分类列出她记得的事、你说过要发生的事、摘要和日记', (tester) async {
    await mount(tester);
    expect(find.text('小夏记得的事'), findsOneWidget);
    expect(find.text('喜好'), findsOneWidget);
    expect(find.text('其他'), findsOneWidget);
    expect(find.text('不吃香菜'), findsOneWidget);
    expect(find.text('3月4日记下 · 你让她记的'), findsOneWidget);
    expect(find.text('养了一只叫团子的猫'), findsOneWidget);
    expect(find.text('她自己整理的'), findsOneWidget, reason: '旧数据没有时间');
    expect(find.text('面试'), findsOneWidget);
    expect(find.text('明天下午'), findsOneWidget);
    expect(find.text('我们认识快一个月了。'), findsOneWidget);
    expect(find.text('今天他说起了团子。'), findsOneWidget);
    // 她现在的心情和亲密度
    expect(find.byKey(const ValueKey('memory-mood')), findsOneWidget);
    expect(find.text('现在：平常'), findsOneWidget);
    expect(find.textContaining('亲密度：刚在一起不久'), findsOneWidget);
  });

  testWidgets('还在生气时写出你这边的说法', (tester) async {
    await MoodService(storage).afterExchange(testCharacter.id,
        userText: '闭嘴', herEmotion: 'angry');
    await mount(tester);
    expect(find.text('现在：还在生气（你刚才对她说了很伤人的话）'), findsOneWidget);
  });

  testWidgets('点一条可以改，也可以让她忘掉；可以手动加一条', (tester) async {
    await mount(tester);
    await tester.tap(find.text('不吃香菜'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('memory-fact-text')), '不吃香菜和葱');
    await tester.tap(find.byKey(const ValueKey('memory-fact-save')));
    await tester.pumpAndSettle();
    expect(find.text('不吃香菜和葱'), findsOneWidget);
    expect(memory().load('c1').facts.firstWhere((f) => f.id == 'f1').text,
        '不吃香菜和葱');

    await tester.tap(find.text('养了一只叫团子的猫'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('让她忘掉'));
    await tester.pumpAndSettle();
    expect(find.text('养了一只叫团子的猫'), findsNothing);
    expect(memory().load('c1').factTexts, ['不吃香菜和葱']);

    await tester.tap(find.byKey(const ValueKey('memory-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('memory-fact-text')), '周末喜欢睡懒觉');
    await tester.tap(find.byKey(const ValueKey('memory-fact-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(MemoryCategories.habit).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('memory-fact-save')));
    await tester.pumpAndSettle();
    final added = memory().load('c1').facts.last;
    expect(added.text, '周末喜欢睡懒觉');
    expect(added.category, MemoryCategories.habit);
    expect(added.pinned, isTrue);
    expect(find.text('周末喜欢睡懒觉'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('不用她记的事可以划掉', (tester) async {
    await mount(tester);
    await tester.tap(find.byTooltip('不用她记这件事了'));
    await tester.pumpAndSettle();
    expect(find.text('面试'), findsNothing);
    expect(memory().load('c1').events, isEmpty);
  });
}
