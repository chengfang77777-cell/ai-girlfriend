import 'package:ai_girlfriend/data/user_profile.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/presentation/widgets/user_profile_card.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  group('写进提示词的话', () {
    test('什么都没填时不写', () {
      expect(const UserProfile().describe(DateTime(2026, 11, 14)), '');
    });

    test('名字和称呼', () {
      final now = DateTime(2026, 11, 14);
      expect(const UserProfile(name: '阿哲').describe(now),
          allOf(startsWith('关于我：我叫阿哲。'), contains('别拿称呼当每句话的开头')));
      expect(const UserProfile(nickname: '小哲').describe(now),
          startsWith('关于我：你平时叫我「小哲」。'));
      expect(const UserProfile(name: '阿哲', nickname: '小哲').describe(now),
          startsWith('关于我：我叫阿哲，你平时叫我「小哲」。'));
    });

    test('生日：当天、前一天、一周内、平时', () {
      const profile = UserProfile(birthdayMonth: 12, birthdayDay: 7);
      expect(profile.describe(DateTime(2026, 12, 7, 23)), contains('今天（12月7日）是我的生日'));
      expect(profile.describe(DateTime(2026, 12, 6)), contains('明天（12月7日）是我的生日'));
      expect(profile.describe(DateTime(2026, 12, 2)), contains('还有5天'));
      expect(profile.describe(DateTime(2026, 11, 14)), '关于我：我的生日是12月7日。');
      // 今年的已经过了：算到明年
      expect(profile.daysToBirthday(DateTime(2026, 12, 8)), 364);
    });

    test('2 月 29 日的生日在平年按 2 月 28 日过', () {
      const profile = UserProfile(birthdayMonth: 2, birthdayDay: 29);
      expect(profile.daysToBirthday(DateTime(2027, 2, 28)), 0);
      expect(profile.daysToBirthday(DateTime(2028, 2, 28)), 1);
    });

    test('在一起的天数和周年', () {
      final profile = UserProfile(anniversary: DateTime(2025, 11, 14));
      expect(profile.daysTogether(DateTime(2025, 11, 14)), 1);
      expect(profile.describe(DateTime(2026, 11, 14, 9)),
          '关于我：我们是2025年11月14日在一起的，今天是第366天，正好是1周年纪念日。');
      expect(profile.describe(DateTime(2026, 3, 1)), contains('今天是第108天。'));
      // 填成了将来的日子：不算
      expect(profile.describe(DateTime(2025, 1, 1)), '关于我：');
    });
  });

  test('保存后能原样读回来；乱填的生日当作没填', () async {
    final storage = MemoryStorage();
    await UserProfile(
            name: '  阿哲 ',
            nickname: '哥哥',
            birthdayMonth: 12,
            birthdayDay: 7,
            anniversary: DateTime(2025, 5, 20))
        .save(storage);
    final loaded = UserProfile.load(storage);
    expect(loaded.name, '阿哲');
    expect(loaded.nickname, '哥哥');
    expect((loaded.birthdayMonth, loaded.birthdayDay), (12, 7));
    expect(loaded.anniversary, DateTime(2025, 5, 20));

    storage.values[UserProfile.birthdayKey] = '2-31';
    expect(UserProfile.load(storage).hasBirthday, isFalse);
    storage.values[UserProfile.nameKey] = '很长' * 20;
    expect(UserProfile.load(storage).name.length, UserProfile.maxNameLength);
  });

  test('聊天时她能看到你填的资料', () async {
    final storage = MemoryStorage();
    await const UserProfile(name: '阿哲', birthdayMonth: 11, birthdayDay: 11)
        .save(storage);
    final controller = CompanionController(
      bridge: FakeBridge(),
      storage: storage,
      apiOf: () => null,
      autoPlayOf: () => true,
      clock: () => DateTime(2026, 11, 11, 15),
    );
    addTearDown(controller.dispose);
    final situation = controller.buildSituation('c1');
    expect(situation, contains('我叫阿哲。'));
    expect(situation, contains('今天（11月11日）是我的生日。'));
  });

  testWidgets('设置里填名字和生日，点保存后写进本机设置', (tester) async {
    final storage = MemoryStorage();
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [storageServiceProvider.overrideWithValue(storage)],
        child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(child: UserProfileCard())))));
    expect(find.text('还没有填'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('profile-save')))
            .onPressed,
        isNull);

    await tester.enterText(find.byKey(const Key('profile-name')), '阿哲');
    await tester.pump();
    expect(find.text('有改动，点「保存」后生效'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-birthday-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 月').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('profile-birthday-day')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('7 日').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('profile-save')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final saved = UserProfile.load(storage);
    expect(saved.name, '阿哲');
    expect((saved.birthdayMonth, saved.birthdayDay), (12, 7));
    expect(find.textContaining('已保存'), findsWidgets);
  });

  testWidgets('窄窗口里不溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [storageServiceProvider.overrideWithValue(MemoryStorage())],
        child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(child: UserProfileCard())))));
    expect(tester.takeException(), isNull);
  });
}
