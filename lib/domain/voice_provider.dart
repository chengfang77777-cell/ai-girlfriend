import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants.dart';
import '../data/api_keys.dart';
import '../data/doubao_tts.dart';
import '../data/qwen_tts.dart';
import '../data/tts_service.dart';
import '../data/voice_log.dart';
import '../models/character.dart';
import 'character_provider.dart';

/// Callback signature for sending audio bytes to the VRM viewer's lip-sync engine.
/// Implemented by home_page.dart (which owns the WebViewController).
typedef LipSyncAudioSender = Future<void> Function(Uint8List wavBytes);

/// 把一条边合成边到达的音频流交给形象播放，播放结束时完成。
/// [format] 是 'mp3' 或 'pcm'（16 位小端单声道，采样率 [sampleRate]）。
typedef StreamAudioSender = Future<void> Function(Stream<List<int>> audio,
    {String format, int sampleRate});

final ttsServiceProvider = Provider<TtsService>((ref) => TtsService());

/// 千问语音（阿里云百炼）。
final qwenTtsProvider = Provider<QwenTts>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final tts = QwenTts(
    storage: storage,
    apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'dashscope'),
  )..onRefined = (characterId, iteration) => VoiceLog.write(
      '[音色] 千问：$characterId 第 $iteration 次生成好了，已换上');
  ref.onDispose(tts.dispose);
  return tts;
});

/// 豆包语音（火山引擎）。
final doubaoTtsProvider = Provider<DoubaoTts>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final tts = DoubaoTts(
    storage: storage,
    apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'doubao_speech'),
  );
  ref.onDispose(tts.dispose);
  return tts;
});

/// 可选的语音模型。
class TtsEngines {
  TtsEngines._();
  static const qwen = 'qwen';
  static const doubao = 'doubao';
  static const mimo = 'mimo';
  static const all = [qwen, doubao, mimo];

  static const names = {
    qwen: '千问语音 Qwen-Audio-TTS',
    doubao: '豆包语音合成 2.0',
    mimo: '小米 MiMo 语音',
  };

  static const descriptions = {
    qwen: '边写边读、出声快；按人设生成专属音色',
    doubao: '按句合成；用音色设计生成专属音色（需要音色槽位）',
    mimo: '整句写完再读，出声较慢',
  };

  /// 密钥归属的平台
  static const vendors = {
    qwen: 'dashscope',
    doubao: 'doubao_speech',
    mimo: 'mimo',
  };
}

/// 当前选择的语音模型。没选过时：填了百炼密钥就用千问，否则用 MiMo（和以前一样）。
final ttsEngineIdProvider = StateProvider<String>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final saved = storage.getSetting<String>(AppConstants.ttsEngineKey);
  if (TtsEngines.all.contains(saved)) return saved!;
  return ApiKeys(storage).has('dashscope') ? TtsEngines.qwen : TtsEngines.mimo;
});

/// 当前选择的流式语音引擎；选的是 MiMo 时为 null。
final speechEngineProvider = Provider<SpeechEngine?>((ref) {
  return switch (ref.watch(ttsEngineIdProvider)) {
    TtsEngines.qwen => ref.watch(qwenTtsProvider),
    TtsEngines.doubao => ref.watch(doubaoTtsProvider),
    _ => null,
  };
});

/// 一句正在说的话：文字可以一小段一小段地送进来（对话模型边写，这里边读）。
class SpeechFeed {
  SpeechFeed._(this._onCancel);

  final void Function() _onCancel;

  final _filter = SpokenTextFilter();
  final _raw = StringBuffer();
  final _pendingText = StringBuffer();
  static final _clauseBreak = RegExp(r'[，。！？!?…～；;、\n]$');

  /// 整理好、要念的文字，按送进来的先后。合成失败换一条连接重试时，从头再送一遍。
  final List<String> _pieces = [];

  /// 已经交给当前这次合成的段数
  int _sent = 0;
  final _done = Completer<void>();
  SpeechSession? _session;

  /// 当前这次合成用的语音引擎的情感标签写法
  String Function(String? emotion)? _tagOf;
  String? _emotion;
  bool _finished = false;
  bool _cancelled = false;

  /// 这句话的情绪（要在送入第一段文字之前设置）。
  set emotion(String? value) => _emotion = value;

  /// 到目前为止送进来的原文。
  String get text => _raw.toString();

  /// 这句话播完（或失败、被打断）时完成。
  Future<void> get done => _done.future;

