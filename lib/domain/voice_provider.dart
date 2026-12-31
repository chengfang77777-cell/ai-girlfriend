import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants.dart';
import '../data/api_keys.dart';
import '../data/doubao_tts.dart';
import '../data/doubao_tts3.dart';
import '../data/free_quota.dart';
import '../data/llm_provider.dart' show LlmProvider, qwenFreeTierMessage;
import '../data/qwen4_tts.dart';
import '../data/qwen_realtime_tts.dart';
import '../data/speech_engine.dart';
import '../data/spoken_text.dart';
import '../data/tts_service.dart';
import '../data/voice_log.dart';
import '../models/character.dart';
import 'character_provider.dart';
import 'chat_provider.dart';

/// Callback signature for sending audio bytes to the VRM viewer's lip-sync engine.
/// Implemented by home_page.dart (which owns the WebViewController).
typedef LipSyncAudioSender = Future<void> Function(Uint8List wavBytes);

/// 把一条边合成边到达的音频流交给形象播放，播放结束时完成。
/// [format] 是 'mp3' 或 'pcm'（16 位小端单声道，采样率 [sampleRate]）。
typedef StreamAudioSender = Future<void> Function(Stream<List<int>> audio,
    {String format, int sampleRate});

final ttsServiceProvider = Provider<TtsService>((ref) => TtsService());

/// 千问实时对话模型，只借它的声音来念。
final qwenRealtimeTtsProvider = Provider<QwenRealtimeTts>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final tts = QwenRealtimeTts(
    storage: storage,
    apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'dashscope'),
  )..onPrepared = (characterId) =>
      VoiceLog.write('[音色] 千问实时语音：$characterId 的专属音色做好了');
  tts.onPrepareFailed = (characterId, error) =>
      VoiceLog.write('[音色] 千问实时语音：$characterId 的专属音色没做成（$error），一分钟后再试');
  ref.onDispose(tts.dispose);
  return tts;
});

/// 千问语音合成 4.0：实时语音的额度没了以后顶上，声音不变。
final qwen4TtsProvider = Provider<Qwen4Tts>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final tts = Qwen4Tts(
    storage: storage,
    apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'dashscope'),
    realtime: ref.watch(qwenRealtimeTtsProvider),
  );
  ref.onDispose(tts.dispose);
  return tts;
});

/// 豆包语音合成 3.0（火山引擎）。
final doubaoTts3Provider = Provider<DoubaoTts3>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final tts = DoubaoTts3(
    storage: storage,
    apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'doubao_speech'),
  );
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
  static const qwenRealtime = 'qwen_realtime';
  static const qwen4 = 'qwen4';
  static const doubao3 = 'doubao3';
  static const doubao = 'doubao';
  static const mimo = 'mimo';

  /// 设置里能选的。
  static const all = [qwenRealtime, qwen4, doubao3, doubao, mimo];

  /// 「自动」依次用的免费语音；都用完之后用 MiMo。
  static const autoOrder = [qwenRealtime, qwen4, doubao3, doubao];

  /// 在 [FreeQuota] 里的名字。
  static String quotaId(String id) => 'tts.$id';

  static const names = {
    qwenRealtime: '千问实时语音 3.1 Flash',
    qwen4: '千问语音合成 4.0',
    doubao3: '豆包语音合成 3.0',
    doubao: '豆包语音合成 2.0',
    mimo: '小米 MiMo 语音',
  };

  static const descriptions = {
    qwenRealtime: '约 1 秒出声，按人设生成专属音色；免费额度用完自动停',
    qwen4: '和千问实时语音是同一个声音；免费额度用完自动停',
    doubao3: '情绪更细腻；用现成音色，不能按人设生成；免费额度用完会扣费',
    doubao: '按句合成；用音色设计生成专属音色（需要音色槽位）',
    mimo: '整句写完再读，出声较慢；按量收费',
  };

  /// 密钥归属的平台
  static const vendors = {
    qwenRealtime: 'dashscope',
    qwen4: 'dashscope',
    doubao3: 'doubao_speech',
    doubao: 'doubao_speech',
    mimo: 'mimo',
  };
}

/// 设置里选的语音模型：某个引擎的 id，或者 [LlmProvider.autoId]。
final ttsChoiceProvider = StateProvider<String>((ref) {
  final saved = ref
      .watch(storageServiceProvider)
      .getSetting<String>(AppConstants.ttsEngineKey);
  return TtsEngines.all.contains(saved) ? saved! : LlmProvider.autoId;
});

