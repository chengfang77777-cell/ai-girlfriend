import 'dart:convert';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

/// 模型按给定的 emotion / action / reply 回复时，应用最后用的表情和动作。
Future<Map<String, String>> _reply(
  String userMessage,
  String reply, {
  String emotion = 'neutral',
  String action = 'talk',
}) {
  final api = DeepSeekApi(
      apiKey: 'test',
      maxRetries: 1,
      client: MockClient((request) async => http.Response.bytes(
          utf8.encode(jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode(
                      {'emotion': emotion, 'action': action, 'reply': reply})
                }
              }
            ]
          })),
          200)));
  return api.sendMessage(
      character: testCharacter, history: const [], userMessage: userMessage);
}

/// 模型原样写出 [content] 时，最后显示的是什么。
Future<Map<String, String>> _raw(String content) => DeepSeekApi(
        apiKey: 'test',
        maxRetries: 1,
        client: MockClient((request) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {'content': content}
                }
              ]
            })),
            200)))
    .sendMessage(character: testCharacter, history: const [], userMessage: '在吗');

void main() {
  group('格式坏了也不能把花括号念出来', () {
    test('写到一半断了：取出已经写好的话', () async {
      final result = await _raw(
          r'{"emotion": "happy", "action": "nod", "reply": "刚写完论文，\n正想你呢\');
      expect(result['reply'], '刚写完论文， 正想你呢'.replaceAll(' ', '\n'));
      expect(result['emotion'], 'happy');
      expect(result['action'], 'nod');
    });

    test('话里带了没转义的引号：整句都在', () async {
      final result = await _raw(
          '{"emotion": "neutral", "action": "talk", "reply": "他说"随便"，你就真随便啊", "tool": null}');
      expect(result['reply'], '他说"随便"，你就真随便啊');
      expect((await _raw('{"reply": "他说"随便"。"}'))['reply'], '他说"随便"。');
    });

    test('只有表情、没有话：当作没回上来', () async {
      for (final content in [
        '{"emotion": "happy", "action"',
        '{"emotion": "happy", "action": "talk"}',
        '{"emotion": "happy", "action": "talk", "reply": ""}',
      ]) {
        await expectLater(_raw(content), throwsFormatException, reason: content);
      }
    });

    test('模型直接说了句话：照常显示', () async {
      expect((await _raw('在呢，怎么了。'))['reply'], '在呢，怎么了。');
    });
  });

  group('模型没给动作时：单个字不再触发动作', () {
    for (final (user, reply) in [
      ('在干嘛', '给你热了杯牛奶。'),
      ('我要去加班了', '不要太累了，早点回来。'),
      ('这题怎么做', '这个问题有点困难，我看看。'),
      ('讲个笑话', '那个视频我都笑哭了。'),
      ('怎么想', '反过来想也行。'),
      ('你在干嘛', '在阳台上哼歌。'),
      ('今天吃什么', '想吃点甜的，你呢。'),
      ('忙吗', '有点忙不过来。'),
      ('晚上吃啥', '可以的话，吃面吧。'),
      ('周末干嘛', '有点无聊，想出门走走。'),
    ]) {
      test('“$reply”不做动作', () async {
        expect((await _reply(user, reply))['action'], 'talk');
      });
    }
  });

  group('模型没给动作时：意思明确的说法照样补', () {
    for (final (user, reply, action) in [
      ('我考过了', '太棒了，就知道你可以。', 'clap'),
      ('给你带了奶茶', '谢谢，你怎么知道我想喝。', 'thankful'),
      ('陪我熬夜', '不行，你明天还要早起。', 'refuse'),
      ('我回来了', '回来啦，饭在桌上。', 'greeting'),
      ('困吗', '好困，眼睛都睁不开了。', 'yawn'),
      ('哈哈', '哈哈，你怎么这么好笑。', 'happy'),
      ('今天面试怎么样', '对对对，就是这么回事。', 'agree'),
      ('亲一下', '么么。', 'blow_kiss'),
      ('滚', '你再说一遍。', 'angry'),
    ]) {
      test('“$reply”→ $action', () async {
        expect((await _reply(user, reply))['action'], action);
      });
    }
  });

  group('主动开口', () {
    final now = DateTime(2026, 12, 24, 23, 16);
    Message said(String role, String text, int minutesAgo) => Message(
        id: '$role$minutesAgo',
        characterId: 'c',
        role: role,
        content: text,
        timestamp: now.subtract(Duration(minutes: minutesAgo)));

    test('你刚说的沉重的事还记着；过去了、说没事了就放下', () {
      final heavy = said('user', '我妈住院了', 3);
      expect(DeepSeekApi.recentTrouble([heavy, said('user', '嗯', 1)], now),
          '我妈住院了');
      expect(DeepSeekApi.recentTrouble([heavy, said('user', '没事了，出院了', 1)], now),
          isNull);
      expect(DeepSeekApi.recentTrouble([said('user', '我妈住院了', 600)], now),
          isNull);
      expect(DeepSeekApi.recentTrouble([said('assistant', '我想家了', 1)], now),
          isNull);
      expect(DeepSeekApi.recentTrouble([said('user', '晚上吃了火锅', 1)], now),
          isNull);
    });

    test('连着几句都用同一个称呼开头时，后面的去掉', () {
      expect(DeepSeekApi.dropRepeatedCall('COACH，外面好冷。', ['COACH，吃了吗。']),
          '外面好冷。');
      expect(DeepSeekApi.dropRepeatedCall('COACH，外面好冷。', ['吃了吗。']),
          'COACH，外面好冷。');
      expect(DeepSeekApi.dropRepeatedCall('外面好冷。', ['COACH，吃了吗。']), '外面好冷。');
    });
  });

  test('流式回复：连着用同一个称呼开头时，交出去的字里就没有它', () async {
    Future<String> stream(List<Message> history, List<String> pieces) async {
      final api = DeepSeekApi(
        apiKey: 'k',
        maxRetries: 1,
        client: MockClient.streaming((request, body) async {
          final lines = [
            for (final piece in pieces)
              'data: ${jsonEncode({
                    'choices': [
                      {
                        'delta': {'content': piece}
                      }
                    ]
                  })}\n\n',
            'data: [DONE]\n\n',
          ];
          return http.StreamedResponse(
              Stream.fromIterable(lines.map(utf8.encode)), 200);
        }),
      );
      final said = StringBuffer();
      final result = await api.sendMessage(
          character: testCharacter,
          history: history,
          userMessage: '在吗',
          onReplyDelta: said.write);
      expect(said.toString(), result['reply']);
      return said.toString();
    }

    final before = Message(
        id: '1',
        characterId: testCharacter.id,
        role: 'assistant',
        content: '哥哥，吃了吗。',
        timestamp: DateTime.now());
    const head = '{"emotion":"neutral","action":"talk","reply":"';
    expect(await stream([before], [head, '哥', '哥，', '我', '在呢。', '"}']), '我在呢。');
    expect(await stream(const [], [head, '哥', '哥，', '我', '在呢。', '"}']),
        '哥哥，我在呢。');
    expect(await stream([before], [head, '嗯。', '"}']), '嗯。');
  });

  group('表情修正只看整词', () {
    for (final user in [
      '麻烦你帮我看看这个',
      '不好意思打扰一下',
      '我在积累素材',
      '这个视频笑哭我了',
      '我不难过了',
      '我没有不开心',
      '摇滚好听吗',
      '把页面往下滚动一点',
    ]) {
      test('“$user”不改她的笑脸', () async {
        expect((await _reply(user, '好呀。', emotion: 'happy'))['emotion'],
            'happy');
      });
    }

    for (final user in ['我今天好累', '有点难过', '烦死了，不想干了']) {
      test('“$user”时她不笑，但也不硬改成难过', () async {
        expect((await _reply(user, '过来，抱一下。', emotion: 'happy'))['emotion'],
            'neutral');
      });
    }

    for (final user in ['唉有点想家了', '我妈住院了', '今天被老师骂了']) {
      test('“$user”时她不眯眼笑', () async {
        for (final smile in ['happy', 'thankful']) {
          expect((await _reply(user, '过来，抱一下。', emotion: smile))['emotion'],
              'neutral');
        }
      });
    }

    test('你冲她发火时她不会笑着或害羞', () async {
      expect((await _reply('滚', '……', emotion: 'happy'))['emotion'], 'angry');
      expect(
          (await _reply('你闭嘴吧', '……', emotion: 'shy'))['emotion'], 'angry');
    });

    test('模型自己给的难过、生气照用', () async {
      expect((await _reply('我今天好累', '心疼。', emotion: 'sad'))['emotion'], 'sad');
      expect((await _reply('在吗', '哼。', emotion: 'angry'))['emotion'], 'angry');
    });
  });

  test('流式回复一开头交出去的表情就是修正后的，不会说到一半换脸', () async {
    String? early;
    final api = DeepSeekApi(
      apiKey: 'key',
      maxRetries: 1,
      client: MockClient.streaming((request, body) async {
        await body.drain<void>();
        String chunk(String content) => 'data: ${jsonEncode({
              'choices': [
                {
                  'delta': {'content': content}
                }
              ]
            })}\n\n';
        return http.StreamedResponse(
            Stream.fromIterable([
              chunk('{"emotion": "happy", "action": "talk", '),
              chunk('"reply": "过来，抱一下。"}'),
              'data: [DONE]\n\n',
            ].map(utf8.encode)),
            200);
      }),
    );
    final result = await api.sendMessage(
      character: testCharacter,
      history: const [],
      userMessage: '我今天好累',
      onReplyDelta: (_) {},
      onMeta: (emotion, action) => early = emotion,
    );
    expect(early, 'neutral');
    expect(result['emotion'], early);
  });

  group('密钥不对、请求被拒绝时不重试', () {
    for (final status in [401, 403, 400, 404]) {
      test('整段请求遇到 $status 只发一次', () async {
        var calls = 0;
        final api = DeepSeekApi(
            apiKey: 'bad',
            maxRetries: 3,
            client: MockClient((request) async {
              calls++;
              return http.Response('{"error":"nope"}', status);
            }));
        await expectLater(
            api.sendMessage(
                character: testCharacter,
                history: const [],
                userMessage: '在吗'),
            throwsA(isA<ApiRequestException>()));
        expect(calls, 1);
      });
    }

    test('流式请求遇到 401 不再退回整段请求重发', () async {
      var calls = 0;
      final api = DeepSeekApi(
          apiKey: 'bad',
          maxRetries: 3,
          client: MockClient.streaming((request, body) async {
            await body.drain<void>();
            calls++;
            return http.StreamedResponse(
                Stream.value(utf8.encode('{"error":"unauthorized"}')), 401);
          }));
      Object? error;
      try {
        await api.sendMessage(
            character: testCharacter,
            history: const [],
            userMessage: '在吗',
            onReplyDelta: (_) {});
      } catch (e) {
        error = e;
      }
      expect(error, isA<ApiRequestException>());
      expect(error.toString(), contains('认证'));
      expect(calls, 1);
    });
  });
}
