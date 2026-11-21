import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen_tts.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

/// 本机上的假语音服务：按官方协议应答 run-task / continue-task / finish-task。
class FakeSpeechServer {
  late HttpServer _server;
  final received = <Map<String, dynamic>>[];
  int connections = 0;
  bool failTask = false;

  String get url => 'ws://127.0.0.1:${_server.port}/api-ws/v1/inference';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      if (request.headers.value('authorization') != 'Bearer test-key') {
        request.response.statusCode = 401;
        await request.response.close();
        return;
      }
      connections++;
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((data) {
        final message = jsonDecode(data as String) as Map<String, dynamic>;
        received.add(message);
        final header = message['header'] as Map<String, dynamic>;
        final taskId = header['task_id'];
        void event(String name, [Map<String, dynamic>? payload]) =>
            socket.add(jsonEncode({
              'header': {
                'task_id': taskId,
                'event': name,
                if (name == 'task-failed') 'error_code': 'InvalidParameter',
                if (name == 'task-failed') 'error_message': 'bad voice 411',
              },
              'payload': payload ?? {},
            }));
        switch (header['action']) {
          case 'run-task':
            event(failTask ? 'task-failed' : 'task-started');
          case 'continue-task':
            final text = (message['payload'] as Map)['input']['text'] as String;
            socket.add(utf8.encode('<$text>'));
          case 'finish-task':
            event('task-finished', {
              'usage': {'input_tokens': 7, 'output_tokens': 21}
            });
        }
      });
    });
  }

  Future<void> stop() => _server.close(force: true);
}

