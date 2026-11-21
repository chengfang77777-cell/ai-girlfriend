import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_mode.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/pages/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

/// 界面测试用的存储：在陪伴功能需要的接口之外，补上页面会读的几个访问器。
class UiStorage extends MemoryStorage {
  @override
  String? get apiKey => null;
  @override
  bool get autoPlayVoice => false;
  @override
  String? get currentCharacterId => testCharacter.id;
}

void main() {
  late FakeBridge bridge;
  late UiStorage storage;

  setUp(() {
    bridge = FakeBridge();
    storage = UiStorage();
  });

  Future<CompanionController> mount(
      WidgetTester tester, Widget page, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CompanionController controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        currentCharacterProvider.overrideWithValue(testCharacter),
        llmApiProvider.overrideWithValue(null),
        desktopBridgeProvider.overrideWithValue(bridge),
      ],
      child: Consumer(builder: (context, ref, _) {
        controller = ref.read(companionControllerProvider);
        return MaterialApp(theme: AppTheme.lightTheme, home: page);
      }),
    ));
    await controller.start();
    await tester.pump();
    return controller;
  }

  /// 卸载界面，让总控的定时器随 Provider 一起释放。
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('桌宠小窗：340x500 里放得下，按钮都在，能切回大窗口', (tester) async {
    await const CompanionSettings(petMode: true).save(storage);
    final controller =
        await mount(tester, const HomePage(), const Size(340, 500));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(bridge.petModes, [true]);
    expect(find.byTooltip('回到大窗口'), findsOneWidget);
    expect(find.byTooltip('语音输入'), findsOneWidget);
    expect(find.byTooltip('藏起来（点托盘图标叫她回来）'), findsOneWidget);
    expect(find.text(testCharacter.name), findsOneWidget);
    expect(find.text('工作陪伴'), findsNothing, reason: '小窗里不放大窗口的导航');
    expect(find.byType(TextField), findsOneWidget);

    // 点“藏起来”：窗口隐藏
    await tester.tap(find.byTooltip('藏起来（点托盘图标叫她回来）'));
    await tester.pump();
    expect(bridge.visibility, [false]);
    expect(controller.windowHidden, isTrue);

    // 点“回到大窗口”：退出小窗模式并保存
    tester.view.physicalSize = const Size(1280, 720);
    await tester.tap(find.byTooltip('回到大窗口'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(bridge.petModes, [true, false]);
    expect(CompanionSettings.load(storage).petMode, isFalse);
    expect(find.text('工作陪伴'), findsOneWidget);
    expect(find.text('游戏陪伴'), findsOneWidget);
    expect(find.text('陪学'), findsOneWidget);
    expect(find.byTooltip('回到大窗口'), findsNothing);
    await unmount(tester);
  });

  testWidgets('大窗口：默认不看屏幕；没有能看图的模型时点陪伴只给提示', (tester) async {
    final controller =
        await mount(tester, const HomePage(), const Size(1280, 720));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
    expect(find.text('没有在看屏幕'), findsOneWidget);
    expect(find.text('此刻，陪着你'), findsOneWidget);

    await tester.tap(find.text('游戏陪伴'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.mode, CompanionMode.chat);
    expect(find.textContaining('API Key'), findsOneWidget);
    expect(find.text('没有在看屏幕'), findsOneWidget);
    expect(bridge.captures, 0);
    expect(bridge.visibility, isEmpty);

    // 收起聊天面板只留输入框，再展开
    await tester.tap(find.byTooltip('收起聊天，只看她'));
    await tester.pump();
    expect(find.text('慢慢说，我在听'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip('展开聊天记录'));
    await tester.pump();
    expect(find.text('慢慢说，我在听'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await controller
        .updateSettings(controller.settings.copyWith(paused: true));
    await tester.pump();
    expect(find.text('陪伴已暂停'), findsOneWidget);
    await unmount(tester);
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets('设置页的桌面陪伴分区在 $width 宽度下不溢出，开关能改设置', (tester) async {
      final controller =
          await mount(tester, const SettingsPage(), Size(width, 900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 设置页是懒加载列表，分区在首屏下方，先滚过去
      await tester.scrollUntilVisible(find.text('桌面陪伴'), 300,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('桌面陪伴'), findsOneWidget);

      // 滚到能点到的位置（scrollUntilVisible 只保证被构建出来，不保证在可视区内）
      Future<void> reveal(String text, double delta) async {
        await tester.scrollUntilVisible(find.text(text), delta,
            scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
      }

      await reveal('主动搭话', 300);
      expect(controller.settings.proactive, isTrue);
      await tester.tap(find.text('主动搭话'));
      await tester.pumpAndSettle();
      expect(controller.settings.proactive, isFalse);
      expect(CompanionSettings.load(storage).proactive, isFalse);

      // 看屏幕不再是开关：这里只说明它由主页的两种陪伴控制
      await reveal('看屏幕', -300);
      expect(find.text('未开启'), findsOneWidget);
      expect(find.textContaining('工作陪伴'), findsWidgets);

      // 截图间隔可以自己调：工作陪伴默认 60 秒，游戏陪伴默认 20 秒
      expect(find.text('工作陪伴：每 60 秒看一次屏幕'), findsOneWidget);
      expect(find.text('游戏陪伴：每 20 秒看一次屏幕'), findsOneWidget);
      await controller
          .updateSettings(controller.settings.copyWith(gameShotSeconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('游戏陪伴：每 5 秒看一次屏幕'), findsOneWidget);
      expect(CompanionSettings.load(storage).gameShotSeconds, 5);

      // 语言、识图、语音各一张卡片；没填百炼密钥时用 MiMo 语音，没有试听按钮
      await reveal('语音模型', -300);
      expect(find.text('试听一句'), findsNothing);
      await reveal('识图模型', -300);
      await reveal('语言模型', -300);
      expect(find.text('测试连接'), findsWidgets);

      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -550));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await unmount(tester);
    });
  }
}
