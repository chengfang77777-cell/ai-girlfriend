import 'dart:async';
import 'dart:convert';

import 'package:ai_girlfriend/data/doubao_tts.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  group('JsonObjectSplitter', () {
    test('把首尾相接、被随意切开的 JSON 对象拆回一个个完整的对象', () {
      final splitter = JsonObjectSplitter();
      final first = splitter.add('{"code":0,"data":"QUJD"}{"code":0,"da');
      expect(first, ['{"code":0,"data":"QUJD"}']);
      final second = splitter.add('ta":"REVG"}\n{"code":20000000,"mess');
      expect(second, ['{"code":0,"data":"REVG"}']);
      expect(splitter.add('age":"ok"}'), ['{"code":20000000,"message":"ok"}']);
    });

    test('字符串里的花括号和转义引号不影响拆分', () {
      final splitter = JsonObjectSplitter();
      final objects = splitter
          .add(r'{"message":"a } \" { b","sentence":{"text":"好"}}{"x":1}');
      expect(objects.length, 2);
      expect(jsonDecode(objects.first)['message'], 'a } " { b');
    });
  });

  group('DoubaoSpeechSession', () {
    test('按句子攒文字：凑够一句就合成，音频按顺序接在一条流里', () async {
      final spoken = <String>[];
      final session = DoubaoSpeechSession((text, onAudio, stop) async {
        spoken.add(text);
        onAudio(utf8.encode('<$text>'));
      });
      final audio = session.audio.map(utf8.decode).toList();
      session
        ..addText('回来啦～今天')
        ..addText('累不累？我给你留了')
        ..addText('小蛋糕')
        ..finish();
      await session.ready;
      // 第一句凑够就先合成；合成它的工夫里攒下的后两段合成一次发出去
      expect(await audio, ['<回来啦～>', '<今天累不累？我给你留了小蛋糕>']);
      expect(spoken.length, 2);
    });

    test('第一段写到逗号、够长就先念，不等整句写完；后面仍按整句切', () async {
      final spoken = <String>[];
      final gate = Completer<void>();
      final session = DoubaoSpeechSession((text, onAudio, stop) async {
        spoken.add(text);
        onAudio(utf8.encode(text));
        if (spoken.length == 1) await gate.future;
      });
      session.addText('嗯，');
      expect(spoken, isEmpty, reason: '太短的半句不单独念，免得一顿一顿');
      session.addText('那我们晚上去吃火锅，');
      await pumpEventQueue();
      expect(spoken, ['嗯，那我们晚上去吃火锅，']);
      session
        ..addText('你下班几点，')
        ..addText('到时候我去接你。')
        ..finish();
      gate.complete();
      await session.audio.drain<void>();
      expect(spoken, ['嗯，那我们晚上去吃火锅，', '你下班几点，到时候我去接你。']);
    });

    test('流式并发预取：第一句未合成完时提前发起第二句请求，且音频仍按严格顺序流出', () async {
      final started = <String>[];
      final gates = <String, Completer<void>>{};
      final session = DoubaoSpeechSession((text, onAudio, stop) async {
        started.add(text);
        final gate = Completer<void>();
        gates[text] = gate;
        await gate.future;
        onAudio(utf8.encode('<$text>'));
      });
      final audio = session.audio.map(utf8.decode).toList();
      session.addText('第一句已经很长足够了，');
      await pumpEventQueue();
      expect(started, ['第一句已经很长足够了，']);

      // 第一句尚未完成时送入第二句：应在后台直接启动预取
      session
        ..addText('第二句紧跟着来。')
        ..finish();
      await pumpEventQueue();
      expect(started, ['第一句已经很长足够了，', '第二句紧跟着来。']);

      // 先让第二句完成，再让第一句完成：输出必须先出第一句，再出第二句
      gates['第二句紧跟着来。']!.complete();
      await pumpEventQueue();
      gates['第一句已经很长足够了，']!.complete();
      expect(await audio, ['<第一句已经很长足够了，>', '<第二句紧跟着来。>']);
    });

    test('整句话没有可以念的字时，以“没有可朗读的内容”结束', () async {
      final session = DoubaoSpeechSession((text, onAudio, stop) async {
        fail('不应该发请求');
      });
      session
        ..addText('……')
        ..finish();
      await expectLater(
          session.ready,
          throwsA(isA<DoubaoTtsException>()
              .having((e) => e.message, 'message', '没有可朗读的内容')));
    });

    test('合成出错时把提示传出去；取消以后不再出声', () async {
      final failing = DoubaoSpeechSession((text, onAudio, stop) async {
        throw const DoubaoTtsException('豆包语音的 API Key 无效');
      });
      failing
        ..addText('你好呀。')
        ..finish();
      await expectLater(failing.ready, throwsA(isA<DoubaoTtsException>()));

      final cancelled = DoubaoSpeechSession((text, onAudio, stop) async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(stop(), isTrue);
        onAudio([1, 2, 3]);
      });
      final audio = cancelled.audio.toList();
      cancelled.addText('你好呀。');
      await cancelled.cancel();
      expect(await audio, isEmpty);
    });
  });

  group('DoubaoTts', () {
    late MemoryStorage storage;
    late List<http.BaseRequest> requests;
    late List<Map<String, dynamic>> bodies;
    late List<int> designStatuses;
    final character = PresetCharacters.getPresets().first;

    DoubaoTts build({String key = 'speech-key'}) => DoubaoTts(
          storage: storage,
          apiKey: () => key,
          pollInterval: Duration.zero,
          client: MockClient.streaming((request, body) async {
            requests.add(request);
            final sent =
                jsonDecode(await body.bytesToString()) as Map<String, dynamic>;
            bodies.add(sent);
            if (request.headers['X-Api-Key'] != 'speech-key') {
              return http.StreamedResponse(
                  Stream.value(utf8.encode(jsonEncode({
                    'header': {'code': 45000010, 'message': 'Invalid X-Api-Key'}
                  }))),
                  401);
            }
            if (request.url.path.endsWith('/voice_design') ||
                request.url.path.endsWith('/get_voice')) {
              return http.StreamedResponse(
                  Stream.value(utf8.encode(jsonEncode({
                    'speaker_id': sent['speaker_id'],
                    'status': designStatuses.removeAt(0),
                  }))),
                  200);
            }
            // 合成：音频分两块到，第二块和结束帧挤在同一个分片里
            return http.StreamedResponse(
                Stream.fromIterable([
                  '{"code":0,"message":"","data":"${base64Encode([1, 2])}"}',
                  '{"code":0,"data":"${base64Encode([3])}"}'
                      '{"code":20000000,"message":"ok","data":null}',
                ].map(utf8.encode)),
                200);
          }),
        );

    setUp(() {
      storage = MemoryStorage();
      requests = [];
      bodies = [];
      designStatuses = [2];
    });

    test('槽位 ID 的整理', () {
      expect(DoubaoTts.parseSlots(' S_aaa， S_bbb;S_aaa\nS_ccc '),
          ['S_aaa', 'S_bbb', 'S_ccc']);
      expect(DoubaoTts.parseSlots('  '), isEmpty);
    });

    test('没有槽位：用现成的 2.0 音色，带语音指令，按官方文档的格式请求', () async {
      final tts = build();
      // 没有槽位时不用设计，现成音色就是“已经准备好”的音色（不会提示“第一次用这个声音”）
      expect(tts.cachedVoice(character), DoubaoTts.presetVoices['preset_01']);
      expect(tts.designedVoice(character), isNull);
      final voice = await tts.ensureVoice(character);
      expect(voice, DoubaoTts.presetVoices['preset_01']);
      expect(requests, isEmpty);

      final session = await tts.start(character: character, voice: voice);
      final audio = session.audio.toList();
      session
        ..addText('你回来啦。')
        ..finish();
      await session.ready;
      expect((await audio).expand((chunk) => chunk), [1, 2, 3]);

      final request = requests.single;
      expect(request.url.toString(),
          'https://openspeech.bytedance.com/api/v3/tts/unidirectional');
      expect(request.headers['X-Api-Key'], 'speech-key');
      expect(request.headers['X-Api-Resource-Id'], 'seed-tts-2.0');
      expect(request.headers['X-Api-Request-Id'], isNotEmpty);
      final params = bodies.single['req_params'] as Map<String, dynamic>;
      expect(params['text'], '你回来啦。');
      expect(params['speaker'], voice);
      // PCM：播放器收到第一块就能出声，不用等 MP3 缓冲
      expect(params['audio_params'], {'format': 'pcm', 'sample_rate': 24000});
      expect(tts.audioFormat, 'pcm');
      // additions 是 JSON 字符串
      final additions = jsonDecode(params['additions'] as String);
      expect(additions['context_texts'], [DoubaoTts.softInstruction]);
      expect(additions['section_id'], isNotEmpty);
    });

    test('有槽位：按声音描述设计音色，等它生成好，记在本机；合成时走复刻资源', () async {
      final tts = build();
      await tts.saveSlots(['S_slot1', 'S_slot2']);
      designStatuses = [1, 1, 2];
      final voice = await tts.ensureVoice(character);
      expect(voice, 'S_slot1');
      expect(requests.map((r) => r.url.path), [
        '/api/v3/tts/voice_design',
        '/api/v3/tts/get_voice',
        '/api/v3/tts/get_voice',
      ]);
      final design = bodies.first;
      final profile = VoiceProfiles.forCharacter(character);
      expect(design['speaker_id'], 'S_slot1');
      expect(design['text'], profile.previewText);
      expect((design['prompt'] as Map)['text_prompt'], profile.prompt);
      expect(tts.cachedVoice(character), 'S_slot1');

      // 第二次直接用，不再请求
      final count = requests.length;
      expect(await tts.ensureVoice(character), 'S_slot1');
      expect(requests.length, count);

      // 别的角色拿下一个空槽位
      designStatuses = [2];
      final other = PresetCharacters.getPresets()[1];
      expect(await tts.ensureVoice(other), 'S_slot2');

      final session = await tts.start(character: character, voice: voice);
      session
        ..addText('你回来啦。')
        ..finish();
      await session.ready;
      expect(requests.last.headers['X-Api-Resource-Id'], 'seed-icl-2.0');
      final params = bodies.last['req_params'] as Map<String, dynamic>;
      expect(params['speaker'], 'S_slot1');
      // 设计出来的音色不带语音指令，只带同一段话的 section_id
      final additions = jsonDecode(params['additions'] as String) as Map;
      expect(additions.containsKey('context_texts'), isFalse);
      expect(additions['section_id'], isNotEmpty);
    });

    test('槽位都被占了：其余角色用现成音色；重新生成会用回自己的槽位', () async {
      final tts = build();
      await tts.saveSlots(['S_only']);
      expect(await tts.ensureVoice(character), 'S_only');
      final other = PresetCharacters.getPresets()[1];
      expect(await tts.ensureVoice(other), DoubaoTts.presetVoices[other.id]);
      await expectLater(tts.regenerateVoice(other),
          throwsA(isA<DoubaoTtsException>()));
      designStatuses = [2];
      await tts.regenerateVoice(character);
      expect(bodies.last['speaker_id'], 'S_only');
    });

    test('设计失败、密钥无效时给出说得清的提示', () async {
      final tts = build();
      await tts.saveSlots(['S_slot1']);
      designStatuses = [3];
      await expectLater(
          tts.ensureVoice(character),
          throwsA(isA<DoubaoTtsException>()
              .having((e) => e.message, 'message', contains('设计失败'))));
      expect(tts.designedVoice(character), isNull);
      expect(tts.cachedVoice(character), isNull, reason: '槽位还空着，下次还会再设计');

      final wrong = build(key: 'ark-key');
      final session = await wrong.start(
          character: character, voice: DoubaoTts.defaultVoice);
      session
        ..addText('你好呀。')
        ..finish();
      await expectLater(
          session.ready,
          throwsA(isA<DoubaoTtsException>()
              .having((e) => e.message, 'message', contains('火山方舟的密钥'))));
    });

    test('没填密钥时不可用', () async {
      final tts = build(key: '  ');
      expect(tts.available, isFalse);
      await expectLater(
          tts.start(character: character, voice: DoubaoTts.defaultVoice),
          throwsA(isA<DoubaoTtsException>()));
    });
  });
}
