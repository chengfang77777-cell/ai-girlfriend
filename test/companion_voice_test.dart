import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/domain/audio_playback.dart';
import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  test('音量计算', () {
    expect(pcm16Rms(pcmChunk(1000)), closeTo(1000, 0.001));
    expect(pcm16Rms(pcmChunk(0)), 0);
    expect(pcm16Rms(Uint8List(0)), 0);
  });

  test('WAV 文件头正确，时长能被播放器读出', () {
    final wav = wavFromPcm16(pcmChunk(1000, samples: 16000));
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
    expect(wav.length, 44 + 32000);
    expect(AudioPlayback.wavDuration(wav), const Duration(seconds: 1));
  });

  group('断句', () {
    test('一句话：开头不吞字，安静够久后给出整句', () {
      final vad = EnergyVad();
      var starts = 0;
      Uint8List? utterance;
      void feed(int amplitude, int count) {
        for (var i = 0; i < count; i++) {
          final result =
              vad.add(pcmChunk(amplitude), onStart: () => starts++);
          if (result != null) utterance = result;
        }
      }

      feed(50, 5);
      expect(vad.speaking, isFalse);
      feed(5000, 10);
      expect(vad.speaking, isTrue);
      expect(starts, 1);
      feed(50, 8);
      expect(utterance, isNull, reason: '安静还不够久');
      feed(50, 1);
      expect(utterance, isNotNull);
      expect(vad.speaking, isFalse);
      // 1 秒人声 + 0.9 秒收尾 + 开口前保留的一小段
      final chunks = utterance!.length ~/ 3200;
      expect(chunks, inInclusiveRange(20, 24));
    });

    test('一下短促的响声不算说话', () {
      final vad = EnergyVad();
      Uint8List? utterance;
      for (final amplitude in [
        ...List.filled(5, 50),
        ...List.filled(2, 6000),
        ...List.filled(12, 50)
      ]) {
        utterance ??= vad.add(pcmChunk(amplitude));
      }
      expect(utterance, isNull);
      expect(vad.speaking, isFalse);
    });

    test('稳定的底噪不会被当成说话', () {
      final vad = EnergyVad();
      var starts = 0;
      for (var i = 0; i < 80; i++) {
        vad.add(pcmChunk(450), onStart: () => starts++);
      }
      expect(starts, 0);
    });

    test('说得太久会被强制断句', () {
      final vad = EnergyVad(maxSpeechMs: 2000);
      Uint8List? utterance;
      for (var i = 0; i < 30 && utterance == null; i++) {
        utterance = vad.add(pcmChunk(5000));
      }
      expect(utterance, isNotNull);
    });
  });

  test('识别结果清理', () {
    expect(AsrService.cleanTranscript('  你好 呀 \n'), '你好 呀');
    expect(AsrService.cleanTranscript('。。。'), '');
    expect(AsrService.cleanTranscript(' ， '), '');
  });

  group('语音识别请求', () {
    test('按 MiMo 文档的格式发出，返回识别文字', () async {
      late Map<String, dynamic> body;
      late Map<String, String> headers;
      final asr = AsrService(
          apiKey: () => 'key-for-test',
          clientFactory: () async => MockClient((request) async {
                body = jsonDecode(request.body) as Map<String, dynamic>;
                headers = request.headers;
                return http.Response.bytes(
                    utf8.encode(jsonEncode({
                      'choices': [
                        {
                          'message': {'content': ' 帮我看看这个报错。 '}
                        }
                      ]
                    })),
                    200);
              }));
      final text = await asr.transcribe(pcmChunk(3000, samples: 8000));
      expect(text, '帮我看看这个报错。');
      expect(body['model'], 'mimo-v2.5-asr');
      expect(body['asr_options'], {'language': 'zh'});
      final part = body['messages'][0]['content'][0];
      expect(part['type'], 'input_audio');
      final data = part['input_audio']['data'] as String;
      expect(data, startsWith('data:audio/wav;base64,'));
      final wav = base64Decode(data.split(',').last);
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(headers['api-key'], 'key-for-test');
    });

    test('没填 Key、认证失败时给出明确提示', () async {
      expect(
          () => AsrService(apiKey: () => '').transcribe(pcmChunk(1000)),
          throwsA(isA<AsrException>()));
      final asr = AsrService(
          apiKey: () => 'bad',
          clientFactory: () async =>
              MockClient((request) async => http.Response('{}', 401)));
      expect(
          () => asr.transcribe(pcmChunk(1000)),
          throwsA(isA<AsrException>().having(
              (e) => e.message, 'message', contains('MiMo API Key'))));
    });
  });

  group('按键说话与开放麦', () {
    late FakeBridge bridge;
    late List<String> heard;
    late List<String> errors;
    late int interruptions;
    late bool canListen;
    late bool herTurn;
    late bool herBusy;
    late String asrText;
    late VoiceInput voice;

    setUp(() {
      bridge = FakeBridge();
      heard = [];
      errors = [];
      interruptions = 0;
      canListen = true;
      herTurn = false;
      herBusy = false;
      asrText = '晚上吃什么';
      final asr = AsrService(
          apiKey: () => 'key',
          clientFactory: () async => MockClient((request) async =>
              http.Response.bytes(
                  utf8.encode(jsonEncode({
                    'choices': [
                      {
                        'message': {'content': asrText}
                      }
                    ]
                  })),
                  200)));
      voice = VoiceInput(
        bridge: bridge,
        recognizer: () => BatchRecognizer(asr),
        onText: (text) async => heard.add(text),
        onError: errors.add,
        onSpeechStart: () => interruptions++,
        isSpeaking: () => herTurn,
        isBusy: () => herTurn || herBusy,
        canListen: () => canListen,
      );
    });

    tearDown(() => voice.dispose());

    test('按住说话、松开后识别并发出', () async {
      await voice.pushStart();
      expect(voice.state, VoiceInputState.recording);
      expect(interruptions, 1, reason: '一按下就打断她');
      for (var i = 0; i < 8; i++) {
        bridge.mic.add(pcmChunk(4000));
      }
      await voice.pushEnd();
      expect(heard, ['晚上吃什么']);
      expect(voice.state, VoiceInputState.off);
      expect(bridge.micStops, 1, reason: '不用时关掉麦克风');
    });

    test('一句话里停顿、按键松开：先把听到的交出去；接着说会再交一次', () async {
      final likely = <String>[];
      final streaming = _PartialRecognizer()
        ..script(['晚上', '晚上吃', '晚上吃', '晚上吃火锅', '晚上吃火锅', '晚上吃火锅'], '晚上吃火锅。');
      voice.dispose();
      voice = VoiceInput(
        bridge: bridge,
        recognizer: () => streaming,
        onText: (text) async => heard.add(text),
        onError: errors.add,
        onLikelyDone: likely.add,
        isSpeaking: () => herTurn,
        isBusy: () => herTurn || herBusy,
        canListen: () => canListen,
      );
      await voice.setOpenMic(true);
      Future<void> feed(int amplitude, int count) async {
        for (var i = 0; i < count; i++) {
          bridge.mic.add(pcmChunk(amplitude));
          await pumpEventQueue();
        }
      }

      await feed(5000, 6);
      await feed(50, 2);
      expect(likely, isEmpty, reason: '才停了 0.2 秒');
      await feed(50, 1);
      expect(likely, hasLength(1));
      expect(likely.single, startsWith('晚上'));
      await feed(5000, 6);
      await feed(50, 10);
      expect(likely, hasLength(2), reason: '接着说了新的，再想一次');
      expect(likely.last, '晚上吃火锅');
      expect(heard, ['晚上吃火锅。']);
    });

    test('误触（按得太短）不发请求', () async {
      await voice.pushStart();
      bridge.mic.add(pcmChunk(4000));
      await voice.pushEnd();
      expect(heard, isEmpty);
      expect(errors, isEmpty);
    });

    test('麦克风打不开时提示，不进入录音状态', () async {
      bridge.micAvailable = false;
      await voice.pushStart();
      expect(voice.state, VoiceInputState.off);
      expect(errors.single, contains('麦克风'));
    });

    test('开放麦：自动断句；她外放说话时不听', () async {
      await voice.setOpenMic(true);
      expect(voice.state, VoiceInputState.listening);

      canListen = false;
      for (var i = 0; i < 15; i++) {
        bridge.mic.add(pcmChunk(5000));
      }
      await pumpEventQueue();
      expect(heard, isEmpty, reason: '她自己的声音不算你在说话');

      canListen = true;
      for (final amplitude in [
        ...List.filled(4, 50),
        ...List.filled(10, 5000),
        ...List.filled(10, 50)
      ]) {
        bridge.mic.add(pcmChunk(amplitude));
      }
      await pumpEventQueue();
      expect(interruptions, 1);
      expect(heard, ['晚上吃什么']);
      expect(voice.state, VoiceInputState.listening);

      await voice.setOpenMic(false);
      expect(voice.state, VoiceInputState.off);
    });

    /// 喂一段开放麦音频：先安静，再说 [speechMs]，再安静到断句（每块 100 毫秒）。
    Future<void> say(int speechMs, {void Function(int elapsedMs)? during}) async {
      for (var i = 0; i < 4; i++) {
        bridge.mic.add(pcmChunk(50));
      }
      for (var ms = 100; ms <= speechMs; ms += 100) {
        bridge.mic.add(pcmChunk(5000));
        await pumpEventQueue();
        during?.call(ms);
      }
      for (var i = 0; i < 10; i++) {
        bridge.mic.add(pcmChunk(50));
      }
      await pumpEventQueue();
    }

    test('开放麦：她说话时随口应一声不打断她，也不当成消息发出去', () async {
      await voice.setOpenMic(true);
      herTurn = true;
      asrText = '嗯嗯，好的。';
      await say(1500);
      expect(interruptions, 0, reason: '没说满两秒不打断');
      expect(heard, isEmpty, reason: '只是应声：发出去她会停下来回你一声');
      expect(voice.state, VoiceInputState.listening);

      // 她说完了也不补发应声
      herTurn = false;
      bridge.mic.add(pcmChunk(50));
      await pumpEventQueue();
      expect(heard, isEmpty);
    });

    test('开放麦：她说话时你说的短句不打断她，等她说完再发，不丢', () async {
      await voice.setOpenMic(true);
      herTurn = true;
      await say(1500);
      expect(interruptions, 0, reason: '没说满两秒不打断');
      expect(heard, isEmpty, reason: '她还在说，先不发');

      herTurn = false; // 她说完了
      bridge.mic.add(pcmChunk(50));
      await pumpEventQueue();
      expect(heard, ['晚上吃什么']);
    });

    test('开放麦：识别还没出结果时接着说的下一句不丢，按先后发出', () async {
      final gates = <Completer<String>>[];
      final texts = ['第一句', '第二句'];
      voice = VoiceInput(
        bridge: bridge,
        recognizer: () => _GatedRecognizer(gates),
        onText: (text) async => heard.add(text),
        onError: errors.add,
        isSpeaking: () => false,
        isBusy: () => false,
      );
      await voice.setOpenMic(true);
      await say(800);
      expect(voice.state, VoiceInputState.transcribing);
      await say(800);
      expect(gates, hasLength(2), reason: '第二句照样录、照样送去识别');
      // 第二句先出结果，也要等第一句
      gates[1].complete(texts[1]);
      await pumpEventQueue();
      expect(heard, isEmpty);
      gates[0].complete(texts[0]);
      await pumpEventQueue();
      expect(heard, texts);
      expect(voice.state, VoiceInputState.listening);
    });

    test('开放麦：她在准备回复（还没出声）时你开口不立刻打断，识别出内容后照常发出', () async {
      await voice.setOpenMic(true);
      herBusy = true;
      await say(800);
      expect(interruptions, 0, reason: '先听清你说什么');
      expect(heard, ['晚上吃什么'], reason: '有内容就发（发出去会顶掉那条还没念的回复）');

      asrText = '嗯。';
      await say(600);
      expect(heard, ['晚上吃什么'], reason: '只是应声，不顶掉她的回复');
    });

    test('开放麦：流式识别判定说完时立刻收尾，不等本地 0.9 秒断句', () async {
      final streaming = _EndpointRecognizer();
      voice = VoiceInput(
        bridge: bridge,
        recognizer: () => streaming,
        onText: (text) async => heard.add(text),
        isSpeaking: () => false,
        isBusy: () => false,
      );
      await voice.setOpenMic(true);
      for (var i = 0; i < 4; i++) {
        bridge.mic.add(pcmChunk(50));
      }
      for (var i = 0; i < 8; i++) {
        bridge.mic.add(pcmChunk(5000));
      }
      await pumpEventQueue();
      // 服务端说“说完了”，但你还在说：接着录
      streaming.endpoint();
      await pumpEventQueue();
      expect(streaming.finished, 0);
      for (var i = 0; i < 3; i++) {
        bridge.mic.add(pcmChunk(50));
      }
      await pumpEventQueue();
      streaming.endpoint();
      await pumpEventQueue();
      expect(streaming.finished, 1, reason: '安静了 300 毫秒，服务端也判定说完：收尾');
      expect(heard, ['流式结果']);
      expect(streaming.audioChunks, greaterThanOrEqualTo(11),
          reason: '开口前留的一小段也送进去了');
    });

    test('开放麦：流式识别时很短的一句（“等一下”）也交给识别服务判断，不在本地丢掉', () async {
      final streaming = _EndpointRecognizer();
      voice = VoiceInput(
        bridge: bridge,
        recognizer: () => streaming,
        onText: (text) async => heard.add(text),
        isSpeaking: () => false,
        isBusy: () => true,
      );
      await voice.setOpenMic(true);
      await say(300);
      expect(streaming.finished, 1);
      expect(heard, ['流式结果']);
    });

    test('开放麦：整段上传识别（MiMo）时，太短的声音仍当杂音丢掉，不白花一次请求', () async {
      await voice.setOpenMic(true);
      await say(300);
      expect(heard, isEmpty);
      expect(errors, isEmpty);
    });

    test('识别：豆包出错时这句话交给 MiMo 再识别一次', () async {
      final fallbackLog = <Object>[];
      final recognizer = FallbackRecognizer(
        _FailingRecognizer(),
        BatchRecognizer(AsrService(
            apiKey: () => 'key',
            clientFactory: () async => MockClient((request) async =>
                http.Response.bytes(
                    utf8.encode(jsonEncode({
                      'choices': [
                        {
                          'message': {'content': '退回来的结果'}
                        }
                      ]
                    })),
                    200)))),
        onFallback: fallbackLog.add,
      );
      final session = recognizer.start()..addAudio(pcmChunk(4000));
      expect(await session.finish(), '退回来的结果');
      expect(fallbackLog, hasLength(1));
      expect(recognizer.streaming, isTrue, reason: '偶尔失败一次还用豆包');
      for (var i = 0; i < 2; i++) {
        await (recognizer.start()..addAudio(pcmChunk(4000))).finish();
      }
      expect(recognizer.streaming, isFalse, reason: '连续失败三次，后面直接用 MiMo');
    });

    test('应声的判断', () {
      for (final text in ['嗯', '嗯嗯。', '好的', '哈哈哈', '对对', '哦，', '知道了']) {
        expect(isBackchannel(text), isTrue, reason: text);
      }
      for (final text in ['等一下', '好的我马上来', '你说什么', '不对', '晚上吃什么']) {
        expect(isBackchannel(text), isFalse, reason: text);
      }
    });

    test('开放麦：她说话时你连续说满两秒才打断她，这句话照常发出', () async {
      await voice.setOpenMic(true);
      herTurn = true;
      final interruptedAt = <int>[];
      await say(3000, during: (ms) {
        if (interruptions == 1 && interruptedAt.isEmpty) {
          interruptedAt.add(ms);
          herTurn = false; // 被打断后她停下来了
        }
      });
      expect(interruptedAt, [2000]);
      expect(interruptions, 1, reason: '只打断一次');
      expect(heard, ['晚上吃什么']);
    });

    test('开放麦：你开口时她刚好说完，这句话不丢', () async {
      await voice.setOpenMic(true);
      herTurn = true;
      await say(1200, during: (ms) {
        if (ms == 500) herTurn = false; // 她自己说完了
      });
      expect(heard, ['晚上吃什么']);
      expect(interruptions, 1, reason: '她不在说话时，你一开口就算数');
    });

    test('开放麦：她没在说话时，短短一句也照常识别', () async {
      await voice.setOpenMic(true);
      await say(800);
      expect(interruptions, 1);
      expect(heard, ['晚上吃什么']);
    });

    group('按识别出的字决定打不打断（B8）、游戏里要不要喊名字（B9）', () {
      late _PartialRecognizer streaming;
      late bool nameRequired;
      late List<String> overheard;

      setUp(() {
        nameRequired = false;
        overheard = [];
        streaming = _PartialRecognizer();
        voice = VoiceInput(
          bridge: bridge,
          recognizer: () => streaming,
          onText: (text) async => heard.add(text),
          onSpeechStart: () => interruptions++,
          isSpeaking: () => herTurn,
          isBusy: () => herTurn || herBusy,
          nameRequired: () => nameRequired,
          callsHer: (text) => text.contains('夏柠') || text.contains('夏宁'),
          onOverheard: overheard.add,
        );
      });

      /// 安静 [ms] 毫秒（开放麦一直开着，麦克风时间照走）
      Future<void> quiet(int ms) async {
        for (var i = 0; i < ms ~/ 100; i++) {
          bridge.mic.add(pcmChunk(50));
        }
        await pumpEventQueue();
      }

      test('她说话时你开口：一听出不是应声就打断她（不用等两秒），这句照常发出', () async {
        await voice.setOpenMic(true);
        herTurn = true;
        streaming.script(['嗯', '等一下', '等一下我跟你说'], '等一下我跟你说');
        final interruptedAt = <int>[];
        await say(2500, during: (ms) {
          if (interruptions == 1 && interruptedAt.isEmpty) {
            interruptedAt.add(ms);
            herTurn = false;
          }
        });
        expect(interruptedAt.single, lessThanOrEqualTo(1000));
        expect(heard, ['等一下我跟你说']);
      });

      test('说了两秒多还只是“嗯嗯好的”：不打断，也不发', () async {
        await voice.setOpenMic(true);
        herTurn = true;
        streaming.script(['嗯', '嗯嗯', '嗯嗯好的'], '嗯嗯好的');
        await say(2600);
        expect(interruptions, 0);
        expect(heard, isEmpty);
      });

      test('游戏陪伴：她闲着、你也没叫她，当作在跟队友说，不发', () async {
        nameRequired = true;
        await voice.setOpenMic(true);
        streaming.script(['这把', '这把我们打野'], '这把我们打野');
        await say(1200);
        expect(heard, isEmpty);
        expect(overheard, ['这把我们打野']);
        expect(voice.recentOverheard, '这把我们打野');
      });

      test('游戏陪伴：喊了她的名字（识别成同音字也算）就发', () async {
        nameRequired = true;
        await voice.setOpenMic(true);
        streaming.script(['夏宁', '夏宁你看这个'], '夏宁你看这个');
        await say(1200);
        expect(heard, ['夏宁你看这个']);
      });

      test('游戏陪伴：她刚说完 12 秒以内接着说算在跟她说，过了就要喊名字', () async {
        nameRequired = true;
        await voice.setOpenMic(true);
        herTurn = true;
        await quiet(500);
        herTurn = false; // 她说完了
        await quiet(3000);
        streaming.script(['那我们', '那我们晚上吃火锅'], '那我们晚上吃火锅');
        await say(1200);
        expect(heard, ['那我们晚上吃火锅']);

        await quiet(13000);
        streaming.script(['快', '快去推塔'], '快去推塔');
        await say(1200);
        expect(heard, ['那我们晚上吃火锅'], reason: '隔太久了，又没叫她');
      });

      test('游戏陪伴：她说话时你跟队友说话不打断她；喊了她才打断', () async {
        nameRequired = true;
        await voice.setOpenMic(true);
        herTurn = true;
        streaming.script(['左边', '左边有人快撤'], '左边有人快撤');
        await say(3000);
        expect(interruptions, 0, reason: '不按时长打断：可能在跟队友说');
        expect(heard, isEmpty);

        streaming.script(['夏柠', '夏柠别说了先'], '夏柠别说了先');
        await say(1500, during: (_) {
          if (interruptions == 1) herTurn = false;
        });
        expect(interruptions, 1);
        expect(heard, ['夏柠别说了先']);
      });

      test('按键说话总算在跟她说', () async {
        nameRequired = true;
        streaming.script(['这把'], '这把我们打野');
        await voice.pushStart();
        for (var i = 0; i < 8; i++) {
          bridge.mic.add(pcmChunk(4000));
        }
        await voice.pushEnd();
        expect(heard, ['这把我们打野']);
      });
    });
  });
}

