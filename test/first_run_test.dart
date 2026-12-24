import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/data/backup_service.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/user_profile.dart';
import 'package:ai_girlfriend/domain/appearance.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/main.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/presentation/pages/character_create_page.dart';
import 'package:ai_girlfriend/presentation/pages/onboarding_page.dart';
import 'package:ai_girlfriend/presentation/pages/startup_error_page.dart';
import 'package:ai_girlfriend/presentation/widgets/character_portrait.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

class _Storage extends MemoryStorage {
  final presets = PresetCharacters.getPresets();
  @override
  String? get apiKey => null;
  @override
  bool get autoPlayVoice => false;
  @override
  String? get currentCharacterId => presets.first.id;
  @override
  Character? getCharacter(String id) =>
      presets.where((c) => c.id == id).firstOrNull;
  @override
  List<Character> getAllCharacters() => presets;
}

void main() {
  tearDown(() => AppTheme.isDark = false);

  Future<void> mount(WidgetTester tester, Widget page,
      {_Storage? storage}) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          storageServiceProvider.overrideWithValue(storage ?? _Storage())
        ],
        child: MaterialApp(theme: AppTheme.current, home: page)));
    await tester.pumpAndSettle();
  }

  test('每个预设角色都有自己的头像，图片真的在', () {
    for (final character in PresetCharacters.getPresets()) {
      final model = CharacterPortrait.modelOf(character);
      expect(model, isNotNull, reason: character.name);
      expect(File('assets/images/portraits/$model.webp').existsSync(), isTrue);
      expect(File(character.avatarImagePath!).existsSync(), isTrue);
    }
  });

  testWidgets('第一次打开：选人、跳过密钥、告诉她怎么叫你', (tester) async {
    final storage = _Storage();
    await mount(tester, const OnboardingPage(), storage: storage);
    await tester.tap(find.text('蕾姆'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('就选蕾姆'));
    await tester.pumpAndSettle();
    expect(find.text('让蕾姆开口说话'), findsOneWidget);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(OnboardingPage)));
    expect(container.read(currentCharacterIdProvider), 'preset_07');
    await tester.tap(find.text('先跳过'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '阿哲');
    await tester.tap(find.text('去见蕾姆'));
    await tester.pump();
    expect(storage.values[UserProfile.nicknameKey], '阿哲');
    expect(storage.values[AppConstants.onboardedKey], isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('自定义角色必须年满 18 岁', (tester) async {
    await mount(tester, const CharacterCreatePage());
    final age = find.widgetWithText(TextFormField, '年龄');
    final save = find.widgetWithText(FilledButton, '创建角色');
    for (final (text, error) in [('17', '她必须年满 18 岁'), ('abc', '请输入有效的年龄')]) {
      await tester.enterText(age, text);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text(error), findsOneWidget);
    }
    await tester.enterText(age, '18');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('她必须年满 18 岁'), findsNothing);
  });

  testWidgets('切换深色：已经画出来的页面跟着变，不重新创建', (tester) async {
    final storage = _Storage();
    globalStorageService = storage;
    storage.values[AppConstants.onboardedKey] = true;
    await tester.pumpWidget(ProviderScope(
        overrides: [storageServiceProvider.overrideWithValue(storage)],
        child: const AiGirlfriendApp()));
    await tester.pump(const Duration(milliseconds: 100));
    Color? titleColor() =>
        tester.widget<Text>(find.text('AI 女友')).style?.color;
    final light = titleColor();
    final element = tester.element(find.text('AI 女友'));
    final container = ProviderScope.containerOf(element);
    container.read(themeModeProvider.notifier).state = ThemeMode.dark;
    await tester.pump();
    // 主题颜色有 200 毫秒过渡
    await tester.pump(const Duration(milliseconds: 210));
    expect(AppTheme.isDark, isTrue);
    expect(titleColor(), isNot(light));
    expect(tester.element(find.text('AI 女友')), same(element));

    // 换人会记住，下次打开还是她
    container.read(currentCharacterIdProvider.notifier).state = 'preset_06';
    await tester.pump();
    expect(storage.values[AppConstants.currentCharKey], 'preset_06');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('数据打不开：说清楚原因，可以重试、换回备份', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ai_gf_error_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final backups = BackupService(dir.path);
    File('${dir.path}/messages.hive').writeAsStringSync('x');
    await tester.runAsync(() => backups.create(BackupReason.manual));
    var retries = 0;
    await tester.pumpWidget(StartupErrorApp(
        error: const FormatException('bad'),
        backups: backups,
        onRetry: () async => retries++));
    await tester.pump();
    expect(find.text('聊天数据没能打开'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(retries, 1);
    await tester.runAsync(() async {
      await tester.tap(find.textContaining('恢复 '));
      // 真的写文件，机器忙的时候会慢一点
      for (var i = 0; i < 100 && retries < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    expect(retries, 2);
    expect(
        File('${backups.root}/restore_pending.txt').existsSync(), isTrue);
  });
}
