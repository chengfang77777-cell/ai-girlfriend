import 'dart:convert';

import 'package:ai_girlfriend/data/deepseek_api.dart';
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

void main() {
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