/// 现在用的语音模型。选了「自动」时用第一个有密钥、还免费的，都没有时用 MiMo。
final ttsEngineIdProvider = Provider<String>((ref) {
  final choice = ref.watch(ttsChoiceProvider);
  if (choice != LlmProvider.autoId) return choice;
  ref.watch(apiKeysVersionProvider);
  ref.watch(freeQuotaVersionProvider);
  final keys = ApiKeys(ref.watch(storageServiceProvider));
  final quota = ref.watch(freeQuotaProvider);
  return FreeQuota.pick(
        free: TtsEngines.autoOrder,
        paid: const [TtsEngines.mimo],
        hasKey: (id) => keys.has(TtsEngines.vendors[id]!),
        isFree: (id) => quota.isFree(TtsEngines.quotaId(id)),
      ) ??
      TtsEngines.mimo;
});

SpeechEngine? _engineOf(
        String id, T Function<T>(ProviderListenable<T> provider) get) =>
    switch (id) {
      TtsEngines.qwenRealtime => get(qwenRealtimeTtsProvider),
      TtsEngines.qwen4 => get(qwen4TtsProvider),
      TtsEngines.doubao3 => get(doubaoTts3Provider),
      TtsEngines.doubao => get(doubaoTtsProvider),
      _ => null,
    };

/// 当前选择的流式语音引擎；选的是 MiMo 时为 null。
final speechEngineProvider = Provider<SpeechEngine?>(
    (ref) => _engineOf(ref.watch(ttsEngineIdProvider), ref.watch));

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

  /// 正在合成这句话的（平时一个；主力迟迟不出声时，备用的也在合成）
  final List<_Voicing> _voicings = [];

  /// 第一段文字交得出去的时候完成：从这时起才谈得上语音慢不慢
  final _started = Completer<void>();
  final _done = Completer<void>();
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
    if (!_started.isCompleted) _started.complete();
    _voicings.forEach(_flush);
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
    for (final voicing in _voicings) {
      voicing.session.finish();
    }
  }

  void cancel() {
    if (_cancelled) return;
    _onCancel();
  }

  /// 把还没交出去的文字交给这次合成；第一段前面带上情感标签。
  void _flush(_Voicing voicing) {
    while (voicing.sent < _pieces.length) {
      final text = _pieces[voicing.sent];
      final piece =
          voicing.sent == 0 ? '${voicing.tagOf(_emotion)}$text' : text;
      voicing.session.addText(piece);
      voicing.chars += piece.length;
      voicing.sent++;
    }
  }

  /// 交给一次新的合成：已经写出来的从头送，后面的写一段送一段。
  _Voicing _attach(
      SpeechSession session, String Function(String? emotion) tagOf) {
    final voicing = _Voicing(session, tagOf);
    _voicings.add(voicing);
    _flush(voicing);
    if (_finished) session.finish();
    return voicing;
  }

  /// 这次合成不要了（失败了，或者别的先出声了）。
  /// 不等它收尾：连接已经断了的话可能迟迟不返回，免得拖住别的。
  void _drop(_Voicing voicing) {
    _voicings.remove(voicing);
    unawaited(voicing.session.cancel().catchError((Object _) {}));
  }

  void _abort() {
    _cancelled = true;
    for (final voicing in _voicings) {
      unawaited(voicing.session.cancel().catchError((Object _) {}));
    }
    _complete();
  }

  void _complete() {
    if (!_done.isCompleted) _done.complete();
  }
}
/// 一句话交给某个语音引擎的一次合成。
class _Voicing {
  _Voicing(this.session, this.tagOf);

  final SpeechSession session;

  /// 这个引擎的情感标签写法
  final String Function(String? emotion) tagOf;

  /// 已经交过去的段数
  int sent = 0;

  /// 交过去的字数（记免费额度用；重试会重复计，和服务端计费一样）
  int chars = 0;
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

  /// 一句话处理完之后，逐个报告用过的语音引擎：念了多少字、出了什么错。
  void Function(String engineId, int chars, Object? error)? onEngineUsed;

  /// 不是出错、但该告诉用户的事（比如换了语音）。由 home_page 设置。
  void Function(String message)? onNotice;

  /// 由 home_page 设置：把流式音频交给形象播放。
  StreamAudioSender? streamSender;

  /// 当前语音合成失败时可以临时顶上的其他语音引擎（只用填了密钥的）。
  List<SpeechEngine> Function()? fallbackEngines;