  void _commitPending() {
    if (_pendingText.isEmpty) return;
    var chunk = _pendingText.toString();
    _pendingText.clear();
    if (_pieces.isEmpty) chunk = chunk.trimLeft();
    if (chunk.isEmpty) return;
    _pieces.add(chunk);
    _flush();
  }

  void add(String delta) {
    if (_finished || _cancelled || delta.isEmpty) return;
    _raw.write(delta);
    var text = _filter.feed(delta);
    if (_pieces.isEmpty && _pendingText.isEmpty) text = text.trimLeft();
    if (text.isEmpty) return;
    _pendingText.write(text);
    // 攒满一个短句或超过 10 个字再送给流式合成，避免单字微帧导致服务端断续切句。
    if (_pendingText.length >= 10 || _clauseBreak.hasMatch(text)) {
      _commitPending();
    }
  }

  void finish() {
    if (_finished || _cancelled) return;
    _finished = true;
    _commitPending();
    _session?.finish();
  }

  void cancel() {
    if (_cancelled) return;
    _onCancel();
  }

  /// 把还没交出去的文字交给当前这次合成；第一段前面带上情感标签。
  void _flush() {
    final session = _session;
    if (session == null) return;
    while (_sent < _pieces.length) {
      final text = _pieces[_sent];
      session.addText(_sent == 0 ? '${_tagOf?.call(_emotion) ?? ''}$text' : text);
      _sent++;
    }
  }

  void _attach(SpeechSession session, String Function(String? emotion) tagOf) {
    _session = session;
    _tagOf = tagOf;
    _sent = 0;
    _flush();
    if (_finished) session.finish();
  }

  /// 这次合成失败了：下一次 [_attach] 从头再送。
  void _detach() {
    _session = null;
    _sent = 0;
  }

  void _abort() {
    _cancelled = true;
    _session?.cancel();
    _complete();
  }

  void _complete() {
    if (!_done.isCompleted) _done.complete();
  }
}
/// 她的声音正在播放时 [voiceStatusProvider] 的值。
const speakingStatus = '正在说话…';

final voiceStatusProvider = StateProvider<String?>((ref) => null);
final isPlayingProvider = StateProvider<bool>((ref) => false);

final autoPlayVoiceProvider = StateProvider<bool>((ref) {
  final storage = ref.watch(storageServiceProvider);
  return storage.autoPlayVoice;
});

class VoiceNotifier extends StateNotifier<bool> {
  final TtsService _tts;
  Future<void> Function()? stopPlayback;
  void Function(String? message)? onStatus;
  Future<void> Function()? _retry;
  Future<void> retry() async {
    await _retry?.call();
  }

  int _speechGeneration = 0;

  /// Set by home_page.dart to forward audio to the VRM viewer for lip-sync.
  /// Completes on playback end and propagates errors to the UI.
  LipSyncAudioSender? lipSyncSender;

  /// TTS 合成失败/异常时的回调（由 home_page 设置，用于向用户弹出提示）
  void Function(String message)? onTtsError;

  /// 当前的流式语音引擎（千问 / 豆包）；为 null 或没填密钥时走 MiMo。
  /// 在设置里换语音模型时由 provider 更新。
  SpeechEngine? engine;

  /// 由 home_page 设置：把流式音频交给形象播放。
  StreamAudioSender? streamSender;

  /// 当前语音合成失败时可以临时顶上的其他语音引擎（只用填了密钥的）。
  List<SpeechEngine> Function()? fallbackEngines;

  SpeechFeed? _feed;

  VoiceNotifier(this._tts, [this.engine]) : super(false);

  /// 现在能不能边写边读（选了流式语音模型、填了密钥，且播放器已接好）。
  bool get streamingAvailable =>
      (engine?.available ?? false) && streamSender != null;

  /// 提前把语音连接建好（用户开始打字、开始说话时调用）。
  void warmUp() => engine?.warmUp();

  /// 开始说一句话，返回可以陆续送入文字的 [SpeechFeed]；
  /// 不能流式时返回 null（调用方等整句写完后改用 [speak]）。
  SpeechFeed? beginSpeech(Character character, {String? emotion}) {
    final qwen = engine;
    final sender = streamSender;
    if (qwen == null || !qwen.available || sender == null) return null;
    final generation = ++_speechGeneration;
    _tts.stop();
    _feed?._abort();
    late final SpeechFeed feed;
    feed = SpeechFeed._(() {
      if (identical(_feed, feed)) {
        stop();
      } else {
        feed._abort();
      }
    })
      ..emotion = emotion;
    _feed = feed;
    _retry = () => speak(feed.text, character: character, emotion: emotion);
    state = true;
    onStatus?.call('正在生成语音…');
    unawaited(_runFeed(qwen, sender, feed, character, generation));
    return feed;
  }

