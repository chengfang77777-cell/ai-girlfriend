import 'dart:async';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/speech_engine.dart';
import 'package:ai_girlfriend/data/spoken_text.dart';
import 'package:ai_girlfriend/data/tts_service.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

class FakeSession implements SpeechSession {
  FakeSession({this.failure, this.gate});

  /// 不为空时，等它完成才算出了第一块声音（或者报错）
  final Future<void>? gate;

  /// 不为空时这次合成在出第一块音频之前失败。
  final Object? failure;
  final texts = <String>[];
  bool finished = false;
  bool cancelled = false;
  final _audio = StreamController<List<int>>();

  @override
  Stream<List<int>> get audio => _audio.stream;

  @override
  Future<void> get ready async {
    await gate;
    final error = failure;
    if (error != null) throw error;
  }

  @override
  void addText(String text) => texts.add(text);

  @override
  void finish() {
    finished = true;
    if (failure == null && !_audio.isClosed) {
      _audio
        ..add([1, 2, 3])
        ..close();
    }
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
    // 没人在听的流，close() 返回的 Future 不会完成：不等它
    if (!_audio.isClosed) unawaited(_audio.close());
  }
}

class FakeEngine implements SpeechEngine {
  FakeEngine(this.id,
      {this.failures = 0,
      this.tag = '',
      this.cached = 'v1',
      this.reason = '连不上语音服务，请检查网络',
      this.retrySame = true,
      this.gate});

  final bool retrySame;
  final Future<void>? gate;

  /// 失败时的原因
  final String reason;

  @override
  final String id;

  /// 前几次合成失败
  int failures;
  final String tag;
  final String? cached;
  final sessions = <FakeSession>[];
  int ensured = 0;

  @override
  bool available = true;
  @override
  Future<void> warmUp() async {}
  @override
  String? cachedVoice(Character character) => cached;
  @override
  Future<String> ensureVoice(Character character) async {
    ensured++;
    return 'designed';
  }

  @override
  Future<Uint8List?> regenerateVoice(Character character) async => null;
  @override
  String get fallbackVoiceId => 'stock';
  @override
  String emotionTag(String? emotion) => emotion == 'sad' ? tag : '';
  @override
  String get audioFormat => 'pcm';
  @override
  int get audioSampleRate => 24000;

  final voices = <String>[];

  @override
  Future<SpeechSession> start(
      {required Character character, required String voice}) async {
    voices.add(voice);
    final session = FakeSession(
        gate: gate,
        failure: failures-- > 0
            ? SpeechException(reason, retrySame: retrySame)
            : null);
    sessions.add(session);
    return session;
  }
}