/// 模拟流式识别：边收音频边出字（每收到 3 块出下一个 partial），收尾时给最终结果。
class _PartialRecognizer implements SpeechRecognizer {
  List<String> _partials = const [];
  String _result = '';

  void script(List<String> partials, String result) {
    _partials = partials;
    _result = result;
  }

  @override
  String get id => 'partial';
  @override
  bool get available => true;
  @override
  bool get streaming => true;
  @override
  Future<void> warmUp() async {}
  @override
  RecognitionSession start(
      {void Function(String text)? onPartial, void Function()? onEndpoint}) {
    final partials = _partials, result = _result;
    var chunks = 0;
    return _FakeSession(() async => result, onAudio: () {
      chunks++;
      if (chunks % 3 == 0 && chunks ~/ 3 <= partials.length) {
        onPartial?.call(partials[chunks ~/ 3 - 1]);
      }
    });
  }
}

/// 每句话的结果由测试手动放行。
class _GatedRecognizer implements SpeechRecognizer {
  _GatedRecognizer(this.gates);
  final List<Completer<String>> gates;
  @override
  String get id => 'gated';
  @override
  bool get available => true;
  @override
  bool get streaming => false;
  @override
  Future<void> warmUp() async {}
  @override
  RecognitionSession start(
      {void Function(String text)? onPartial, void Function()? onEndpoint}) {
    final gate = Completer<String>();
    gates.add(gate);
    return _FakeSession(() => gate.future);
  }
}