void main() {
  group('SpokenTextFilter', () {
    test('去掉括号动作、表情和会被当成标签的方括号，标点保留', () {
      expect(SpokenTextFilter.clean('（笑了笑）回来啦～今天累不累？[sad]😀'),
          '回来啦～今天累不累？sad');
      expect(SpokenTextFilter.clean('嗯……我想想。*好*吧'), '嗯……我想想。好吧');
    });

    test('感叹号换掉：语气词后面变成“～”，其余变成句号', () {
      expect(SpokenTextFilter.clean('你终于回来啦！今天怎么这么晚！'), '你终于回来啦～今天怎么这么晚。');
      expect(SpokenTextFilter.clean('太好了!!我就知道！！！'), '太好了。我就知道。');
      // 已经有句末标点时，多出来的感叹号直接去掉
      expect(SpokenTextFilter.clean('真的吗？！'), '真的吗？');
      expect(SpokenTextFilter.clean('！开头的不算'), '开头的不算');
      expect(SpokenTextFilter.clean('好呀~~走吧'), '好呀～走吧');
    });

    test('感叹号和它前面的字被拆在两段输入里时也按同样的规则换', () {
      final filter = SpokenTextFilter();
      expect(filter.feed('回来啦'), '回来啦');
      expect(filter.feed('！快进来'), '～快进来');
      expect(filter.feed('！'), '。');
    });

    test('括号跨越两段输入时也能去掉', () {
      final filter = SpokenTextFilter();
      expect(filter.feed('好呀（歪'), '好呀');
      expect(filter.feed('头）那走吧'), '那走吧');
    });
  });

  group('VoiceProfiles', () {
    test('每个预设角色都有专属声音描述和符合接口长度要求的台词', () {
      for (final character in PresetCharacters.getPresets()) {
        final profile = VoiceProfiles.forCharacter(character);
        expect(VoiceProfiles.presets.containsKey(character.id), isTrue,
            reason: character.name);
        expect(profile.prompt.length, lessThanOrEqualTo(500));
        expect(profile.previewText.length, inInclusiveRange(15, 200));
        expect(profile.lines.length, greaterThanOrEqualTo(3));
        // 语速不靠倍率调：统一 1.0，快慢写在声音描述里
        expect(profile.rate, 1.0, reason: character.name);
        // 声音描述是一整条、只写稳定的发声习惯：都带“软起音”，没有拼接过的旧后缀
        expect(profile.prompt, contains('软起音'), reason: character.name);
        expect(profile.prompt, isNot(contains('拒绝')), reason: character.name);
        expect(profile.prompt, isNot(contains('不拖沓')), reason: character.name);
        // 豆包的音色设计只收 200 字
        expect(profile.prompt.length, lessThanOrEqualTo(200));
        // 固定前缀：接口限制 10 个以内的字母数字
        expect(profile.prefix, matches(RegExp(r'^[a-z0-9]{1,10}$')));
        // 试听台词里不留感叹号
        for (final line in profile.lines) {
          expect(line, isNot(contains('！')), reason: line);
        }
      }
      expect(VoiceProfiles.presets['preset_01']!.prefix, 'wenrou');
      expect(VoiceProfiles.presets['preset_07']!.prefix, 'leimu');
      expect(
          VoiceProfiles.presets.values.map((p) => p.prefix).toSet().length, 7);
    });

    test('自定义角色用自己的声音描述，没填时有兜底', () {
      final custom = testCharacter.copyWith(
          id: 'custom_1', name: '小满', voiceDescription: '沙哑的御姐音');
      expect(VoiceProfiles.forCharacter(custom).prompt,
          '沙哑的御姐音。${VoiceProfiles.softBase}');
      expect(VoiceProfiles.forCharacter(custom).prefix, isNull);
      expect(VoiceProfiles.forCharacter(custom).previewText, contains('小满'));
      final blank = custom.copyWith(voiceDescription: '  ');
      expect(VoiceProfiles.forCharacter(blank).prompt,
          endsWith(VoiceProfiles.softBase));
      final long = custom.copyWith(voiceDescription: '很' * 900);
      expect(VoiceProfiles.forCharacter(long).prompt.length,
          lessThanOrEqualTo(500));
    });

    test('音色前缀只含字母数字且不超过 10 个字符，描述变了前缀就变', () {
      final a = QwenTts.voicePrefix('preset_01', '温柔');
      final b = QwenTts.voicePrefix('preset_01', '活泼');
      expect(a, matches(RegExp(r'^[a-z0-9]{10}$')));
      expect(a, isNot(b));
    });

    test('预设角色用写死的前缀，自定义角色的前缀由描述算出来', () {
      final preset = PresetCharacters.getPresets().first;
      expect(QwenTts.prefixOf(preset, VoiceProfiles.forCharacter(preset)),
          'wenrou');
      final custom = testCharacter.copyWith(
          id: 'custom_1', name: '小满', voiceDescription: '沙哑的御姐音');
      final profile = VoiceProfiles.forCharacter(custom);
      expect(QwenTts.prefixOf(custom, profile),
          QwenTts.voicePrefix('custom_1', profile.prompt));
    });
  });

  group('QwenTts 音色', () {
    late MemoryStorage storage;
    late List<Map<String, dynamic>> calls;
    late List<Map<String, dynamic>> listed;

    QwenTts build({int iterations = 0}) => QwenTts(
          storage: storage,
          apiKey: () => 'test-key',
          autoIterations: iterations,
          cleanupDelay: Duration.zero,
          client: MockClient((request) async {
            expect(request.headers['Authorization'], 'Bearer test-key');
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            calls.add(body);
            final input = body['input'] as Map<String, dynamic>;
            final output = switch (input['action']) {
              'list_voice' => {'voice_list': listed},
              'create_voice' => {
                  'voice_id':
                      '${QwenTts.model}-vd-${input['prefix']}-new${calls.length}',
                  'preview_audio': {'data': base64Encode([1, 2, 3])},
                },
              _ => <String, dynamic>{},
            };
            return http.Response(jsonEncode({'output': output}), 200);
          }),
        );

    setUp(() {
      storage = MemoryStorage();
      calls = [];
      listed = [];
    });

    test('没有音色时创建，用角色台词做预览文本，并记在本机', () async {
      final tts = build();
      final character = PresetCharacters.getPresets().first;
      final voice = await tts.ensureVoice(character);
      expect(voice, startsWith('${QwenTts.model}-vd-wenrou-'));
      final create = calls.last['input'] as Map<String, dynamic>;
      expect(create['target_model'], QwenTts.model);
      expect(create['preview_text'],
          VoiceProfiles.forCharacter(character).previewText);
      // 第二次直接用记下的，不再请求
      final count = calls.length;
      expect(await tts.ensureVoice(character), voice);
      expect(calls.length, count);
      expect(tts.cachedVoice(character), voice);
    });

    test('声音描述改过以后：重新生成，并删掉这个前缀下的旧音色', () async {
      final tts = build();
      final character = PresetCharacters.getPresets().first;
      // 本机记着同一个前缀、但是按旧描述生成的音色
      await storage.setSetting('qwen_voice_v1:${character.id}', {
        'prefix': 'wenrou',
        'prompt': 'old-prompt-hash',
        'voiceId': '${QwenTts.model}-vd-wenrou-old',
      });
      listed = [
        {'voice_id': '${QwenTts.model}-vd-wenrou-old', 'status': 'OK'}
      ];
      expect(tts.cachedVoice(character), isNull);
      final voice = await tts.ensureVoice(character);
      expect(voice, contains('-new'));
      expect(calls.map((c) => (c['input'] as Map)['action']),
          ['list_voice', 'create_voice', 'delete_voice']);
      expect((calls.last['input'] as Map)['voice_id'], endsWith('-old'));
      expect(tts.cachedVoice(character), voice);
    });

    test('账号里已有这个前缀的音色时直接找回来用', () async {
      final tts = build();
      final character = PresetCharacters.getPresets().first;
      final prefix = QwenTts.prefixOf(
          character, VoiceProfiles.forCharacter(character));
      listed = [
        {'voice_id': '${QwenTts.model}-vd-$prefix-abc', 'status': 'OK'}
      ];
      expect(await tts.ensureVoice(character),
          '${QwenTts.model}-vd-$prefix-abc');
      expect(calls.map((c) => (c['input'] as Map)['action']), ['list_voice']);
    });

    test('新生成的音色默认在后台再迭代两次，用第三次的；中间的过后删掉', () async {
      final tts = build(iterations: 2);
      final character = PresetCharacters.getPresets().first;
      final refined = <int>[];
      tts.onRefined = (_, iteration) => refined.add(iteration);
      final first = await tts.ensureVoice(character);
      expect(first, endsWith('-new2'), reason: '先用第一次生成的，不让她等');
      expect(tts.isRefining(character), isTrue);
      await pumpEventQueue(times: 100);
      expect(refined, [2, 3]);
      expect(tts.isRefining(character), isFalse);
      final last = tts.cachedVoice(character)!;
      expect(last, isNot(first));
      expect(
          calls.map((c) => (c['input'] as Map)['action']).where((a) => a == 'create_voice'),
          hasLength(3));
      // 清理时列出这个前缀下的音色，除了最后一个都删
      expect(calls.where((c) => (c['input'] as Map)['action'] == 'list_voice'),
          hasLength(2));

      // 迭代完以后不再生成
      final count = calls.length;
      expect(await tts.ensureVoice(character), last);
      await pumpEventQueue(times: 50);
      expect(calls.length, count);
    });

    test('之前就有的音色（用户自己挑过的）不迭代', () async {
      final tts = build(iterations: 2);
      final character = PresetCharacters.getPresets().first;
      final profile = VoiceProfiles.forCharacter(character);
      await storage.setSetting('qwen_voice_v1:${character.id}', {
        'prefix': QwenTts.prefixOf(character, profile),
        'prompt': QwenTts.promptHash(profile.prompt),
        'voiceId': '${QwenTts.model}-vd-wenrou-picked',
      });
      expect(await tts.ensureVoice(character), endsWith('-picked'));
      await pumpEventQueue(times: 50);
      expect(calls, isEmpty);
    });

    test('重新生成：建新的、删旧的、返回试听音频', () async {
      final tts = build();
      final character = PresetCharacters.getPresets().first;
      final prefix = QwenTts.prefixOf(
          character, VoiceProfiles.forCharacter(character));
      listed = [
        {'voice_id': '${QwenTts.model}-vd-$prefix-old', 'status': 'OK'}
      ];
      final preview = await tts.regenerateVoice(character);
      expect(preview, [1, 2, 3]);
      expect(calls.map((c) => (c['input'] as Map)['action']),
          ['list_voice', 'create_voice', 'delete_voice']);
      expect((calls.last['input'] as Map)['voice_id'], endsWith('-old'));
      expect(tts.cachedVoice(character), contains('-new'));
    });

    test('Key 无效时给出能看懂的提示', () async {
      final tts = QwenTts(
          storage: storage,
          apiKey: () => 'bad',
          client: MockClient((_) async => http.Response('{}', 401)));
      expect(
          () => tts.ensureVoice(testCharacter),
          throwsA(isA<QwenTtsException>()
              .having((e) => e.message, 'message', contains('API Key'))));
    });
  });

  group('QwenTts 流式合成', () {
    late FakeSpeechServer server;
    late QwenTts tts;

    setUp(() async {
      server = FakeSpeechServer();
      await server.start();
      tts = QwenTts(
          storage: MemoryStorage(), apiKey: () => 'test-key', wsUrl: server.url);
    });

    tearDown(() async {
      tts.dispose();
      await server.stop();
    });

    test('分段送入文字，音频按顺序流出，结束后带回用量', () async {
      final session =
          await tts.open(voice: 'v1', rate: 1.05, instruction: ' 用普通话说。 ');
      session
        ..addText('你好，')
        ..addText('我在。')
        ..finish();
      await session.ready;
      final audio = utf8.decode(
          (await session.audio.toList()).expand((chunk) => chunk).toList());
      expect(audio, '<你好，><我在。>');
      await session.done;
      expect(session.inputTokens, 7);
      expect(session.outputTokens, 21);
      final start = server.received.first['payload'] as Map<String, dynamic>;
      expect(start['model'], QwenTts.model);
      expect(start['parameters']['voice'], 'v1');
      expect(start['parameters']['rate'], 1.05);
      expect(start['parameters']['instruction'], '用普通话说。');
      // PCM：播放器收到第一块就能出声（MP3 要先缓冲约 1 秒）；PCM 没有码率参数
      expect(start['parameters']['format'], 'pcm');
      expect(start['parameters']['sample_rate'], 24000);
      expect((start['parameters'] as Map).containsKey('bit_rate'), isFalse);
      expect(server.received.map((m) => m['header']['action']),
          ['run-task', 'continue-task', 'continue-task', 'finish-task']);
    });

    test('第二句话复用同一条连接，不重新握手', () async {
      for (final text in ['第一句。', '第二句。']) {
        final session = await tts.open(voice: 'v1');
        session
          ..addText(text)
          ..finish();
        await session.audio.drain<void>();
        await session.done;
      }
      expect(server.connections, 1);
    });

    test('合成失败时 ready 以可读的错误结束', () async {
      server.failTask = true;
      final session = await tts.open(voice: 'gone');
      session
        ..addText('你好')
        ..finish();
      await expectLater(
          session.ready,
          throwsA(isA<QwenTtsException>()
              .having((e) => e.message, 'message', contains('重新生成音色'))));
    });

    test('取消后音频流正常结束，下一句另起连接', () async {
      final session = await tts.open(voice: 'v1');
      session.addText('说到一半');
      await session.ready;
      await session.cancel();
      await session.audio.drain<void>();
      final next = await tts.open(voice: 'v1');
      next
        ..addText('重新说。')
        ..finish();
      await next.audio.drain<void>();
      expect(server.connections, 2);
    });

    test('Key 不对时连接被拒绝并提示', () async {
      final wrong = QwenTts(
          storage: MemoryStorage(), apiKey: () => 'nope', wsUrl: server.url);
      await expectLater(
          wrong.open(voice: 'v1'), throwsA(isA<QwenTtsException>()));
    });
  });

  group('流式对话', () {
    test('StreamedReplyParser 增量取出 reply，并先拿到 emotion 和 action', () {
      final parser = StreamedReplyParser();
      expect(parser.feed('{"emotion": "sad", "act'), '');
      expect(parser.feed('ion": "talk", "reply": "你怎么'), '你怎么');
      expect(parser.emotion, 'sad');
      expect(parser.action, 'talk');
      expect(parser.feed(r'才回来\n我等了\"好久\"'), '才回来\n我等了"好久"');
      expect(parser.feed('。"}'), '。');
      expect(parser.feed(''), '');
    });

    test('转义被拆在两段之间时不会吐出半个字符', () {
      final parser = StreamedReplyParser();
      expect(parser.feed(r'{"reply": "好\'), '好');
      expect(parser.feed(r'u4f60呀"}'), '你呀');
    });

    test('sendMessage 流式：边收边交出文字，最后结果与整段请求一致', () async {
      final deltas = <String>[];
      String? emotion, action;
      final api = DeepSeekApi(
        apiKey: 'key',
        provider: LlmProvider.mimo,
        maxRetries: 1,
        client: MockClient.streaming((request, body) async {
          final sent = jsonDecode(await body.bytesToString());
          expect(sent['stream'], isTrue);
          String chunk(String content) => 'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': content}
                  }
                ]
              })}\n\n';
          final parts = [
            chunk('{"emotion": "happy", "action": "greeting", '),
            chunk('"reply": "回来啦，'),
            chunk('今天怎么样？"}'),
            'data: ${jsonEncode({
                  'choices': [],
                  'usage': {'prompt_tokens': 11, 'completion_tokens': 5}
                })}\n\n',
            'data: [DONE]\n\n',
          ];
          return http.StreamedResponse(
              Stream.fromIterable(parts.map(utf8.encode)), 200);
        }),
      );
      final result = await api.sendMessage(
        character: testCharacter,
        history: const [],
        userMessage: '我回来了',
        onReplyDelta: deltas.add,
        onMeta: (e, a) {
          emotion = e;
          action = a;
        },
      );
      expect(deltas.join(), '回来啦，今天怎么样？');
      expect(deltas.length, 2);
      expect(emotion, 'happy');
      expect(action, 'greeting');
      expect(result['reply'], '回来啦，今天怎么样？');
    });

    test('流式请求失败且还没出字时，退回整段请求', () async {
      var calls = 0;
      final api = DeepSeekApi(
        apiKey: 'key',
        provider: LlmProvider.mimo,
        maxRetries: 1,
        client: MockClient.streaming((request, body) async {
          final sent = jsonDecode(await body.bytesToString());
          calls++;
          if (sent['stream'] == true) {
            return http.StreamedResponse(const Stream.empty(), 500);
          }
          return http.StreamedResponse(
              Stream.value(utf8.encode(jsonEncode({
                'choices': [
                  {
                    'message': {
                      'content':
                          '{"emotion":"neutral","action":"talk","reply":"在呢"}'
                    }
                  }
                ]
              }))),
              200);
        }),
      );
      final result = await api.sendMessage(
          character: testCharacter,
          history: const [],
          userMessage: '在吗',
          onReplyDelta: (_) {});
      expect(result['reply'], '在呢');
      expect(calls, 2);
    });
  });
}