void main() {
  late List<String> errors;
  late int played;

  VoiceNotifier notifierFor(FakeEngine engine, {List<FakeEngine>? others}) {
    errors = [];
    played = 0;
    final notifier = VoiceNotifier(TtsService(), engine)
      ..onTtsError = errors.add
      ..streamSender = (audio, {format = 'mp3', sampleRate = 24000}) async {
        await audio.drain<void>();
        played++;
      }
      ..fallbackEngines = () => [engine, ...?others];
    addTearDown(notifier.dispose);
    return notifier;
  }

  test('合成失败一次：重新连接再试，整句从头送一遍，不报错', () async {
    final engine = FakeEngine('qwen', failures: 1, tag: '[sad]');
    final notifier = notifierFor(engine);
    final feed = notifier.beginSpeech(testCharacter, emotion: 'sad')!
      ..add('今天')
      ..add('有点累。')
      ..finish();
    await feed.done;
    expect(engine.sessions, hasLength(2));
    expect(engine.sessions.first.cancelled, isTrue);
    expect(engine.sessions.last.texts.join(), '[sad]今天有点累。');
    expect(engine.sessions.last.finished, isTrue);
    expect(played, 1);
    expect(errors, isEmpty);
    expect(notifier.state, isFalse);
  });

  test('同一个语音两次都失败：换另一个填了密钥的语音，只用现成音色', () async {
    final engine = FakeEngine('qwen', failures: 2, tag: '[sad]');
    final other = FakeEngine('doubao', cached: null);
    final unavailable = FakeEngine('mimo')..available = false;
    final notifier = notifierFor(engine, others: [unavailable, other]);
    final feed = notifier.beginSpeech(testCharacter, emotion: 'sad')!
      ..add('在呢。')
      ..finish();
    await feed.done;
    expect(engine.sessions, hasLength(2));
    expect(unavailable.sessions, isEmpty);
    expect(other.sessions, hasLength(1));
    // 换了引擎，情感标签按那个引擎的写法；不在这时候新建专属音色
    expect(other.sessions.single.texts.join(), '在呢。');
    expect(other.ensured, 0);
    expect(other.voices, ['stock']);
    expect(played, 1);
    expect(errors, isEmpty);
  });

  test('都失败才提示一次', () async {
    final engine = FakeEngine('qwen', failures: 5);
    final notifier = notifierFor(engine);
    final feed = notifier.beginSpeech(testCharacter)!
      ..add('在呢。')
      ..finish();
    await feed.done;
    expect(engine.sessions, hasLength(2));
    expect(played, 0);
    expect(errors, ['连不上语音服务，请检查网络']);
    expect(notifier.state, isFalse);
  });

  test('选中的和顶上的都失败：提示说选中的那个为什么不行', () async {
    final engine = FakeEngine('qwen', failures: 5, reason: '免费额度用完了');
    final other = FakeEngine('doubao', failures: 5, reason: '豆包密钥无效');
    final notifier = notifierFor(engine, others: [other]);
    final feed = notifier.beginSpeech(testCharacter)!
      ..add('在呢。')
      ..finish();
    await feed.done;
    expect(other.sessions, hasLength(1));
    expect(errors, ['免费额度用完了']);
  });

  test('它就是不照着念：不再重连同一个，直接换别的语音', () async {
    final engine = FakeEngine('qwen', failures: 5, retrySame: false);
    final other = FakeEngine('doubao');
    final feed = notifierFor(engine, others: [other]).beginSpeech(testCharacter)!
      ..add('在呢。')
      ..finish();
    await feed.done;
    expect(engine.sessions, hasLength(1));
    expect(other.sessions.single.texts.join(), '在呢。');
    expect(played, 1);
    expect(errors, isEmpty);
  });

  group('迟迟不出声', () {
    const patience = Duration(milliseconds: 60);

    test('备用的从头开始念，先出声用它，原来的停掉；后面的话两边都送到', () async {
      final engine = FakeEngine('qwen', gate: Completer<void>().future);
      final ready = Completer<void>();
      final other = FakeEngine('doubao', gate: ready.future);
      final used = <String>[];
      final notifier = notifierFor(engine, others: [other])
        ..patienceOf = ((_) => patience)
        ..onEngineUsed = (id, chars, error) => used.add('$id $chars $error');
      final feed = notifier.beginSpeech(testCharacter)!;
      await Future<void>.delayed(patience * 2);
      expect(other.sessions, isEmpty, reason: '话还没写出来，不算语音慢');
      feed.add('今天有点累。');
      await Future<void>.delayed(patience * 2);
      expect(other.sessions, hasLength(1));
      feed
        ..add('早点睡。')
        ..finish();
      ready.complete();
      await feed.done;
      expect(engine.sessions.single.cancelled, isTrue);
      expect(other.sessions.single.texts.join(), '今天有点累。早点睡。');
      expect(played, 1);
      expect(errors, isEmpty);
      expect(used, ['qwen 10 null', 'doubao 10 null']);
    });

    test('正常出声的不叫备用；备用的先出错就接着等原来的', () async {
      final quick = FakeEngine('qwen'), idle = FakeEngine('doubao');
      final first = (notifierFor(quick, others: [idle])
            ..patienceOf = ((_) => patience))
          .beginSpeech(testCharacter)!
        ..add('在呢。')
        ..finish();
      await first.done;
      await Future<void>.delayed(patience * 2);
      expect(idle.sessions, isEmpty);

      final ready = Completer<void>();
      final slow = FakeEngine('qwen', gate: ready.future);
      final broken = FakeEngine('doubao', failures: 1);
      final second = (notifierFor(slow, others: [broken])
            ..patienceOf = ((_) => patience))
          .beginSpeech(testCharacter)!
        ..add('在呢。')
        ..finish();
      await Future<void>.delayed(patience * 2);
      expect(broken.sessions, hasLength(1));
      ready.complete();
      await second.done;
      expect(slow.sessions.single.cancelled, isFalse);
      expect(played, 1);
      expect(errors, isEmpty);
    });

    test('音色还没做好的头一句不抢；两边都在念时被打断，全都停掉', () async {
      final fresh = FakeEngine('qwen',
          cached: null,
          gate: Future<void>.delayed(patience * 3));
      final idle = FakeEngine('doubao');
      final first = (notifierFor(fresh, others: [idle])
            ..patienceOf = ((_) => patience))
          .beginSpeech(testCharacter)!
        ..add('在呢。')
        ..finish();
      await first.done;
      expect(idle.sessions, isEmpty);

      final never = Completer<void>().future;
      final one = FakeEngine('qwen', gate: never);
      final two = FakeEngine('doubao', gate: never);
      final notifier = notifierFor(one, others: [two])
        ..patienceOf = ((_) => patience);
      notifier.beginSpeech(testCharacter)!
        ..add('在呢。')
        ..finish();
      await Future<void>.delayed(patience * 2);
      notifier.stop();
      expect(one.sessions.single.cancelled, isTrue);
      expect(two.sessions.single.cancelled, isTrue);
      expect(played, 0);
    });
  });

  test('重试途中被新的一句顶掉：不再接着试，也不报错', () async {
    final engine = FakeEngine('qwen', failures: 1);
    final notifier = notifierFor(engine);
    final feed = notifier.beginSpeech(testCharacter)!
      ..add('第一句。')
      ..finish();
    await pumpEventQueue();
    notifier.stop();
    await feed.done;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(engine.sessions, hasLength(1));
    expect(errors, isEmpty);
  });

  group('括号没闭合', () {
    test('漏了右括号时，后面的话照常念', () {
      final text = SpokenTextFilter.clean(
          '好啦（笑了笑，今天其实过得还行，下午去图书馆坐了一会儿，回来的路上买了个烤红薯，分你一半。');
      expect(text, startsWith('好啦'));
      expect(text, contains('分你一半。'));
    });

    test('正常的括号动作照样去掉', () {
      expect(SpokenTextFilter.clean('好啦（笑了笑）早点睡。'), '好啦早点睡。');
    });
  });
}
