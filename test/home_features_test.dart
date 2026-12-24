import 'dart:convert';

import 'package:ai_girlfriend/core/chat_search.dart';
import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/pages/settings_page.dart';
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

/// 和真的存储一样：消息按时间排好，同一个 id 只有一条。
class _Storage extends MemoryStorage {
  @override
  String? get apiKey => 'key';
  @override
  bool get autoPlayVoice => false;
  @override
  String? get currentCharacterId => testCharacter.id;
  @override
  Future<void> addMessage(Message message) async {
    messages
      ..removeWhere((m) => m.id == message.id)
      ..add(message)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
  }

  @override
  Future<void> deleteMessage(String id) async =>
      messages.removeWhere((m) => m.id == id);
  @override
  Future<void> clearMessages(String characterId) async =>
      messages.removeWhere((m) => m.characterId == characterId);
  @override
  Future<void> flush() async {}
}

void main() {
  late _Storage storage;
  late List<Map<String, dynamic>> requests;
  late http.StreamedResponse Function() respond;

  Message line(int i, String text, {bool user = false}) => Message(
      id: 'm$i',
      characterId: testCharacter.id,
      role: user ? 'user' : 'assistant',
      content: text,
      timestamp: DateTime(2026, 12, 1, 8).add(Duration(minutes: i)));

  http.StreamedResponse reply(String text) => http.StreamedResponse(
      Stream.fromIterable([
        'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {
                    'content': jsonEncode(
                        {'emotion': 'neutral', 'action': 'talk', 'reply': text})
                  }
                }
              ]
            })}\n\n',
        'data: [DONE]\n\n',
      ].map(utf8.encode)),
      200);

  setUp(() {
    storage = _Storage();
    requests = [];
    respond = () => reply('换个说法');
  });

  Future<void> settle(WidgetTester tester, {int rounds = 16}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = DeepSeekApi(
        apiKey: 'key',
        maxRetries: 1,
        client: MockClient.streaming((request, body) async {
          requests.add(jsonDecode(await body.bytesToString())
              as Map<String, dynamic>);
          return respond();
        }));
    late CompanionController controller;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(storage),
        currentCharacterIdProvider.overrideWith((ref) => testCharacter.id),
        llmApiProvider.overrideWithValue(api),
        desktopBridgeProvider.overrideWithValue(FakeBridge()),
      ],
      child: Consumer(builder: (context, ref, _) {
        controller = ref.read(companionControllerProvider);
        return MaterialApp(theme: AppTheme.lightTheme, home: const HomePage());
      }),
    ));
    await controller.start();
    await settle(tester, rounds: 6);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  }

  Future<void> ctrl(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  test('查找：新的在前，不分大小写，空的不算', () {
    final messages = [line(0, 'Hello 你好'), line(1, '晚安'), line(2, 'hello')];
    expect(searchMessages(messages, ' HELLO '), [2, 0]);
    expect(searchMessages(messages, '  '), isEmpty);
    expect(searchMessages(messages, '没有的'), isEmpty);
  });

  testWidgets('Ctrl+F 查找：几百条以前的那句也能跳过去，标出命中的词；Esc 关掉', (tester) async {
    storage.messages.addAll([
      for (var i = 0; i < 400; i++)
        line(i,
            i == 7 ? '那家红薯店叫暖冬' : '第 $i 句${'，今天也聊了很久' * (i % 9)}',
            user: i.isEven)
    ]);
    await mount(tester);
    expect(find.text('那家红薯店叫暖冬'), findsNothing);

    await ctrl(tester, LogicalKeyboardKey.keyF);
    expect(find.text('在你们的聊天里找'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '暖冬');
    await settle(tester, rounds: 40);
    expect(find.text('1 / 1'), findsOneWidget);
    final hit = find.textContaining('那家红薯店', findRichText: true);
    expect(hit, findsOneWidget);
    expect(tester.getRect(hit).top, inInclusiveRange(100, 600),
        reason: '在看得见的地方');

    await tester.enterText(find.byType(TextField).first, '没聊过的词');
    await settle(tester, rounds: 3);
    expect(find.text('没找到'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester, rounds: 3);
    expect(find.text('在你们的聊天里找'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('查找有多处命中：回车往更早的跳，再按下面的箭头回来', (tester) async {
    storage.messages.addAll([
      for (var i = 0; i < 60; i++) line(i, i % 20 == 0 ? '猫 $i' : '别的 $i')
    ]);
    await mount(tester);
    await ctrl(tester, LogicalKeyboardKey.keyF);
    await tester.enterText(find.byType(TextField).first, '猫');
    await settle(tester);
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.byTooltip('更早的一条（回车）'));
    await settle(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.textContaining('猫 20', findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('更近的一条'));
    await settle(tester);
    expect(find.text('1 / 3'), findsOneWidget);
  });

  testWidgets('重说：换掉她最新那句，你那句不会存第二遍，也告诉模型原来怎么说的', (tester) async {
    storage.messages.addAll([line(0, '在吗', user: true), line(1, '在的')]);
    await mount(tester);
    await ctrl(tester, LogicalKeyboardKey.keyR);
    await settle(tester);
    expect(requests, hasLength(1));
    expect(jsonEncode(requests.single), contains('你刚才回的是“在的”'));
    expect(storage.messages.map((m) => m.content), ['在吗', '换个说法']);
    expect(find.text('在的'), findsNothing);
  });

  testWidgets('重说失败：原来那句放回去，不会丢', (tester) async {
    storage.messages.addAll([line(0, '在吗', user: true), line(1, '在的')]);
    respond = () => http.StreamedResponse(const Stream.empty(), 500);
    await mount(tester);
    await ctrl(tester, LogicalKeyboardKey.keyR);
    await settle(tester);
    expect(storage.messages.map((m) => m.content), ['在吗', '在的']);
    expect(find.text('在的'), findsOneWidget);
    expect(find.text('重发'), findsNothing, reason: '你那句早就送到了');
  });

  testWidgets('她主动说的、还没回的不能重说', (tester) async {
    storage.messages.addAll([line(0, '早安'), line(1, '早餐吃了吗')]);
    await mount(tester);
    await ctrl(tester, LogicalKeyboardKey.keyR);
    await settle(tester, rounds: 4);
    expect(requests, isEmpty);
    expect(storage.messages, hasLength(2));
  });

  testWidgets('删除一条可以撤销', (tester) async {
    storage.messages.addAll([line(0, '甲', user: true), line(1, '乙')]);
    await mount(tester);
    await tester.tap(find.text('甲'), buttons: kSecondaryButton);
    await settle(tester, rounds: 6);
    await tester.tap(find.text('删除'));
    await settle(tester);
    expect(storage.messages.map((m) => m.content), ['乙']);
    await tester.tap(find.text('撤销'));
    await settle(tester);
    expect(storage.messages.map((m) => m.content), ['甲', '乙']);
    expect(find.text('甲'), findsOneWidget);
  });

  testWidgets('清除全部聊天：先问一遍，清完可以撤销', (tester) async {
    storage.messages.addAll([line(0, '甲', user: true), line(1, '乙')]);
    await mount(tester);
    await tester.tap(find.byTooltip('更多'));
    await settle(tester, rounds: 8);
    await tester.tap(find.text('清除聊天记录'));
    await settle(tester, rounds: 8);
    await tester.tap(find.text('取消'));
    await settle(tester, rounds: 8);
    expect(storage.messages, hasLength(2));

    await tester.tap(find.byTooltip('更多'));
    await settle(tester, rounds: 8);
    await tester.tap(find.text('清除聊天记录'));
    await settle(tester, rounds: 8);
    await tester.tap(find.text('清除'));
    await settle(tester);
    expect(storage.messages, isEmpty);
    await tester.tap(find.text('撤销'));
    await settle(tester);
    expect(storage.messages.map((m) => m.content), ['甲', '乙']);
  });

  testWidgets('快捷键：Ctrl+J 收起聊天，Ctrl+逗号打开设置', (tester) async {
    await mount(tester);
    await ctrl(tester, LogicalKeyboardKey.keyJ);
    expect(find.byTooltip('展开聊天记录'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.keyJ);
    expect(find.byTooltip('收起聊天，只看她'), findsOneWidget);
    await ctrl(tester, LogicalKeyboardKey.comma);
    await settle(tester, rounds: 8);
    expect(find.byType(SettingsPage), findsOneWidget);
  });
}