  /// 合成并播放一句话。
  ///
  /// 合成失败时不让她哑着：同一个语音先重新连接再试一次，还不行就换另一个填了密钥的
  /// 语音，都失败才提示。只在还没出声时重来——已经念了半句再从头念会重复。
  Future<void> _runFeed(SpeechEngine primary, StreamAudioSender sender,
      SpeechFeed feed, Character character, int generation) async {
    final watch = Stopwatch()..start();
    final plan = <SpeechEngine>[
      primary,
      primary,
      for (final other in fallbackEngines?.call() ?? const <SpeechEngine>[])
        if (!identical(other, primary) && other.available) other,
    ];
    try {
      unawaited(primary.warmUp());
      await stopPlayback?.call();
      Object? failure;
      for (var attempt = 0; attempt < plan.length; attempt++) {
        if (generation != _speechGeneration) return;
        final engine = plan[attempt];
        final substitute = !identical(engine, primary);
        SpeechSession? session;
        var audible = false;
        try {
          String voice;
          if (substitute) {
            // 临时顶上的语音只用现成的音色，不在这时候去账号里新建专属音色
            voice = engine.cachedVoice(character) ?? engine.fallbackVoiceId;
          } else {
            if (engine.cachedVoice(character) == null) {
              onStatus?.call('第一次用这个声音，正在为她准备专属音色…');
            }
            try {
              voice = await engine.ensureVoice(character);
            } on SpeechException catch (error) {
              // 专属音色建不出来时先用系统音色顶上，别让她哑着
              debugPrint('Voice: designed voice unavailable: $error');
              voice = engine.fallbackVoiceId;
            }
          }
          if (generation != _speechGeneration) return;
          session = await engine.start(character: character, voice: voice);
          if (generation != _speechGeneration) return;
          feed._attach(session, engine.emotionTag);
          await session.ready;
          VoiceLog.write(
              '[语音] ${engine.id} 第一块音频 +${watch.elapsedMilliseconds}ms'
              '（从开始准备算，含等语言模型写出第一句）');
          if (generation != _speechGeneration) return;
          audible = true;
          onStatus?.call('正在准备播放…');
          await sender(session.audio,
              format: engine.audioFormat, sampleRate: engine.audioSampleRate);
          if (generation != _speechGeneration) return;
          VoiceLog.write('[语音] 播完 +${watch.elapsedMilliseconds}ms');
          state = false;
          return;
        } catch (error) {
          if (generation != _speechGeneration) return;
          feed._detach();
          // 整句话里没有可以念的字（比如只有括号动作）不算错误
          if (error is SpeechException && error.message == '没有可朗读的内容') {
            state = false;
            return;
          }
          failure = error;
          if (audible || attempt == plan.length - 1) break;
          final next = plan[attempt + 1];
          VoiceLog.write('[语音] ${engine.id} 出错（$error），'
              '${identical(next, engine) ? '重新连接再试一次' : '换成 ${next.id} 再试'}');
          onStatus?.call('语音没连上，正在重试…');
          await Future<void>.delayed(const Duration(milliseconds: 250));
        } finally {
          // 被新的一句顶掉，或者这次失败了：这条合成不再要了。
          // 不等它收尾（连接已经断了的话可能迟迟不返回），免得拖住下一次重试
          final stale = session;
          if (stale != null &&
              (generation != _speechGeneration ||
                  !identical(feed._session, stale))) {
            unawaited(stale.cancel().catchError((Object _) {}));
          }
        }
      }
      if (generation != _speechGeneration) return;
      state = false;
      final error = failure;
      if (error != null) {
        onTtsError?.call(error is SpeechException
            ? error.message
            : error is StateError
                ? error.message.toString()
                : '语音处理失败，请重试');
      }
    } catch (error) {
      if (generation != _speechGeneration) return;
      state = false;
      onTtsError?.call(
          error is StateError ? error.message.toString() : '语音处理失败，请重试');
    } finally {
      if (generation == _speechGeneration) onStatus?.call(null);
      if (identical(_feed, feed)) _feed = null;
      feed._complete();
    }
  }