  /// 文字已经交过去这么久还没出声，就让备用语音也开始念，谁先出声用谁；null = 一直等它。
  Duration? Function(SpeechEngine engine)? patienceOf;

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
    final used = <_EngineUse>[];
    try {
      unawaited(primary.warmUp());
      await stopPlayback?.call();
      Object? failure;
      for (var attempt = 0; attempt < plan.length; attempt++) {
        if (generation != _speechGeneration) return;
        final engine = plan[attempt];
        final substitute = !identical(engine, primary);
        _EngineUse? first;
        try {
          first = await _firstVoice(
              engine,
              substitute
                  ? null
                  : plan.where((other) => !identical(other, primary)).firstOrNull,
              feed,
              character,
              generation,
              used,
              substitute: substitute);
          if (first == null || generation != _speechGeneration) return;
          VoiceLog.write(
              '[语音] ${first.engine.id} 第一块音频 +${watch.elapsedMilliseconds}ms'
              '（从开始准备算，含等语言模型写出第一句）');
          onStatus?.call('正在准备播放…');
          await sender(first.voicing!.session.audio,
              format: first.engine.audioFormat,
              sampleRate: first.engine.audioSampleRate);
          if (generation != _speechGeneration) return;
          VoiceLog.write('[语音] 播完 +${watch.elapsedMilliseconds}ms');
          state = false;
          return;
        } catch (error) {
          first?.problem = error;
          if (generation != _speechGeneration) return;
          [...feed._voicings].forEach(feed._drop);
          // 整句话里没有可以念的字（比如只有括号动作）不算错误
          if (error is SpeechException && error.message == '没有可朗读的内容') {
            state = false;
            return;
          }
          // 提示说选中的那个语音为什么不行，不说临时顶上的那个
          if (!substitute || failure == null) failure = error;
          // 已经念出声了就不从头再来
          if (first != null || attempt == plan.length - 1) break;
          if (!substitute &&
              error is SpeechException &&
              !error.retrySame &&
              attempt + 2 < plan.length &&
              identical(plan[attempt + 1], primary)) {
            attempt++;
          }
          final next = plan[attempt + 1];
          VoiceLog.write('[语音] ${engine.id} 出错（$error），'
              '${identical(next, engine) ? '重新连接再试一次' : '换成 ${next.id} 再试'}');
          onStatus?.call('语音没连上，正在重试…');
          await Future<void>.delayed(const Duration(milliseconds: 250));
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
      // 被新的一句顶掉的，剩下的声音不要了
      if (generation != _speechGeneration) {
        [...feed._voicings].forEach(feed._drop);
      }
      feed._complete();
      for (final use in used) {
        onEngineUsed?.call(use.engine.id, use.voicing?.chars ?? 0, use.problem);
      }
    }
  }

  /// 用 [engine] 开始合成，等到第一块声音。文字交过去 [patienceOf] 那么久还没声音，
  /// [rescue] 也从头开始念，谁先出声用谁，另一个马上停掉。被新的一句顶掉时返回 null。
  ///
  /// 换了语音，这一句的声音会不一样，所以只在主力明显卡住时才用。
  Future<_EngineUse?> _firstVoice(
      SpeechEngine engine,
      SpeechEngine? rescue,
      SpeechFeed feed,
      Character character,
      int generation,
      List<_EngineUse> used,
      {required bool substitute}) async {
    final result = Completer<_EngineUse?>();
    // 音色还没做好的头一句要多等一会儿，那不算卡住
    final patience = rescue == null || engine.cachedVoice(character) == null
        ? null
        : patienceOf?.call(engine);
    Timer? timer;
    Object? failure;
    var running = 0;

    void voice(SpeechEngine which, {required bool borrowed}) {
      final use = _EngineUse(which);
      used.add(use);
      running++;
      () async {
        String id;
        if (borrowed) {
          // 临时顶上的语音只用现成的音色，不在这时候去账号里新建专属音色
          id = which.cachedVoice(character) ?? which.fallbackVoiceId;
        } else {
          if (which.cachedVoice(character) == null) {
            onStatus?.call('第一次用这个声音，正在为她准备专属音色…');
          }
          try {
            id = await which.ensureVoice(character);
          } on SpeechException catch (error) {
            // 专属音色建不出来时先用系统音色顶上，别让她哑着
            debugPrint('Voice: designed voice unavailable: $error');
            id = which.fallbackVoiceId;
          }
        }
        bool late() => generation != _speechGeneration || result.isCompleted;
        if (late()) return;
        final session = await which.start(character: character, voice: id);
        if (late()) {
          unawaited(session.cancel().catchError((Object _) {}));
          return;
        }
        final voicing = use.voicing = feed._attach(session, which.emotionTag);
        await session.ready;
        if (late()) return feed._drop(voicing);
        for (final other in [...feed._voicings]) {
          if (!identical(other, voicing)) feed._drop(other);
        }
        result.complete(use);
      }()
          .then((_) {
        // 走到这里还没结果，只可能是被新的一句顶掉了
        if (!result.isCompleted) result.complete(null);
      }, onError: (Object error) {
        use.problem = error;
        running--;
        if (result.isCompleted) return;
        final voicing = use.voicing;
        if (voicing != null) feed._drop(voicing);
        if (identical(which, engine)) failure = error;
        // 备用的已经在念了就等它，都不行才算失败
        if (running == 0) result.completeError(failure ?? error);
      });
    }

    voice(engine, borrowed: substitute);
    if (patience != null) {
      unawaited(feed._started.future.then((_) {
        if (result.isCompleted) return;
        timer = Timer(patience, () {
          if (result.isCompleted || generation != _speechGeneration) return;
          VoiceLog.write('[语音] ${engine.id} ${patience.inMilliseconds} 毫秒还没出声，'
              '${rescue!.id} 也开始念');
          voice(rescue, borrowed: true);
        });
      }));
    }
    try {
      return await result.future;
    } finally {
      timer?.cancel();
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

/// 一句话里用过的一个语音引擎。
class _EngineUse {
  _EngineUse(this.engine);
  final SpeechEngine engine;
  _Voicing? voicing;
  Object? problem;
}

final voiceNotifierProvider = StateNotifierProvider<VoiceNotifier, bool>((ref) {
  final tts = ref.watch(ttsServiceProvider);
  final notifier = VoiceNotifier(tts, ref.read(speechEngineProvider))
    ..onStatus = (message) {
      ref.read(voiceStatusProvider.notifier).state = message;
    }
    // 千问实时语音正常 1 秒左右出声（实测最慢 2.1 秒）；别的语音本来就慢，不抢
    ..patienceOf = ((engine) => engine.id == TtsEngines.qwenRealtime
        ? const Duration(milliseconds: 2200)
        : null)
    ..fallbackEngines =
        () => [
              // 只用还免费的顶上，免得悄悄扣费
              for (final id in TtsEngines.autoOrder)
                if (ref.read(freeQuotaProvider).isFree(TtsEngines.quotaId(id)))
                  _engineOf(id, ref.read)!,
            ];
  notifier.onEngineUsed = (engineId, chars, error) {
    final quota = ref.read(freeQuotaProvider);
    final id = TtsEngines.quotaId(engineId);
    // 千问按 Token 算、用完自己会停，这里只数按字算的
    final ranOut = quota.add(id, engineId == TtsEngines.qwenRealtime ? 0 : chars);
    final refused =
        error is SpeechException && error.message == qwenFreeTierMessage;
    if (refused) quota.markOut(id);
    if (!ranOut && !refused) return;
    final before = ref.read(ttsEngineIdProvider);
    ref.read(freeQuotaVersionProvider.notifier).state++;
    final after = ref.read(ttsEngineIdProvider);
    if (before == after) return;
    // 当场换掉，不等下一次界面刷新：打游戏时窗口是藏起来的，等刷新会多扣几句的钱
    notifier.engine = ref.read(speechEngineProvider);
    notifier.onNotice?.call('「${TtsEngines.names[before]}」的免费额度用完了，'
        '后面改用「${TtsEngines.names[after]}」'
        '${after == TtsEngines.qwen4 ? '' : '，她的声音会有些变化'}');
  };
  // 在设置里换语音模型：只换引擎，不重建播放状态。
  // 自动换的不打断正在说的这句，下一句再用新的
  var choice = ref.read(ttsChoiceProvider);
  ref.listen<SpeechEngine?>(speechEngineProvider, (_, next) {
    final chosen = ref.read(ttsChoiceProvider);
    if (chosen != choice) notifier.stop();
    choice = chosen;
    notifier.engine = next;
  });
  return notifier;
});

/// Provider for the lip-sync audio sender callback.
/// home_page.dart overrides this when a WebViewController is available.
final lipSyncAudioSenderProvider =
    StateProvider<LipSyncAudioSender?>((ref) => null);
