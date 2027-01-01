import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/domain/background_provider.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_mode.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/pages/settings_page.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      WidgetTester tester, Widget page, Size size,
      {bool room = false}) async {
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
        if (room)
          currentRoomProvider.overrideWithValue(
              (id: 'suwan', name: '宿舍', model: 'unused')),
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
    await const CompanionSettings(petMode: true, petSeeThrough: false)
        .save(storage);
    final controller =
        await mount(tester, const HomePage(), const Size(340, 500));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(bridge.petModes, [true]);
    expect(find.byTooltip('回到大窗口'), findsOneWidget);
    expect(find.byTooltip('语音输入'), findsOneWidget);
    expect(find.byTooltip('隐藏（点击托盘图标恢复）'), findsOneWidget);
    expect(find.text(testCharacter.name), findsOneWidget);
    expect(find.text('工作陪伴'), findsNothing, reason: '小窗里不放大窗口的导航');
    expect(find.byType(TextField), findsOneWidget);

    // 点“藏起来”：窗口隐藏
    await tester.tap(find.byTooltip('隐藏（点击托盘图标恢复）'));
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

  testWidgets('桌宠去掉背景：平时只有她，鼠标移上来才有按钮和输入框，移开一会儿收起来', (tester) async {
    await const CompanionSettings(petMode: true).save(storage);
    final controller =
        await mount(tester, const HomePage(), const Size(340, 580));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(controller.seeThrough, isTrue);
    expect(bridge.seeThrough, [true]);
    expect(find.byType(TextField), findsNothing);
    expect(find.byTooltip('回到大窗口'), findsNothing);
    expect(bridge.hitRegions, hasLength(1), reason: '只有她身上能点');
    expect(tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.transparent);

    bridge.hover.add(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('回到大窗口'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: '点了「输入文字」才有输入框');
    expect(bridge.hitRegions, hasLength(2), reason: '露出来的按钮也能点');
    final bar = bridge.hitRegions.last;
    await tester.tap(find.byTooltip('输入文字'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsOneWidget);
    expect(bridge.hitRegions.last.height, greaterThan(bar.height),
        reason: '输入框那一块也能点');
    expect(tester.takeException(), isNull);

    // 打了一半字时不收
    await tester.enterText(find.byType(TextField), '等等');
    bridge.hover.add(false);
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pump(const Duration(seconds: 7));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TextField), findsNothing);
    expect(bridge.hitRegions, hasLength(1));
    await unmount(tester);
  });

  testWidgets('切到桌宠再切回来，番茄钟照走，头顶看得到剩余时间', (tester) async {
    final controller =
        await mount(tester, const HomePage(), const Size(1280, 720));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('陪学'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('开始陪学'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    tester.view.physicalSize = const Size(340, 580);
    await controller
        .updateSettings(controller.settings.copyWith(petMode: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    final clock = find.textContaining(RegExp(r'^\d+:\d\d$'));
    expect(clock, findsOneWidget);
    tester.view.physicalSize = const Size(1280, 720);
    await controller
        .updateSettings(controller.settings.copyWith(petMode: false));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('暂停'), findsOneWidget, reason: '还在计时');
    await unmount(tester);
  });

  testWidgets('陪学时按住说话键也能说：麦克风在输入框旁边，看得到正在听', (tester) async {
    final controller =
        await mount(tester, const HomePage(), const Size(1280, 720));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('陪学'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    final draft = find.byKey(const Key('study-draft'));
    final mic = find.byKey(const Key('mic-button'));
    expect(mic, findsOneWidget, reason: '顶栏那个挪过来了，不留两个');
    expect(tester.getRect(mic).left,
        greaterThanOrEqualTo(tester.getRect(draft).right));
    expect((tester.getCenter(mic).dy - tester.getCenter(draft).dy).abs(),
        lessThan(24));
    bridge.ptt.add(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    if (bridge.micStarts > 0) {
      expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
      // 又按了别的键：是快捷键，收起来不发
      bridge.pttCancelled.add(null);
      await tester.pump();
      expect(bridge.micStops, 1);
      expect(controller.voice.state, VoiceInputState.off);
    } else {
      expect(find.textContaining('语音输入需要先'), findsOneWidget);
    }
    await unmount(tester);
  });

  testWidgets('主界面能一键关掉环境音，再点恢复；窄窗口里也在', (tester) async {
    for (final size in [const Size(1280, 720), const Size(520, 720)]) {
      final controller =
          await mount(tester, const HomePage(), size, room: true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      final button = find.byKey(const Key('weather-sound-toggle'));
      expect(button, findsOneWidget);
      expect(controller.settings.weatherSound, isTrue);
      await tester.tap(button);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(CompanionSettings.load(storage).weatherSound, isFalse);
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
      expect(find.byTooltip('打开环境音'), findsOneWidget);
      await controller
          .updateSettings(controller.settings.copyWith(weatherVolume: 0));
      await tester.tap(button);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(controller.settings.weatherSound, isTrue);
      expect(controller.settings.weatherVolume,
          CompanionSettings.defaultWeatherVolume, reason: '打开就要听得见');
      expect(find.byIcon(Icons.volume_up_rounded), findsOneWidget);
      await unmount(tester);
    }
  });

  testWidgets('鼠标停在喇叭上出来音量条：拖着调，拉到底就是关，移开收起来', (tester) async {
    final controller = await mount(
        tester, const HomePage(), const Size(1280, 720),
        room: true);
    await tester.pump(const Duration(milliseconds: 100));
    final button = find.byKey(const Key('weather-sound-toggle'));
    final slider = find.byKey(const Key('weather-volume-quick'));
    expect(slider, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(button));
    await tester.pump();
    await tester.pump();
    expect(slider, findsOneWidget);
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(slider);
    expect(bar.top, greaterThanOrEqualTo(tester.getRect(button).bottom));
    expect(bar.right, lessThan(1280));
    expect(bar.height, lessThan(60));

    await tester.tapAt(Offset(bar.left + bar.width * .75, bar.center.dy));
    await tester.pump();
    await tester.pump();
    final set = CompanionSettings.load(storage).weatherVolume;
    expect(set, greaterThan(.65));
    expect(set, lessThan(.9));
    await tester.tapAt(Offset(bar.left + 2, bar.center.dy));
    await tester.pump();
    await tester.pump();
    expect(controller.settings.weatherSound, isFalse);
    expect(controller.settings.weatherVolume, set, reason: '原来的音量要记住');
    await tester.tap(button);
    await tester.pump();
    await tester.pump();
    expect(controller.settings.weatherSound, isTrue);
    expect(controller.settings.weatherVolume, set);

    await mouse.moveTo(const Offset(300, 400));
    await tester.pump(const Duration(milliseconds: 100));
    expect(slider, findsOneWidget, reason: '留一点空当');
    await tester.pump(const Duration(milliseconds: 400));
    expect(slider, findsNothing);
    await unmount(tester);
  });

  testWidgets('全屏：顶栏按钮和 F11 都能进出，Esc 退出', (tester) async {
    await mount(tester, const HomePage(), const Size(1280, 720));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('全屏（F11）'));
    await tester.pump();
    await tester.pump();
    expect(bridge.fullscreen, isTrue);
    expect(find.byTooltip('退出全屏（F11 或 Esc）'), findsOneWidget);
    await tester.tap(find.byType(TextField).first);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump();
    expect(bridge.fullscreen, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    await tester.pump();
    expect(bridge.fullscreen, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pump();
    await tester.pump();
    expect(bridge.fullscreen, isFalse);
    await unmount(tester);
  });

  testWidgets('大窗口：默认不看屏幕；没有能看图的模型时点陪伴只给提示', (tester) async {
    final controller =
        await mount(tester, const HomePage(), const Size(1280, 720));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
    expect(find.text('未读取屏幕'), findsOneWidget);
    expect(find.text('在线'), findsOneWidget);

    await tester.tap(find.text('游戏陪伴'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.mode, CompanionMode.chat);
    expect(find.textContaining('API Key'), findsOneWidget);
    expect(find.text('未读取屏幕'), findsOneWidget);
    expect(bridge.captures, 0);
    expect(bridge.visibility, isEmpty);

    // 收起聊天面板只留输入框，再展开
    await tester.tap(find.byTooltip('收起聊天'));
    await tester.pump();
    expect(find.text('聊天记录'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip('展开聊天记录'));
    await tester.pump();
    expect(find.text('聊天记录'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await controller
        .updateSettings(controller.settings.copyWith(paused: true));
    await tester.pump();
    expect(find.text('陪伴已暂停'), findsOneWidget);
    await unmount(tester);
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets('设置页的桌面陪伴分区在 $width 宽度下不溢出，开关能改设置', (tester) async {
      final controller = await mount(
          tester,
          const SettingsPage(initial: SettingsSection.companion),
          Size(width, 900));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      Future<void> reveal(String text) async {
        await tester.ensureVisible(find.text(text));
        await tester.pumpAndSettle();
      }

      await reveal('主动搭话');
      expect(controller.settings.proactive, isTrue);
      await tester.tap(find.text('主动搭话'));
      await tester.pumpAndSettle();
      expect(controller.settings.proactive, isFalse);
      expect(CompanionSettings.load(storage).proactive, isFalse);

      // 看屏幕不再是开关：这里只说明它由主页的两种陪伴控制
      await reveal('看屏幕');
      expect(find.text('未开启'), findsOneWidget);
      expect(find.textContaining('工作陪伴'), findsWidgets);

      // 截图间隔可以自己调：工作陪伴默认 60 秒，游戏陪伴默认 20 秒
      expect(find.text('工作陪伴：每 60 秒读取一次屏幕'), findsOneWidget);
      expect(find.text('游戏陪伴：每 20 秒读取一次屏幕'), findsOneWidget);
      await controller
          .updateSettings(controller.settings.copyWith(gameShotSeconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('游戏陪伴：每 5 秒读取一次屏幕'), findsOneWidget);
      expect(CompanionSettings.load(storage).gameShotSeconds, 5);

      await unmount(tester);

      // 语言、识图、语音各一张卡片；没填百炼密钥时用 MiMo 语音，没有试听按钮
      await mount(tester, const SettingsPage(initial: SettingsSection.models),
          Size(width, 900));
      await tester.pumpAndSettle();
      for (final title in ['语音输入', '语音模型', '识图模型', '语言模型']) {
        await reveal(title);
      }
      // 四种模型都能测试连接（以前语音模型、语音输入没有）
      expect(find.text('测试连接'), findsNWidgets(4));
      await unmount(tester);
      await mount(tester, const SettingsPage(initial: SettingsSection.voice),
          Size(width, 900));
      await tester.pumpAndSettle();
      expect(find.text('试听'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  }
}
