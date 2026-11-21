import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

http.Response chat(Object content, {Map<String, int>? usage}) =>
    http.Response.bytes(
        utf8.encode(jsonEncode({
          'choices': [
            {
              'message': {
                'content': content is String ? content : jsonEncode(content)
              }
            }
          ],
          if (usage != null) 'usage': usage,
        })),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'});

Message msg(String role, String content, int second) => Message(
    id: '$second',
    characterId: 'c1',
    role: role,
    content: content,
    timestamp: DateTime(2026, 11, 11, 14, 0, second));

/// 一个不能看图、也不用关思考的纯文本模型（现在内置的模型都能看图，测试里自己造一个）。
const textOnly = LlmProvider(
  id: 'text_only',
  name: '纯文本模型',
  description: '',
  vendor: 'deepseek',
  baseUrl: 'https://example.invalid/v1',
  model: 'text-only',
  useApiKeyHeader: false,
  useMaxCompletionTokens: false,
);

void main() {
  final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
  late List<Map<String, dynamic>> bodies;
  late Object nextContent;

  DeepSeekApi api(LlmProvider provider,
          {void Function(int, int)? onUsage}) =>
      DeepSeekApi(
          apiKey: 'test',
          provider: provider,
          maxRetries: 1,
          onUsage: onUsage,
          client: MockClient((request) async {
            bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
            return chat(nextContent,
                usage: {'prompt_tokens': 1200, 'completion_tokens': 30});
          }));

  setUp(() {
    bodies = [];
    nextContent = {'reply': '好呀', 'emotion': 'neutral', 'action': 'talk'};
  });

  test('MiMo：截图和文字一起发出，并关闭深度思考', () async {
    await api(LlmProvider.mimo).sendMessage(
        character: testCharacter,
        history: const [],
        userMessage: '你看这个报错',
        additionalSystemPrompt: '=== 此刻的情况 ===',
        imageJpeg: jpeg);
    final body = bodies.single;
    expect(body['model'], 'mimo-v2.6-flash');
    expect(body['thinking'], {'type': 'disabled'});
    final messages = body['messages'] as List;
    // “此刻的情况”紧挨在这句话前面（历史之后），前面的部分可以被缓存
    expect(messages[messages.length - 2],
        {'role': 'system', 'content': '=== 此刻的情况 ==='});
    final content = messages.last['content'] as List;
    expect(content[0]['type'], 'image_url');
    expect(content[0]['image_url']['url'],
        'data:image/jpeg;base64,${base64Encode(jpeg)}');
    expect(content[1], {'type': 'text', 'text': '你看这个报错'});
  });

  test('DeepSeek V4.1 Flash：能看图，截图一起发出，并关闭默认开着的思考', () async {
    await api(LlmProvider.deepseek).sendMessage(
        character: testCharacter,
        history: const [],
        userMessage: '你看这个报错',
        imageJpeg: jpeg);
    final body = bodies.single;
    expect(body['model'], 'deepseek-flash');
    expect(body['thinking'], {'type': 'disabled'});
    expect(body['max_tokens'], isNotNull);
    final content = (body['messages'] as List).last['content'] as List;
    expect(content[0]['type'], 'image_url');
  });

  test('不能看图的模型：截图被丢弃，请求体保持原样', () async {
    await api(textOnly).sendMessage(
        character: testCharacter,
        history: const [],
        userMessage: '你看这个报错',
        imageJpeg: jpeg);
    final body = bodies.single;
    expect(body.containsKey('thinking'), isFalse);
    expect((body['messages'] as List).last['content'], '你看这个报错');
  });

  test('她连续说了两句时，中间补一条用户占位', () async {
    await api(LlmProvider.deepseek).sendMessage(
        character: testCharacter,
        history: [
          msg('user', '我去写代码了', 1),
          msg('assistant', '去吧', 2),
          msg('assistant', '写了这么久，歇会儿？', 3),
        ],
        userMessage: '好');
    final roles =
        (bodies.single['messages'] as List).map((m) => m['role']).toList();
    expect(roles, ['system', 'user', 'assistant', 'user', 'assistant', 'user']);
    expect((bodies.single['messages'] as List)[3]['content'],
        DeepSeekApi.silentUserTurn);
  });

  test('历史里隔了很久的地方标出隔了多久', () async {
    final later = Message(
        id: 'later',
        characterId: 'c1',
        role: 'user',
        content: '哈喽',
        timestamp: DateTime(2026, 11, 11, 18, 10));
    await api(LlmProvider.deepseek).sendMessage(
        character: testCharacter,
        history: [msg('user', '这局5比10', 1), msg('assistant', '还追得回来', 2), later],
        userMessage: '在吗');
    final messages = bodies.single['messages'] as List;
    expect(messages.map((m) => m['role']).toList(),
        ['system', 'user', 'assistant', 'system', 'user', 'user']);
    expect(messages[3]['content'], DeepSeekApi.gapNote(const Duration(hours: 4, minutes: 10)));
    expect(messages[3]['content'], contains('约4小时'));
  });

  test('看不到屏幕时，主动开口的要求里不提屏幕', () async {
    nextContent = {'speak': false, 'reply': '', 'emotion': 'neutral', 'action': 'talk'};
    await api(LlmProvider.deepseek).proactiveMessage(
        character: testCharacter,
        history: [msg('user', '我去写代码了', 1)],
        situation: '=== 此刻的情况 ===',
        reason: '我们有一阵没说话了。',
        seesScreen: false);
    final messages = bodies.single['messages'] as List;
    final brief = messages[messages.length - 2]['content'] as String;
    expect(brief, contains('你现在看不到我的屏幕'));
    expect(brief, isNot(contains('屏幕上我正在做的事')));
    expect(brief, isNot(contains('你已经看得到答案')));
  });

  group('主动开口', () {
    Future<Map<String, String>> ask(LlmProvider provider) =>
        api(provider).proactiveMessage(
            character: testCharacter,
            history: [msg('user', '我去写代码了', 1), msg('assistant', '去吧', 2)],
            situation: '=== 此刻的情况 ===\n我现在在用VS Code。',
            reason: '我们有一阵没说话了。',
            recentLines: const ['喝口水吧'],
            imageJpeg: jpeg);

    test('她决定说话', () async {
      nextContent = {
        'speak': true,
        'reply': '这个报错看着眼熟，是不是又少了个分号',
        'emotion': 'neutral',
        'action': 'talk'
      };
      final result = await ask(LlmProvider.mimo);
      expect(result['speak'], 'true');
      expect(result['reply'], contains('分号'));
      final messages = bodies.single['messages'] as List;
      final brief = messages[messages.length - 2]['content'] as String;
      expect(brief, contains('此刻的情况'));
      expect(brief, contains('主动开口'));
      expect(brief, contains('我们有一阵没说话了。'));
      expect(brief, contains('喝口水吧'));
      final last = messages.last['content'] as List;
      expect(last[0]['type'], 'image_url');
      expect(last[1]['text'], DeepSeekApi.proactiveUserTurn);
      expect(bodies.single['max_completion_tokens'], 400);
    });

    test('她决定不说话', () async {
      nextContent = {
        'speak': false,
        'reply': '',
        'emotion': 'neutral',
        'action': 'talk'
      };
      expect((await ask(LlmProvider.mimo))['speak'], 'false');
    });

    test('speak 写成字符串、或者给了空话，都按不说处理', () async {
      nextContent = {'speak': 'false', 'reply': '算了不打扰你'};
      expect((await ask(LlmProvider.mimo))['speak'], 'false');
      nextContent = {'speak': true, 'reply': '  '};
      expect((await ask(LlmProvider.mimo))['speak'], 'false');
    });

    test('模型漏掉 speak 字段但说了话，按要说处理', () async {
      nextContent = {'reply': '还不睡呀', 'emotion': 'neutral'};
      final result = await ask(textOnly);
      expect(result['speak'], 'true');
      expect((bodies.single['messages'] as List).last['content'],
          DeepSeekApi.proactiveUserTurn);
    });
  });

  group('看图记日志', () {
    test('MiMo 返回一句话描述', () async {
      nextContent = ' 在 VS Code 里写 Dart，终端有一条红色报错。\n';
      final line = await api(LlmProvider.mimo)
          .describeScreen(jpeg, hint: 'VS Code · main.dart');
      expect(line, '在 VS Code 里写 Dart，终端有一条红色报错。');
      final body = bodies.single;
      expect(body.containsKey('response_format'), isFalse);
      final content = (body['messages'] as List).last['content'] as List;
      expect(content[0]['type'], 'image_url');
      expect(content[1]['text'], contains('VS Code · main.dart'));
    });

    test('不能看图的模型不发请求', () async {
      expect(await api(textOnly).describeScreen(jpeg), isNull);
      expect(bodies, isEmpty);
    });

    test('细看模式：要两三句话，带上关键的文字和数字', () async {
      nextContent = '在打 Dota 2，莉娜 9 级，血量 771/840，刚拿下双杀。';
      final line = await api(LlmProvider.arkLite)
          .describeScreen(jpeg, hint: 'Dota 2', detailed: true);
      expect(line, contains('771/840'));
      final body = bodies.single;
      expect(body['model'], 'doubao-seed-2-1-lite-260915');
      expect(body['thinking'], {'type': 'disabled'});
      expect(body['max_tokens'], 320);
      final content = (body['messages'] as List).last['content'] as List;
      expect(content[1]['text'], contains('不超过120字'));
      expect(content[1]['text'], contains('血量'));
    });
  });

  test('JSON 补全与用量回报', () async {
    final usage = <List<int>>[];
    nextContent = {'summary': '他在做桌宠项目'};
    final text = await api(LlmProvider.mimo,
            onUsage: (prompt, completion) => usage.add([prompt, completion]))
        .completeText(messages: [
      {'role': 'user', 'content': '整理记忆'}
    ], json: true, maxTokens: 900);
    expect(jsonDecode(text), {'summary': '他在做桌宠项目'});
    expect(bodies.single['response_format'], {'type': 'json_object'});
    expect(bodies.single['max_completion_tokens'], 900);
    expect(usage, [
      [1200, 30]
    ]);
  });
}