/// 模拟流式识别：测试里调用 [endpoint] 表示服务端判定说完。
class _EndpointRecognizer implements SpeechRecognizer {
  void Function()? _onEndpoint;
  int finished = 0;
  int audioChunks = 0;
  void endpoint() => _onEndpoint?.call();
  @override
  String get id => 'stream';
  @override
  bool get available => true;
  @override
  bool get streaming => true;
  @override
  Future<void> warmUp() async {}
  @override
  RecognitionSession start(
      {void Function(String text)? onPartial, void Function()? onEndpoint}) {
    _onEndpoint = onEndpoint;
    return _FakeSession(() async {
      finished++;
      return '流式结果';
    }, onAudio: () => audioChunks++);
  }
}

class _FailingRecognizer implements SpeechRecognizer {
  @override
  String get id => 'failing';
  @override
  bool get available => true;
  @override
  bool get streaming => true;
  @override
  Future<void> warmUp() async {}
  @override
  RecognitionSession start(
          {void Function(String text)? onPartial,
          void Function()? onEndpoint}) =>
      _FakeSession(() async => throw const AsrException('未开通'));
}

class _FakeSession implements RecognitionSession {
  _FakeSession(this._result, {this.onAudio});
  final Future<String> Function() _result;
  final void Function()? onAudio;
  @override
  void addAudio(Uint8List pcm) => onAudio?.call();
  @override
  Future<String> finish() => _result();
  @override
  void cancel() {}
}
