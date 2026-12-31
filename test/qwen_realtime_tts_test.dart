import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/doubao_tts3.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen_realtime_tts.dart';
import 'package:ai_girlfriend/data/qwen_tts.dart' show QwenTts;
import 'package:ai_girlfriend/data/speech_engine.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  final character = PresetCharacters.getPresets().first;

  group('照稿念', () {
    late HttpServer server;
    late List<Map<String, dynamic>> sessions;
    late List<String> scripts;
    late int connections;
    late List<WebSocket> sockets;
    Future<void> dropAll() async {
      for (final socket in sockets) {
        await socket.close();
      }
    }

    /// 第几次请求念什么；默认照着念
    late String Function(int index, String script) speak;
    late Map<String, dynamic>? failure;
    late bool stall;

    /// 接下来第一条收到台词的连接不吭声
    late bool silenceNext;

    /// 前几次说念完了，却没给声音
    late int mute;
    late MemoryStorage storage;
    late List<Map<String, dynamic>> voiceCalls;
    late Completer<void> designGate;
    late Completer<void> sampleGate;
    late List<String> samples;

    setUp(() async {
      sessions = [];
      scripts = [];
      connections = 0;
      sockets = [];
      speak = (_, script) => script;
      failure = null;
      stall = false;
      silenceNext = false;
      mute = 0;
      storage = MemoryStorage();
      voiceCalls = [];
      designGate = Completer<void>()..complete();
      sampleGate = Completer<void>()..complete();
      samples = [];
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        expect(request.uri.queryParameters['model'], QwenRealtimeTts.model);
        final socket = await WebSocketTransformer.upgrade(request);
        connections++;
        sockets.add(socket);
        void send(Map<String, dynamic> event) => socket.add(jsonEncode(event));
        var script = '';
        socket.listen((data) {
          final event = jsonDecode(data as String) as Map<String, dynamic>;
          switch (event['type']) {
            case 'session.update':
              sessions.add(event['session'] as Map<String, dynamic>);
              send({'type': 'session.updated'});
            case 'conversation.item.create':
              script = (event['item']['content'] as List).first['text'];
              script = script.replaceFirst('【台词稿】', '');
              scripts.add(script);
            case 'response.create':
              if (failure != null) return send(failure!);
              if (silenceNext) {
                silenceNext = false;
                return;
              }
              final said = speak(scripts.length - 1, script);
              for (final char in said.split('')) {
                send({'type': 'response.audio_transcript.delta', 'delta': char});
              }
              if (mute-- <= 0) {
                send({
                  'type': 'response.audio.delta',
                  'delta': base64Encode(utf8.encode(said))
                });
              }
              if (stall) return;
              send({
                'type': 'response.done',
                'response': {'status': 'completed'}
              });
          }
        });
      });
    });
    tearDown(() => server.close(force: true));

    QwenRealtimeTts build(
        {bool race = false, Duration keepEvery = const Duration(minutes: 1)}) {
      final tts = QwenRealtimeTts(
        race: race,
        keepEvery: keepEvery,
        storage: storage,
        apiKey: () => 'k',
        wsUrl: 'ws://127.0.0.1:${server.port}/realtime',
        silenceLimit: const Duration(milliseconds: 600),
        sampleWait: const Duration(milliseconds: 200),
        loadSample: (asset) async {
          samples.add(asset);
          await sampleGate.future;
          return Uint8List(10);
        },
        client: MockClient((request) async {
          final input =
              (jsonDecode(request.body) as Map)['input'] as Map<String, dynamic>;
          voiceCalls.add(input);
          Object output = const {};
          if (input['action'] == 'list_voice') output = {'voice_list': []};
          if (input['voice_prompt'] != null) {
            await designGate.future;
            output = {
              'voice_id': 'designed-1',
              'preview_audio': {'data': base64Encode(Uint8List(100))}
            };
          } else if (input['audio'] != null) {
            final n = voiceCalls.where((c) => c['audio'] != null).length;
            output = {'voice_id': '${QwenRealtimeTts.model}-x-$n'};
          }
          return http.Response(jsonEncode({'output': output}), 200);
        }),
      );
      addTearDown(tts.dispose);
      return tts;
    }

    Future<String> say(QwenRealtimeTts tts, List<String> pieces,
        {String voice = 'v'}) async {
      final session = await tts.start(character: character, voice: voice);
      pieces.forEach(session.addText);
      session.finish();
      await session.ready;
      final bytes = <int>[];
      await session.audio.forEach(bytes.addAll);
      return utf8.decode(bytes);
    }

    test('按顺序一句句念，共用一条连接，不带语速参数', () async {
      final tts = build();
      expect(await say(tts, ['今天天气怎么样？', '你叫什么名字呀？', '嗯。']),
          '今天天气怎么样？你叫什么名字呀？嗯。');
      expect(sessions, hasLength(1));
      expect(sessions.single['voice'], 'v');
      expect(sessions.single['turn_detection'], isNull);
      expect(sessions.single.containsKey('speech_rate'), isFalse);
      await say(tts, ['你回来啦。']);
      expect(sessions, hasLength(1));
      // 换音色要换连接
      await say(tts, ['你回来啦。'], voice: 'w');
      expect(sessions.last['voice'], 'w');
    });

    test('自己答起话来时重念，一点错的声音都不放出去', () async {
      speak = (index, script) => index == 0 ? '今天是晴天，适合出去玩哦。' : script;
      expect(await say(build(), ['今天天气怎么样？']), '今天天气怎么样？');
      expect(sessions, hasLength(2));
    });

    test('说念完了却没给声音：换条连接重念，不会哑一句', () async {
      mute = 1;
      expect(await say(build(), ['今天天气怎么样？']), '今天天气怎么样？');
      expect(sessions, hasLength(2));
    });

    test('一直不照着念就报错', () async {
      speak = (_, __) => '我是千问，有什么可以帮你？';
      await expectLater(
          say(build(), ['你叫什么名字呀？']),
          throwsA(isA<SpeechException>()
              .having((e) => e.message, 'message', contains('没有照着念'))));
    });

    test('免费额度用完时说清楚', () async {
      failure = {
        'type': 'error',
        'error': {'code': 'AllocationQuota.FreeTierOnly', 'message': ''}
      };
      await expectLater(
          say(build(), ['你好呀。']),
          throwsA(isA<SpeechException>()
              .having((e) => e.message, 'message', qwenFreeTierMessage)));
    });

    test('被打断后马上能说下一句，不会混进上一句的声音', () async {
      stall = true;
      final tts = build();
      final first = await tts.start(character: character, voice: 'v');
      first.addText('这一句说到一半就被打断了。');
      await first.ready;
      await first.cancel();
      stall = false;
      expect(await say(tts, ['好，你说。']), '好，你说。');
      expect(sessions, hasLength(2));
    });

    test('第一段两条连接同时念：一条卡住也照样出声，声音只有一份', () async {
      final tts = build(race: true);
      await say(tts, ['你好呀。']);
      await tts.warmUp();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      silenceNext = true;
      final watch = Stopwatch()..start();
      expect(await say(tts, ['今天天气怎么样？', '嗯，你说。']), '今天天气怎么样？嗯，你说。');
      expect(watch.elapsedMilliseconds, lessThan(500), reason: '不用等卡住的那条超时');
      expect(scripts.where((s) => s == '今天天气怎么样？'), hasLength(2));
      expect(scripts.where((s) => s == '嗯，你说。'), hasLength(1),
          reason: '只有第一段陪跑');
    });

    test('两条都不照着念：还是会换条连接重念', () async {
      final tts = build(race: true);
      await say(tts, ['你好呀。']);
      await tts.warmUp();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final before = scripts.length;
      speak = (index, script) => index < before + 2 ? '我是千问，有什么可以帮你？' : script;
      expect(await say(tts, ['你叫什么名字呀？']), '你叫什么名字呀？');
    });

    test('说完话一直保着连接：重发设置不重连，断了自己补上', () async {
      final tts = build(keepEvery: const Duration(milliseconds: 60));
      await say(tts, ['在呢。']);
      final opened = connections;
      expect(opened, 1);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(connections, opened);
      expect(sessions.length, greaterThanOrEqualTo(3));
      expect(sessions.last, sessions.first);
      await say(tts, ['还在。']);
      expect(connections, opened, reason: '下一句不用再连');

      await dropAll();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(connections, opened + 1, reason: '还没人说话就已经补好了');
    });

    test('念到一半被打断：马上补一条连接，不等下一句才连', () async {
      stall = true;
      final tts = build();
      final session = await tts.start(character: character, voice: 'v');
      session.addText('今天天气怎么样？');
      await session.ready;
      expect(connections, 1);
      await session.cancel();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(connections, 2);
      stall = false;
      expect(await say(tts, ['还在。']), '还在。');
      expect(connections, 2);
    });

    test('没有回应时报错，不会一直等', () async {
      failure = {'type': 'nothing'};
      await expectLater(say(build(), ['你好呀。']), throwsA(isA<SpeechException>()));
    });

    test('预设角色用现成的录音复刻，第一句就是她自己的声音，不用设计', () async {
      final tts = build();
      expect(await tts.ensureVoice(character), '${QwenRealtimeTts.model}-x-1');
      expect(samples, ['assets/voices/${character.id}_1.mp3']);
      final clone = voiceCalls.singleWhere((c) => c['audio'] != null);
      expect(clone['audio'], startsWith('data:audio/mpeg;base64,'));
      expect(voiceCalls.where((c) => c['voice_prompt'] != null), isEmpty);
      await tts.ensureVoice(character);
      expect(samples, hasLength(1));
    });

    test('复刻太慢时先用系统音色顶上，好了就换回来', () async {
      sampleGate = Completer<void>();
      final tts = build();
      final ready = Completer<String>();
      tts.onPrepared = ready.complete;
      expect(await tts.ensureVoice(character), QwenRealtimeTts.fallbackVoice);
      sampleGate.complete();
      await ready.future;
      expect(await tts.ensureVoice(character), '${QwenRealtimeTts.model}-x-1');
    });

    test('挑声音：换成第几个就用第几段录音，换回来不用重做', () async {
      final tts = build();
      final first = await tts.ensureVoice(character);
      await tts.choose(character, 1);
      expect(samples.last, 'assets/voices/${character.id}_2.mp3');
      expect(tts.choiceOf(character), 1);
      expect(await tts.ensureVoice(character), isNot(first));
      await tts.choose(character, 0);
      expect(await tts.ensureVoice(character), first);
      expect(samples, hasLength(2));
    });

    test('都不喜欢时按描述现做一个；没做成就还用原来的', () async {
      final tts = build();
      final first = await tts.ensureVoice(character);
      expect(tts.hasDesigned(character), isFalse);
      await tts.regenerateVoice(character);
      expect(voiceCalls.where((c) => c['voice_prompt'] != null), hasLength(1));
      expect(tts.hasDesigned(character), isTrue);
      final made = await tts.ensureVoice(character);
      expect(made, isNot(first));
      await tts.regenerateVoice(character);
      expect(await tts.ensureVoice(character), isNot(made));
      await tts.choose(character, 0);
      expect(await tts.ensureVoice(character), first);
      designGate = Completer<void>()..future.ignore();
      final failing = tts.regenerateVoice(character);
      designGate.completeError(const FormatException('坏了'));
      await expectLater(failing, throwsA(anything));
      expect(tts.choiceOf(character), 0);
      expect(await tts.ensureVoice(character), first);
    });

    test('挑过的录音后来删掉了：回到默认的，不会去现做', () async {
      final tts = build();
      await tts.choose(character, 1);
      final key = 'qwen_realtime_choice_v2:${character.id}';
      expect(storage.getSetting<dynamic>(key), 'preset_01_2');
      await storage.setSetting(key, 'preset_01_99');
      expect(tts.choiceOf(character), 0);
      await tts.ensureVoice(character);
      expect(voiceCalls.where((c) => c['voice_prompt'] != null), isEmpty);
    });

    test('夏柠、拉姆重新做音色时试读专门的话，免得台词把嗓子带偏', () async {
      for (final id in ['preset_03', 'preset_06']) {
        final one =
            PresetCharacters.getPresets().firstWhere((c) => c.id == id);
        final profile = VoiceProfiles.forRealtime(one);
        expect(profile.designText, isNotNull);
        expect(profile.designText!.length, inInclusiveRange(60, 200));
        await build().regenerateVoice(one);
        expect(
            voiceCalls
                .lastWhere((c) => c['voice_prompt'] != null)['preview_text'],
            profile.designText);
      }
    });

    test('启动时把每个角色的声音都备好；做过的不重做', () async {
      final presets = PresetCharacters.getPresets();
      await build().prepareAll(presets);
      expect(samples, hasLength(presets.length));
      await build().prepareAll(presets);
      expect(samples, hasLength(presets.length));
    });

    test('专属音色在后台做，先用系统音色；做好后换上并记住', () async {
      final character = PresetCharacters.getPresets().first.copyWith(
          id: 'custom-1', voiceDescription: '22岁的年轻女生，声音清澈。');
      designGate = Completer<void>();
      final tts = build();
      final ready = Completer<String>();
      tts.onPrepared = ready.complete;
      expect(await tts.ensureVoice(character), QwenRealtimeTts.fallbackVoice);
      expect(tts.isPreparing(character), isTrue);
      await tts.ensureVoice(character);
      designGate.complete();
      expect(await ready.future, character.id);
      expect(await tts.ensureVoice(character), '${QwenRealtimeTts.model}-x-1');
      final design = voiceCalls.where((c) => c['voice_prompt'] != null);
      expect(design, hasLength(1));
      final clone = voiceCalls.singleWhere((c) => c['audio'] != null);
      expect(clone['target_model'], QwenRealtimeTts.model);
      expect(clone['audio'], startsWith('data:audio/wav;base64,'));
      expect((clone['prefix'] as String).length, lessThanOrEqualTo(10));
      // 设计出来的中间音色要删掉，不占账号的名额
      expect(
          voiceCalls.where((c) =>
              c['action'] == 'delete_voice' && c['voice_id'] == 'designed-1'),
          hasLength(1));
    });
  });

  test('每个预设角色备的录音都在应用里，数量对得上', () {
    for (final character in PresetCharacters.getPresets()) {
      final names = VoiceProfiles.realtimeSamples[character.id]!;
      expect(names.length, greaterThanOrEqualTo(2), reason: character.id);
      for (final name in names) {
        expect(name, startsWith(character.id));
        expect(File('assets/voices/$name.mp3').existsSync(), isTrue,
            reason: name);
      }
    }
    // 不留用不到的录音，免得白占安装包
    expect(Directory('assets/voices').listSync(),
        hasLength(VoiceProfiles.realtimeSamples.values.expand((v) => v).length));
  });

  test('对稿：容一个字的出入，太短的句子等念完再判断', () {
    bool? check(String script, String said, {bool complete = false}) =>
        QwenRealtimeTts.followsScript(script, said, complete: complete);
    expect(check('今天天气怎么样？', '今天'), isNull);
    expect(check('今天天气怎么样？', '今天天气怎么'), isTrue);
    expect(check('今天天气怎么样？', '今天天汽怎么'), isTrue);
    expect(check('今天天气怎么样？', '今天是晴天呀'), isFalse);
    expect(check('[sad]我等了你好久。', '我等了你好久'), isTrue);
    expect(check('嗯。', '嗯'), isNull);
    expect(check('嗯。', '嗯。', complete: true), isTrue);
    expect(check('嗯。', '嗯，我在听，你慢慢说。', complete: true), isFalse);
    // 开头的语气词模型写回来常常是另一个字，不能因此当成没照着念
    expect(check('诶诶，你终于回来啦～', '哎哎，你终于回来啦'), isTrue);
    expect(check('诶诶，你终于回来啦～', '哎，'), isNull);
    expect(check('诶，你终于回来啦。', '哎，今天天气真不错'), isFalse);
  });

  test('豆包 3.0：换一个音色会记住，换完一圈回到原来的', () async {
    final storage = MemoryStorage();
    final tts = DoubaoTts3(apiKey: () => 'k', storage: storage);
    addTearDown(tts.dispose);
    final original = tts.voiceOf(character);
    await tts.regenerateVoice(character);
    final next = tts.voiceOf(character);
    expect(next, isNot(original));
    expect(DoubaoTts3(apiKey: () => 'k', storage: storage).voiceOf(character),
        next);
    for (var i = 1; i < DoubaoTts3.presetVoices.length; i++) {
      await tts.regenerateVoice(character);
    }
    expect(tts.voiceOf(character), original);
  });

  test('方舟账户欠费不再说成密钥不对', () {
    expect(authFailureMessage('{"error":{"code":"AccountOverdueError"}}'),
        arkOverdueMessage);
    expect(authFailureMessage('{"error":{"code":"AuthenticationError"}}'),
        contains('API Key'));
  });
}
