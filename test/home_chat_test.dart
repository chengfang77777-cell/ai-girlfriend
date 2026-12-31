import 'dart:async';
import 'dart:convert';

import 'package:ai_girlfriend/core/reply_bubbles.dart';
import 'package:ai_girlfriend/core/theme.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/chat_bubble.dart';
import 'package:ai_girlfriend/presentation/widgets/study_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

/// 主页聊天要用到的存储：能查角色、能删消息；不自动朗读。
class ChatStorage extends MemoryStorage {
  @override
  String? get apiKey => 'key';
  @override
  bool get autoPlayVoice => false;
  @override
  String? get currentCharacterId => testCharacter.id;
  @override
  Character? getCharacter(String id) =>
      id == testCharacter.id ? testCharacter : null;
  @override
  Future<void> deleteMessage(String id) async =>
      messages.removeWhere((m) => m.id == id);
}

String _chunk(String content) => 'data: ${jsonEncode({
      'choices': [
        {
          'delta': {'content': content}
        }
      ]
    })}\n\n';

void main() {
  late ChatStorage storage;

  /// 每次请求由测试决定怎么回：返回一条可以慢慢喂的流，或者一个错误状态码。
  late Future<http.StreamedResponse> Function() respond;
  late int requests;

  setUp(() {
    storage = ChatStorage();
    requests = 0;
  });

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = DeepSeekApi(
        apiKey: 'key',
        maxRetries: 1,
        client: MockClient.streaming((request, body) async {
          await body.drain<void>();
          // 开始打字时的连接预热，不是聊天请求
          if (request.method == 'GET') {
            return http.StreamedResponse(const Stream.empty(), 200);
          }
          requests++;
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
    await tester.pump();
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }

  /// 等回复、动画走完。主页上有一直在转的加载圈（测试里没有 WebView），不能用 pumpAndSettle；
  /// 模拟的流式响应有一部分走真实的事件循环，所以每一轮先放真实时间走一小步，再推进界面。
  Future<void> settle(WidgetTester tester, {int rounds = 16}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.byTooltip('发送消息'));
    // 存你的话、停掉上一句的声音、准备情境，都是几个很短的异步步骤
    await settle(tester, rounds: 4);
  }

  testWidgets('你发的话立刻出现；她的回复边写边显示，写完换成正式气泡', (tester) async {
    final stream = StreamController<List<int>>();
    respond = () async => http.StreamedResponse(stream.stream, 200);
    await mount(tester);

    await send(tester, '在吗');
    expect(find.text('在吗'), findsOneWidget, reason: '不用等她回复');
    expect(storage.messages.map((m) => m.role), ['user']);
    expect(requests, 1);

    stream.add(utf8.encode(_chunk('{"emotion": "happy", "action": "talk", ')));
    stream.add(utf8.encode(_chunk('"reply": "在呢，')));
    await settle(tester, rounds: 4);
    expect(find.text('在呢，'), findsOneWidget, reason: '写到哪显示到哪');
    expect(storage.messages, hasLength(1), reason: '还没写完，不算一条消息');

    stream.add(utf8.encode(_chunk('刚洗完头。"}')));
    stream.add(utf8.encode('data: [DONE]\n\n'));
    await stream.close();
    await settle(tester);
    expect(find.text('在呢，刚洗完头。'), findsOneWidget, reason: '只留正式的那一条，不重复');
    expect(storage.messages.map((m) => m.role), ['user', 'assistant']);
    expect(storage.messages.last.emotion, 'happy');
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  testWidgets('她答应的事真的去做：提醒设上；看屏幕的模式要你自己点开始', (tester) async {
    var tool = <String, Object>{};
    respond = () async => http.StreamedResponse(
        Stream.fromIterable([
          _chunk(jsonEncode({
            'emotion': 'neutral',
            'action': 'nod',
            'reply': '好。',
            'tool': tool,
          })),
          'data: [DONE]\n\n',
        ].map(utf8.encode)),
        200);
    await mount(tester);
    tool = {
      'name': 'set_timer',
      'args': {'minutes': 10, 'label': '关火'}
    };
    await send(tester, '十分钟后叫我关火');
    await settle(tester);
    expect(find.text('10 分钟后叫你：关火'), findsOneWidget);
    expect(storage.values['companion_reminders_v1'], hasLength(1));
    await tester.tap(find.text('撤销'));
    await settle(tester);
    expect(storage.values['companion_reminders_v1'], isEmpty);

    tool = {
      'name': 'switch_mode',
      'args': {'mode': 'study'}
    };
    await send(tester, '陪我学习');
    await settle(tester);
    expect(find.byType(StudyPanel), findsOneWidget,
        reason: '原来回复还没收尾，切换被挡掉了');
    await unmount(tester);
  });

  testWidgets('让她切到工作陪伴：弹出按钮，不会自己开始看屏幕', (tester) async {
    respond = () async => http.StreamedResponse(
        Stream.fromIterable([
          _chunk(jsonEncode({
            'emotion': 'neutral',
            'action': 'nod',
            'reply': '点一下开始就行。',
            'tool': {
              'name': 'switch_mode',
              'args': {'mode': 'work'}
            },
          })),
          'data: [DONE]\n\n',
        ].map(utf8.encode)),
        200);
    await mount(tester);
    await send(tester, '切到工作陪伴');
    await settle(tester);
    expect(find.text('工作陪伴会看你的屏幕'), findsOneWidget);
    expect(find.text('开始'), findsOneWidget);
    final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)));
    expect(container.read(companionControllerProvider).watchingScreen, isFalse);
    await unmount(tester);
  });

  testWidgets('长回复拆成几条气泡，只有最后一条带时间；记录里还是完整的一条', (tester) async {
    const reply = '今天去图书馆坐了一下午，论文总算写完第三章了。回来路上买了个烤红薯，特别甜。你呢，下班了没有，晚饭吃的什么。';
    respond = () async => http.StreamedResponse(
        Stream.fromIterable([
          _chunk(jsonEncode(
              {'emotion': 'neutral', 'action': 'talk', 'reply': reply})),
          'data: [DONE]\n\n',
        ].map(utf8.encode)),
        200);
    await mount(tester);
    await send(tester, '今天干嘛了');
    await settle(tester);

    final bubbles = tester
        .widgetList<ChatBubble>(find.byType(ChatBubble))
        .where((b) => b.type == MessageType.ai)
        .toList();
    expect(bubbles.length, greaterThanOrEqualTo(2));
    expect(bubbles.map((b) => b.message).join(), reply);
    expect(bubbles.where((b) => b.showTime), hasLength(1));
    expect(bubbles.last.showTime, isTrue);
    expect(bubbles.every((b) => b.copyText == reply), isTrue,
        reason: '复制的是整条回复');
    expect(storage.messages.last.content, reply);
    await unmount(tester);
  });

  testWidgets('隔天的地方插一行日期，同一天的消息之间不插', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 0, 5);
    final earlier = today.subtract(const Duration(days: 3));
    Message line(String id, String text, DateTime at, {bool user = false}) =>
        Message(
            id: id,
            characterId: testCharacter.id,
            role: user ? 'user' : 'assistant',
            content: text,
            timestamp: at);
    storage.messages.addAll([
      line('a', '那天的第一句', earlier.add(const Duration(hours: 20)), user: true),
      line('b', '那天的第二句', earlier.add(const Duration(hours: 20, minutes: 1))),
      line('c', '今天的第一句', today, user: true),
      line('d', '今天的第二句', today.add(const Duration(minutes: 1))),
    ]);
    respond = () async => http.StreamedResponse(const Stream.empty(), 200);
    await mount(tester);
    await settle(tester, rounds: 4);
    expect(find.text('今天'), findsOneWidget);
    expect(find.text(HomePage.dayLabel(earlier, now)), findsOneWidget);
    expect(find.text('昨天'), findsNothing, reason: '同一天的两句之间不插');
    await unmount(tester);
  });

  test('日期的说法', () {
    final now = DateTime(2026, 11, 16, 9);
    expect(HomePage.dayLabel(DateTime(2026, 11, 16, 0, 1), now), '今天');
    expect(HomePage.dayLabel(DateTime(2026, 11, 15, 23, 59), now), '昨天');
    expect(HomePage.dayLabel(DateTime(2026, 11, 12, 8), now), '11月12日 周四');
    expect(HomePage.dayLabel(DateTime(2025, 12, 31, 8), now), '2025年12月31日 周三');
    final day = [
      for (final at in [
        DateTime(2026, 11, 15, 23, 59),
        DateTime(2026, 11, 16, 0, 1),
        DateTime(2026, 11, 16, 9),
      ])
        Message(
            id: '$at', characterId: 'c', role: 'user', content: '', timestamp: at)
    ];
    expect([for (var i = 0; i < day.length; i++) HomePage.startsNewDay(day, i)],
        [true, true, false]);
  });

  testWidgets('没发出去的话留在聊天里，标“未送达”，点“重发”再发一次', (tester) async {
    respond = () async => http.StreamedResponse(
        Stream.value(utf8.encode('{"error":"unauthorized"}')), 401);
    await mount(tester);

    await send(tester, '你好呀');
    await settle(tester, rounds: 4);
    expect(find.text('你好呀'), findsOneWidget);
    expect(find.text('未送达'), findsOneWidget);
    expect(find.text('重发'), findsOneWidget);
    expect(requests, 1, reason: '密钥不对不重试');
    expect(storage.messages.map((m) => m.role), ['user']);

    respond = () async => http.StreamedResponse(
        Stream.fromIterable([
          _chunk('{"emotion":"neutral","action":"talk","reply":"你好。"}'),
          'data: [DONE]\n\n',
        ].map(utf8.encode)),
        200);
    // 先让上一条错误提示消失，免得挡住按钮
    ScaffoldMessenger.of(tester.element(find.byType(HomePage)))
        .hideCurrentSnackBar();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('重发'));
    await settle(tester);
    expect(find.text('未送达'), findsNothing);
    expect(find.text('你好呀'), findsOneWidget, reason: '不会留下两条一样的');
    expect(find.text('你好。'), findsOneWidget);
    expect(storage.messages.map((m) => m.role), ['user', 'assistant']);
    expect(tester.takeException(), isNull);
    await unmount(tester);
  });

  group('回复拆成几条气泡', () {
    test('短的不拆', () {
      expect(splitReplyBubbles('嗯，在呢。'), ['嗯，在呢。']);
      expect(splitReplyBubbles('你呀，伞又忘带了吧。快回来，我给你留了汤。'),
          ['你呀，伞又忘带了吧。快回来，我给你留了汤。']);
      expect(splitReplyBubbles('  '), isEmpty);
    });

    test('长的按句子拆，标点留在句子里，拼回去一字不差', () {
      const text = '今天去图书馆坐了一下午，论文总算写完第三章了。回来路上买了个烤红薯，特别甜。你呢，下班了没有？';
      final parts = splitReplyBubbles(text);
      expect(parts, [
        '今天去图书馆坐了一下午，论文总算写完第三章了。',
        '回来路上买了个烤红薯，特别甜。你呢，下班了没有？',
      ]);
      expect(parts.join(), text);
    });

    test('很短的一句不单独成条', () {
      final parts =
          splitReplyBubbles('嗯。那我先把手上这份方案改完，大概还要半个小时，改完了再跟你说今天的事。');
      expect(parts.first, startsWith('嗯。那我先'));
    });

    test('最多三条，多出来的并进最后一条', () {
      final text = List.generate(8, (i) => '这是第${i + 1}句比较长的话，用来凑够字数。').join();
      final parts = splitReplyBubbles(text);
      expect(parts, hasLength(3));
      expect(parts.join(), text);
    });

    test('她自己换行的地方一定分开', () {
      expect(splitReplyBubbles('好。\n晚安。'), ['好。', '晚安。']);
    });

    test('边写边拆时，前面已经出来的气泡不会变', () {
      const text = '今天去图书馆坐了一下午，论文总算写完第三章了。回来路上买了个烤红薯，特别甜。你呢，下班了没有？晚饭吃的什么，别又是泡面。';
      List<String>? previous;
      for (var end = 1; end <= text.length; end++) {
        final parts = splitReplyBubbles(text.substring(0, end), maxBubbles: 99);
        if (previous != null && parts.length > previous.length) {
          // 新冒出一条时，更早的那些原样不动
          for (var i = 0; i < previous.length - 1; i++) {
            expect(parts[i], previous[i]);
          }
        }
        previous = parts;
      }
    });
  });
}