  Future<void> speak(
    String text, {
    String? characterId,
    String? voice,
    String? voiceDescription,
    Character? character,
    String? emotion,
  }) async {
    // 选了流式语音模型并填了密钥：整句直接走流式合成
    if (character != null) {
      final feed = beginSpeech(character, emotion: emotion);
      if (feed != null) {
        feed
          ..add(text)
          ..finish();
        await feed.done;
        return;
      }
    }
    // Invalidate older requests before any asynchronous work.
    final generation = ++_speechGeneration;
    _feed?._abort();
    _feed = null;
    _tts.stop();
    _tts.onConnectionRetry = () {
      if (generation == _speechGeneration) onStatus?.call('语音连接较慢，正在重新连接…');
    };
    _retry = () => speak(text,
        characterId: characterId,
        voice: voice,
        voiceDescription: voiceDescription);
    state = true;
    onStatus?.call('正在生成语音…');
    try {
      await stopPlayback?.call();
      if (generation != _speechGeneration) return;
      if (text.trim().isEmpty) throw StateError('这条消息没有可朗读的文字');
      Uint8List? bytes;

      if (voiceDescription != null && voiceDescription.trim().isNotEmpty) {
        bytes = characterId != null
            ? await _tts.speakWithStableVoice(
                text,
                characterId: characterId,
                voiceDescription: voiceDescription,
              )
            : await _tts.speakWithVoiceDesign(
                text,
                voiceDescription: voiceDescription,
              );
      } else {
        // 否则使用预设音色
        bytes = await _tts.speak(text, voice: voice ?? '冰糖');
      }

      // A previous role/request must never speak over the current character.
      if (generation != _speechGeneration) return;
      if (bytes != null && bytes.isNotEmpty) {
        final audio = bytes;
        _retry = () => _replay(audio);
        onStatus?.call('正在准备播放…');
        await _sendToLipSync(audio);
        if (generation != _speechGeneration) return;
        state = false;
      } else {
        state = false;
        onTtsError?.call('语音合成失败，请检查网络或 MiMo API Key');
      }
    } catch (e) {
      if (generation != _speechGeneration) return;
      state = false;
      onTtsError?.call(e is TtsException
          ? e.message
          : e is StateError
              ? e.message.toString()
              : '语音处理失败，请重试');
    } finally {
      if (generation == _speechGeneration) onStatus?.call(null);
    }
  }

  Future<void> _sendToLipSync(Uint8List bytes) async {
    final sender = lipSyncSender;
    if (sender == null) throw StateError('播放器尚未就绪，请等待角色加载后重试');
    await sender(bytes);
  }

  Future<void> _replay(Uint8List bytes) async {
    final generation = ++_speechGeneration;
    state = true;
    onStatus?.call('正在准备播放…');
    try {
      await stopPlayback?.call();
      if (generation != _speechGeneration) return;
      await _sendToLipSync(bytes);
    } catch (error) {
      if (generation == _speechGeneration) {
        onTtsError
            ?.call(error is StateError ? error.message.toString() : '播放失败，请重试');
      }
    } finally {
      if (generation == _speechGeneration) {
        state = false;
        onStatus?.call(null);
      }
    }
  }

  void stop() {
    _speechGeneration++;
    _feed?._abort();
    _feed = null;
    _tts.stop();
    _retry = null;
    onStatus?.call(null);
    state = false;
  }

  @override
  void dispose() {
    _speechGeneration++;
    _feed?._abort();
    _feed = null;
    _tts.stop();
    super.dispose();
  }
}

final voiceNotifierProvider = StateNotifierProvider<VoiceNotifier, bool>((ref) {
  final tts = ref.watch(ttsServiceProvider);
  final notifier = VoiceNotifier(tts, ref.read(speechEngineProvider))
    ..onStatus = (message) {
      ref.read(voiceStatusProvider.notifier).state = message;
    }
    ..fallbackEngines =
        () => [ref.read(qwenTtsProvider), ref.read(doubaoTtsProvider)];
  // 在设置里换语音模型：只换引擎，不重建播放状态
  ref.listen<SpeechEngine?>(speechEngineProvider, (_, next) {
    notifier
      ..stop()
      ..engine = next;
  });
  return notifier;
});

/// Provider for the lip-sync audio sender callback.
/// home_page.dart overrides this when a WebViewController is available.
final lipSyncAudioSenderProvider =
    StateProvider<LipSyncAudioSender?>((ref) => null);
