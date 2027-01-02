import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:ai_girlfriend/domain/companion/voice_trouble.dart';
import 'package:ai_girlfriend/presentation/widgets/mic_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

class _Session implements RecognitionSession {
  _Session(this.owner);
  final _Recognizer owner;
  @override
  void addAudio(chunk) {}
  @override
  Future<String> finish() async {
    owner.finished++;
    return '你好呀';
  }

  @override
  void cancel() => owner.cancelled++;
}

class _Recognizer implements SpeechRecognizer {
  int finished = 0, cancelled = 0;
  @override
  String get id => 'fake';
  @override
  bool get available => true;
  @override
  bool get streaming => true;
  @override
  RecognitionSession start(
          {void Function(String text)? onPartial,
          void Function()? onEndpoint}) =>
      _Session(this);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeBridge bridge;
  late _Recognizer recognizer;
  late List<String> sent, errors, log;
  late List<VoiceProblem> problems;
  late VoiceInput voice;

  setUp(() {
    bridge = FakeBridge();
    recognizer = _Recognizer();
    sent = [];
    errors = [];
    log = [];
    problems = [];
    voice = VoiceInput(
      bridge: bridge,
      recognizer: () => recognizer,
      onText: (text) async => sent.add(text),
      onError: errors.add,
      onProblem: problems.add,
      onLog: log.add,
    );
  });

  Future<void> say(int amplitude, {int chunks = 10}) async {
    await voice.pushStart();
    for (var i = 0; i < chunks; i++) {
      bridge.mic.add(pcmChunk(amplitude));
    }
    await voice.pushEnd();
    await pumpEventQueue();
  }

  test('麦克风没声音：不等识别，当场报出来', () async {
    await say(2);
    expect(problems, [VoiceProblem.silent]);
    expect(errors.single, contains('没有收到麦克风的声音'));
    expect(recognizer.finished, 0);
    expect(recognizer.cancelled, 1);
    expect(sent, isEmpty);
    expect(voice.state, VoiceInputState.off);
  });

  test('正常说话照常发；日志里只有字数', () async {
    await say(3000);
    expect(sent, ['你好呀']);
    expect(problems, isEmpty);
    expect(log.join('\n'), isNot(contains('你好呀')));
    expect(log.last, contains('识别出 3 个字'));
  });

  test('只是误碰一下、没声音：不提醒', () async {
    await say(2, chunks: 4);
    expect(problems, isEmpty);
  });

  test('换麦克风：开着的当场换过去', () async {
    await voice.setDevice('a');
    expect(bridge.micsOpened, isEmpty);
    await voice.setOpenMic(true);
    await voice.setDevice('b');
    expect(bridge.micsOpened, ['a', 'b']);
    expect(bridge.micStops, 1);
  });

  test('试音量：声音不当成在说话，停下就关麦克风', () async {
    final levels = <double>[];
    expect(await voice.startTest(levels.add), isTrue);
    bridge.mic.add(pcmChunk(800));
    expect(levels.single, closeTo(800, 1));
    expect(voice.state, VoiceInputState.off);
    await voice.stopTest();
    expect(bridge.micStops, 1);
    // 开放麦开着时试完不关
    await voice.setOpenMic(true);
    await voice.startTest(levels.add);
    await voice.stopTest();
    expect(bridge.micStops, 1);
  });

  test('她说的话：第二遍换成办法，第三遍不念；隔久了、听到了从头算', () {
    var now = DateTime(2027, 1, 1, 10);
    final trouble = VoiceTrouble(() => now);
    String? say() => trouble.line(VoiceProblem.silent, 'preset_02');
    expect(say(), contains('一点声音都没有'));
    expect(say(), contains('设置'));
    expect(say(), isNull);
    now = now.add(const Duration(minutes: 6));
    expect(say(), contains('一点声音都没有'));
    trouble.solved();
    expect(say(), contains('一点声音都没有'));
    expect(trouble.line(VoiceProblem.failed, '别的角色'), contains('再说一遍'));
    expect(trouble.line(VoiceProblem.silent, '别的角色'), isNotNull);
  });

  test('选的麦克风存得下来', () async {
    final storage = MemoryStorage();
    await const CompanionSettings(micDevice: 'x').save(storage);
    expect(CompanionSettings.load(storage).micDevice, 'x');
  });

  group('设置里的麦克风', () {
    const array = MicDevice(id: 'array', name: '笔记本麦克风');
    const headset =
        MicDevice(id: 'headset', name: '无线耳机', isDefault: true, muted: true);

    Future<List<String>> mount(WidgetTester tester, String selected) async {
      bridge.mics = const [headset, array];
      final picked = <String>[];
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: MicTile(
                  bridge: bridge,
                  voice: voice,
                  selected: selected,
                  onSelected: picked.add))));
      await tester.pump();
      return picked;
    }

    testWidgets('列出设备，写明默认是哪个', (tester) async {
      final picked = await mount(tester, '');
      expect(find.text('系统默认（无线耳机）'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mic-device')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('笔记本麦克风').last);
      await tester.pumpAndSettle();
      expect(picked, ['array']);
    });

    testWidgets('选的设备拔掉了：说明白，不报错', (tester) async {
      await mount(tester, 'gone');
      expect(find.textContaining('所选设备未连接'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('测试：没声音时看是不是系统里静音了，有声音就是正常', (tester) async {
      await mount(tester, '');
      await tester.tap(find.byKey(const ValueKey('mic-test')));
      await tester.pump();
      expect(find.text('请对着麦克风说一句话'), findsOneWidget);
      bridge.mic.add(pcmChunk(1));
      await tester.pump(const Duration(seconds: 4));
      expect(find.textContaining('静音状态'), findsOneWidget);
      bridge.mic.add(pcmChunk(2000));
      await tester.pump();
      expect(find.text('收音正常'), findsOneWidget);
      await tester.pump(const Duration(seconds: 15));
      await tester.pump();
      expect(find.text('测试'), findsOneWidget);
      expect(bridge.micStops, 1);
    });

    testWidgets('测到一半离开页面：麦克风跟着关', (tester) async {
      await mount(tester, '');
      await tester.tap(find.byKey(const ValueKey('mic-test')));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(bridge.micStops, 1);
    });
  });
}
