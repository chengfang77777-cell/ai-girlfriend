import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/appearance.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/presentation/pages/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

class _Storage extends MemoryStorage {
  @override
  String? get apiKey => null;
  @override
  bool get autoPlayVoice => false;
  @override
  String? get currentCharacterId => testCharacter.id;
}

void main() {
  late _Storage storage;
  setUp(() => storage = _Storage());

  Future<void> mount(WidgetTester tester,
      {bool companion = true,
      SettingsSection? initial,
      Character character = testCharacter}) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CompanionController controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        currentCharacterProvider.overrideWithValue(character),
        llmApiProvider.overrideWithValue(null),
        desktopBridgeProvider.overrideWithValue(FakeBridge()),
      ],
      child: Consumer(builder: (context, ref, _) {
        controller = ref.read(companionControllerProvider);
        return MaterialApp(
            theme: AppTheme.lightTheme, home: SettingsPage(initial: initial));
      }),
    ));
    if (companion) await controller.start();
    await tester.pumpAndSettle();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Finder search() => find.byKey(const Key('settings-search'));

  testWidgets('每一类都能从左边打开，不报错', (tester) async {
    await mount(tester);
    for (final section in SettingsSection.values) {
      await tester.tap(find.text(section.title).first);
      await tester.pumpAndSettle();
      expect(find.text(section.subtitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  // 登记过的每一项都真的能搜到、能跳到；页面上改了名字而搜索没跟上时这里会失败
  testWidgets('搜得到的每一项，点进去都在屏幕上', (tester) async {
    await mount(tester);
    for (final MapEntry(key: id, value: title)
        in SettingsPage.searchable.entries) {
      await tester.enterText(search(), title);
      await tester.pumpAndSettle();
      final result = find.widgetWithText(ListTile, title).first;
      expect(result, findsOneWidget, reason: title);
      await tester.tap(result);
      await tester.pump();
      await tester.pump();
      final target = find.byKey(ValueKey('setting-$id'));
      expect(target, findsOneWidget, reason: '$title 不在它登记的那一类里');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getRect(target).overlaps(const Rect.fromLTWH(0, 0, 1280, 800)),
          isTrue,
          reason: title);
      expect(tester.takeException(), isNull, reason: title);
    }
  });

  // 用户问过“之前的重置音色选项咋没了”：以前只有千问语音和填了槽位的豆包 2.0 才有
  for (final (engine, vendor, label) in [
    (TtsEngines.qwenRealtime, 'dashscope', '生成音色'),
    (TtsEngines.doubao3, 'doubao_speech', '换一个音色'),
    (TtsEngines.mimo, 'mimo', '重新生成音色'),
  ]) {
    testWidgets('$engine 在「声音」里能试听、能换音色', (tester) async {
      await storage.setSetting(AppConstants.ttsEngineKey, engine);
      await ApiKeys(storage).save(ModelRole.tts, vendor, 'k');
      await mount(tester,
          initial: SettingsSection.voice,
          character: testCharacter.copyWith(voiceDescription: '温柔'));
      expect(find.text('试听一句'), findsOneWidget);
      expect(find.text(label), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('预设角色可以在挑好的几个声音里点着换，也能重新生成', (tester) async {
    await storage.setSetting(
        AppConstants.ttsEngineKey, TtsEngines.qwenRealtime);
    await ApiKeys(storage).save(ModelRole.tts, 'dashscope', 'k');
    await mount(tester,
        initial: SettingsSection.voice,
        character: PresetCharacters.getPresets().first);
    for (final label in ['声音 1', '声音 2', '声音 3', '试听一句', '重新生成音色']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('新做的'), findsNothing);
    expect(
        tester
            .widget<ChoiceChip>(find.byKey(const Key('voice-sample-0')))
            .selected,
        isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('按意思也搜得到；没有的说没有；没开桌面陪伴时不列出用不了的', (tester) async {
    await mount(tester);
    await tester.enterText(search(), '夜间');
    await tester.pumpAndSettle();
    expect(find.text('深色模式'), findsOneWidget);
    await tester.enterText(search(), '不存在的设置');
    await tester.pumpAndSettle();
    expect(find.textContaining('没有找到'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));

    await mount(tester, companion: false);
    await tester.enterText(search(), '开放麦');
    await tester.pumpAndSettle();
    expect(find.textContaining('没有找到'), findsOneWidget);
  });

  testWidgets('不常用的收在「更多选项」里', (tester) async {
    await mount(tester, initial: SettingsSection.companion);
    expect(find.text('应用名单'), findsNothing);
    await tester.ensureVisible(find.text('更多选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更多选项'));
    await tester.pumpAndSettle();
    expect(find.text('应用名单'), findsOneWidget);
  });

  testWidgets('选深色会记下来', (tester) async {
    await mount(tester, initial: SettingsSection.look);
    await tester.tap(find.text('深色'));
    await tester.pumpAndSettle();
    expect(storage.values['theme_mode'], 'dark');
    final container =
        ProviderScope.containerOf(tester.element(find.byType(SettingsPage)));
    expect(container.read(themeModeProvider), ThemeMode.dark);
  });
}
