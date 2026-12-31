import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/doubao_tts3.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/mimo_asr.dart';
import 'package:ai_girlfriend/data/qwen_asr.dart';
import 'package:ai_girlfriend/data/speech_recognizer.dart';
import 'package:ai_girlfriend/domain/speech_check.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

/// 识别结果固定的假识别服务。
class _Recognizer implements SpeechRecognizer, RecognitionSession {
  _Recognizer(this.result);
  final Object result;
  int bytes = 0;

  @override
  String get id => 'fake';
  @override
  bool get available => true;
  @override
  bool get streaming => false;
  @override
  Future<void> warmUp() async {}
  @override
  RecognitionSession start(
          {void Function(String text)? onPartial,
          void Function()? onEndpoint}) =>
      this;
  @override
  void addAudio(Uint8List pcm) => bytes += pcm.length;
  @override
  Future<String> finish() async =>
      result is String ? result as String : throw result;
  @override
  void cancel() {}
}

void main() {
  group('豆包语音合成 3.0', () {
    late List<http.BaseRequest> requests;
    late List<Map<String, dynamic>> bodies;

    DoubaoTts3 build(String response, {int status = 200}) => DoubaoTts3(
          apiKey: () => ' speech-key ',
          client: MockClient.streaming((request, body) async {
            requests.add(request);
            bodies.add(jsonDecode(await body.bytesToString())
                as Map<String, dynamic>);
            // 故意把一行拆成两块送：一个数据块可能只有半行
            final bytes = utf8.encode(response);
            final half = bytes.length ~/ 2;
            return http.StreamedResponse(
                Stream.fromIterable(
                    [bytes.sublist(0, half), bytes.sublist(half)]),
                status);
          }),
        );

    setUp(() {
      requests = [];
      bodies = [];
    });

    String event(Map<String, dynamic> value) => '${jsonEncode(value)}\n';
    String audio(String text) =>
        event({'event': 'audio', 'audio': base64Encode(utf8.encode(text))});
    final closed = event({
      'event': 'final',
      'is_final': true,
      'reason': 'TTS_STREAM_FINAL_REASON_CLOSED'
    });

    test('按官方文档发请求，音频按顺序流出', () async {
      final tts = build('${event({'event': 'ready'})}${audio('一')}${audio('二')}$closed');
      final session = await tts.start(
          character: testCharacter, voice: DoubaoTts3.defaultVoice);
      session
        ..addText('你回来啦。')
        ..finish();
      await session.ready;
      final heard = await session.audio.expand((chunk) => chunk).toList();
      expect(utf8.decode(heard), '一二');
      expect(
          '${requests.single.url}',
          'https://voice.cn-beijing.volces.com/api/v3/text-to-speech/'
          'multi_female_wenrouxiaoya_v3_uranus_bigtts/streaming');
      expect(requests.single.headers['X-Api-Key'], 'speech-key');
      expect(bodies.single['text'], '你回来啦。');
      expect(bodies.single['model_id'], 'doubao-seed-tts-3.0');
      expect(bodies.single['output_format'],
          {'format': 'pcm', 'sample_rate': 24000});
      expect(bodies.single['voice_settings']['fidelity_boost'], isFalse);
    });

    Future<Object?> failure(DoubaoTts3 tts) async {
      final session = await tts.start(
          character: testCharacter, voice: DoubaoTts3.defaultVoice);
      session
        ..addText('你好。')
        ..finish();
      try {
        await session.ready;
        await session.audio.drain<void>();
        return null;
      } catch (error) {
        return error;
      }
    }

    test('密钥不对、没开通、中途断开都给看得懂的提示', () async {
      final wrong = event({
        'event': 'error',
        'error': {'code': 'unauthorized', 'message': 'Invalid X-Api-Key'}
      });
      expect('${await failure(build(wrong, status: 401))}', contains('火山方舟的密钥'));
      expect('${await failure(build('{}', status: 403))}', contains('开通'));
      expect('${await failure(build(audio('半')))}', contains('中断'));
    });

    test('只用 3.0 的现成音色', () {
      final tts = build(closed);
      for (final voice in DoubaoTts3.presetVoices.values) {
        expect(voice, matches(RegExp(r'^multi_female_.*_v3_uranus_bigtts$')));
      }
      expect(tts.cachedVoice(testCharacter), isNotNull);
      expect(tts.emotionTag('sad'), '[sad]');
      expect(tts.emotionTag('neutral'), '');
    });
  });

  group('千问流式语音识别', () {
    late HttpServer server;
    late List<Object> received; // 指令名，或音频字节数
    late Map<String, dynamic> start;
    late List<Map<String, dynamic>> Function(String action) reply;

    Map<String, dynamic> sentence(int id, String text, {bool end = false}) => {
          'header': {'event': 'result-generated'},
          'payload': {
            'output': {
              'sentence': {
                'sentence_id': id,
                'text': text,
                'sentence_end': end,
                'heartbeat': false
              }
            }
          }
        };
    Map<String, dynamic> event(String name, [Map<String, dynamic>? more]) => {
          'header': {'event': name, ...?more},
          'payload': <String, dynamic>{}
        };

    setUp(() async {
      received = [];
      start = {};
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        if (request.headers.value('authorization') != 'Bearer good') {
          request.response.statusCode = 401;
          await request.response.close();
          return;
        }
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((data) {
          if (data is List<int>) {
            received.add(data.length);
            return;
          }
          final message = jsonDecode(data as String) as Map<String, dynamic>;
          final action = message['header']['action'] as String;
          received.add(action);
          if (action == 'run-task') {
            start = message['payload'] as Map<String, dynamic>;
          }
          for (final event in reply(action)) {
            socket.add(jsonEncode(event));
          }
        });
      });
    });
    tearDown(() => server.close(force: true));

    QwenAsr asr({String key = 'good'}) => QwenAsr(
          apiKey: () => key,
          url: 'ws://127.0.0.1:${server.port}',
          hotwords: () => ['苏晚', ' ', '残血', '苏晚'],
        );

    test('等服务端说开始了才送音频，几句话按顺序拼起来', () async {
      reply = (action) => switch (action) {
            'run-task' => [event('task-started')],
            'finish-task' => [
                sentence(1, '苏晚，'),
                sentence(1, '苏晚，我残血了。', end: true),
                sentence(2, '救我。', end: true),
                event('task-finished')
              ],
            _ => const [],
          };
      final partials = <String>[];
      final session = asr().start(onPartial: partials.add);
      session.addAudio(Uint8List(5000)); // 还没连上就开始说
      expect(await session.finish(), '苏晚，我残血了。救我。');
      expect(received, ['run-task', 3200, 1800, 'finish-task']);
      expect(start['model'], 'qwen-audio-4-asr-streaming');
      expect(start['parameters']['intermediate_result_enabled'], isTrue);
      expect(start['parameters'].containsKey('vad_model'), isFalse);
      expect(start['parameters']['format'], 'pcm');
      expect(start['parameters']['sample_rate'], 16000);
      expect(start['parameters']['vocabulary'], {'苏晚': 4, '残血': 4});
    });

    test('Paraformer：不带它不认的参数，没有句子编号也能拼对', () async {
      Map<String, dynamic> part(int begin, String text, {bool end = false}) {
        final result = sentence(0, text, end: end);
        (result['payload']['output']['sentence'] as Map)
          ..remove('sentence_id')
          ..['begin_time'] = begin;
        return result;
      }

      reply = (action) => switch (action) {
            'run-task' => [event('task-started')],
            'finish-task' => [
                part(100, '残血'),
                part(100, '残血了。', end: true),
                part(1900, '救我。', end: true),
                event('task-finished')
              ],
            _ => const [],
          };
      final paraformer = QwenAsr(
          apiKey: () => 'good',
          url: 'ws://127.0.0.1:${server.port}',
          modelId: QwenAsr.paraformerModel,
          hotwords: () => ['苏晚']);
      expect(paraformer.id, 'paraformer');
      expect(await paraformer.start().finish(), '残血了。救我。');
      expect(start['model'], 'paraformer-realtime-v2');
      expect(start['parameters'].containsKey('vocabulary'), isFalse);
      expect(start['parameters'].containsKey('intermediate_result_enabled'),
          isFalse);
    });

    test('整句话被放进引号里时去掉引号', () async {
      reply = (action) => switch (action) {
            'run-task' => [event('task-started')],
            'finish-task' => [
                sentence(1, '“夏柠，你看这个怎么样？”', end: true),
                event('task-finished')
              ],
            _ => const [],
          };
      expect(await asr().start().finish(), '夏柠，你看这个怎么样？');
    });

    test('边说边出字，停顿够久时告诉调用方这句说完了', () async {
      reply = (action) => action == 'run-task'
          ? [
              event('task-started'),
              sentence(1, '在吗'),
              sentence(1, '在吗？', end: true)
            ]
          : [event('task-finished')];
      final ended = Completer<void>();
      final partials = <String>[];
      final session =
          asr().start(onPartial: partials.add, onEndpoint: ended.complete);
      await ended.future.timeout(const Duration(seconds: 5));
      expect(partials, ['在吗', '在吗？']);
      expect(await session.finish(), '在吗？');
    });

    test('免费额度用完、密钥不对时给看得懂的提示', () async {
      reply = (_) => [
            event('task-failed',
                {'error_code': 'AllocationQuota.FreeTierOnly', 'error_message': ''})
          ];
      Future<String> message(QwenAsr asr) async {
        try {
          return await asr.start().finish();
        } on AsrException catch (error) {
          return error.message;
        }
      }

      expect(await message(asr()), qwenFreeTierMessage);
      expect(await message(asr(key: 'bad')), contains('API Key'));
    });
  });

  group('测试连接', () {
    late MemoryStorage storage;
    setUp(() => storage = MemoryStorage());
    final clip = Uint8List(44 + 3200);

    test('把火山方舟的密钥填到豆包语音里时，直接说填错了平台', () async {
      await ApiKeys(storage).save(ModelRole.chat, 'ark', 'same-key');
      for (final id in [TtsEngines.doubao3, TtsEngines.doubao]) {
        final result = await checkTts(id, 'same-key', storage);
        expect(result.ok, isFalse);
        expect(result.message, contains('火山方舟的密钥'));
      }
      final asr =
          await checkAsr(AsrEngines.doubao, 'same-key', storage, clip: clip);
      expect(asr.message, contains('火山方舟的密钥'));
    });

    test('语音模型：真的收到声音才算通', () async {
      DoubaoTts3 engine(String body, int status) => DoubaoTts3(
          apiKey: () => 'k',
          client: MockClient((_) async => http.Response(body, status)));
      final good = await checkTts(TtsEngines.doubao3, 'k', storage,
          engine: engine(
              '{"event":"audio","audio":"AAAA"}\n{"event":"final"}\n', 200));
      expect(good.ok, isTrue);
      expect(good.message, contains('开始出声'));
      final bad = await checkTts(TtsEngines.doubao3, 'k', storage,
          engine: engine('{}', 403));
      expect(bad.ok, isFalse);
      expect(bad.message, contains('开通'));
    });

    test('语音输入：认出测试录音里的话才算通', () async {
      final heard = _Recognizer('你好呀');
      final good = await checkAsr(AsrEngines.qwen4, 'k', storage,
          recognizer: heard, clip: clip);
      expect(good.ok, isTrue);
      expect(good.message, contains('“你好呀”'));
      expect(heard.bytes, 3200, reason: '去掉 44 字节的文件头');

      final silent = await checkAsr(AsrEngines.qwen4, 'k', storage,
          recognizer: _Recognizer(''), clip: clip);
      expect(silent.ok, isFalse);
      final failed = await checkAsr(AsrEngines.qwen4, 'k', storage,
          recognizer: _Recognizer(const AsrException('连不上')), clip: clip);
      expect(failed, (ok: false, message: '连不上'));
    });

    testWidgets('没指定录音时用应用自带的那段', (tester) async {
      final heard = _Recognizer('你好呀');
      await tester.runAsync(() =>
          checkAsr(AsrEngines.qwen4, 'k', storage, recognizer: heard));
      expect(heard.bytes, File(asrCheckClip).lengthSync() - 44);
    });

    test('自带的测试录音是 16 kHz 单声道 16 位', () {
      final wav = File(asrCheckClip).readAsBytesSync();
      final data = ByteData.sublistView(wav);
      expect(data.getUint16(22, Endian.little), 1);
      expect(data.getUint32(24, Endian.little), 16000);
      expect(data.getUint16(34, Endian.little), 16);
      expect(ascii.decode(wav.sublist(36, 40)), 'data');
    });
  });
}
