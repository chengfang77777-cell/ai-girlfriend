import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../data/desktop_bridge.dart';
import '../../data/mimo_asr.dart';
import '../../data/speech_recognizer.dart';

// 原来写在这里的音量计算、WAV 封装和 MiMo 识别挪到了 data 层，这里继续导出，
// 引用它们的地方不用改。
export '../../data/mimo_asr.dart';
export '../../data/speech_recognizer.dart';

/// 基于音量的断句器（开放麦用）：听到持续的人声算开始，安静够久算结束。
///
/// 噪声底会随环境缓慢更新，所以风扇声、键盘声这类稳定底噪不会被当成说话。
/// 纯逻辑、无时钟，按“每块多少毫秒”推进，便于测试。
class EnergyVad {
  EnergyVad({
    this.chunkMs = 100,
    this.startMs = 200,
    this.endMs = 900,
    this.minSpeechMs = 400,
    this.maxSpeechMs = 20000,
    this.preRollMs = 300,
    this.floorRms = 500,
    this.vadStartProb = 0.5,
    this.vadHoldProb = 0.35,
  });

  final int chunkMs;

  /// 连续多久的人声才算开始说话
  final int startMs;

  /// 安静多久算说完
  final int endMs;

  /// 短于这个长度的声音当作杂音丢掉
  final int minSpeechMs;

  /// 单句最长时间，超过就强制断句
  final int maxSpeechMs;

  /// 开始说话前保留多少音频，免得吞掉第一个字
  final int preRollMs;

  /// 判定为人声的最低音量（Energy 回退模式使用）
  final double floorRms;

  /// Silero VAD 起音与维持阈值（双滞回防抖，过滤机械键盘等瞬态突刺）
  final double vadStartProb;
  final double vadHoldProb;

  double _noise = 200;
  bool _speaking = false;
  int _loudMs = 0;
  int _quietMs = 0;
  int _speechMs = 0;
  final List<Uint8List> _preRoll = [];
  final List<Uint8List> _speech = [];

  bool get speaking => _speaking;

  /// 这一句到目前为止说了多久（从开口算到最近一次出声，中间的短暂换气也算在内）。
  int get voicedMs => _speaking ? _speechMs - _quietMs : 0;

  /// 正在说话时，最近连续安静了多久（没在说话时为 0）。
  int get quietMs => _speaking ? _quietMs : 0;

  /// 这一句到目前为止的音频（含开口前留的一小段）。
  List<Uint8List> get speechSoFar => List.unmodifiable(_speech);

  void reset() {
    _speaking = false;
    _loudMs = 0;
    _quietMs = 0;
    _speechMs = 0;
    _preRoll.clear();
    _speech.clear();
  }

  /// 喂入一块音频。说完一句时返回这一句的 PCM，否则返回 null。
  /// [onStart] 在判定“开始说话”的那一刻回调（用于打断她）。
  /// 传入原生 Silero VAD 语音概率 [speechProb] 时使用神经网络人声概率判定（双滞回）；
  /// 为 null 时自动回退到底噪自适应 RMS 能量检测。
  Uint8List? add(Uint8List chunk,
      {void Function()? onStart, double? speechProb}) {
    final rms = pcm16Rms(chunk);
    final bool loud;
    if (speechProb != null) {
      loud = _speaking ? speechProb >= vadHoldProb : speechProb >= vadStartProb;
    } else {
      loud = rms > math.max(floorRms, _noise * 2.5);
    }

    if (!_speaking) {
      // 只在没人说话时更新噪声底
      if (speechProb == null && !loud) _noise = _noise * 0.95 + rms * 0.05;
      _preRoll.add(chunk);
      final keep = (preRollMs / chunkMs).ceil() + (startMs / chunkMs).ceil();
      if (_preRoll.length > keep) _preRoll.removeAt(0);
      _loudMs = loud ? _loudMs + chunkMs : 0;
      if (_loudMs >= startMs) {
        _speaking = true;
        _quietMs = 0;
        _speechMs = _loudMs;
        _speech
          ..clear()
          ..addAll(_preRoll);
        _preRoll.clear();
        onStart?.call();
      }
      return null;
    }

    _speech.add(chunk);
    _speechMs += chunkMs;
    _quietMs = loud ? 0 : _quietMs + chunkMs;
    if (_quietMs < endMs && _speechMs < maxSpeechMs) return null;

    final voicedMs = _speechMs - _quietMs;
    final utterance = Uint8List.fromList([for (final c in _speech) ...c]);
    reset();
    return voicedMs >= minSpeechMs ? utterance : null;
  }
}

enum VoiceInputState {
  /// 麦克风关闭
  off,

  /// 开放麦：在等你说话
  listening,

  /// 正在录你说的话
  recording,

  /// 正在把语音转成文字
  transcribing,
}

/// 你按着键说的这句话出了什么岔子。
enum VoiceProblem {
  /// 录到的全是静音：耳机静音了、没开机，或者选错了麦克风
  silent,

  /// 麦克风打不开
  noMic,

  /// 有声音，识别服务出错
  failed,
}

/// 只是“嗯”“好的”“哈哈”这类应声，没有要她回应的内容。
///
/// 她正在说话或正在准备回复时，这样的话不发出去（发出去她会停下来回应你一声“嗯”）；
/// 她闲着的时候照常发（可能是在回答她的问题）。
bool isBackchannel(String text) {
  final clean = text.replaceAll(RegExp(r'[\s，。！？、,.!?~～…·\-—]+'), '');
  if (clean.isEmpty) return true;
  if (clean.length > 8) return false;
  // 由应声词和语气声拼起来的（“嗯嗯好的”“哦好吧”“对对对”）都算
  const phrases = [
    '原来如此', '知道了', '明白了', '好的', '是的', '对的', '对啊', '对呀', '是啊',
    '是呀', '好啊', '好呀', '好吧', '行吧', '可以', '明白', '没事', '嗯哼',
  ];
  const sounds = '嗯哦噢喔啊哈呵嘿唔额呃诶欸哇耶对好是行';
  var i = 0;
  while (i < clean.length) {
    final phrase = phrases.where((p) => clean.startsWith(p, i)).firstOrNull;
    if (phrase != null) {
      i += phrase.length;
    } else if (sounds.contains(clean[i])) {
      i++;
    } else {
      return false;
    }
  }
  return true;
}

/// 去掉标点、空格后还剩几个字。
int _plainLength(String text) =>
    text.replaceAll(RegExp(r'[\s，。！？、,.!?~～…·\-—]+'), '').length;

/// 一句正在说 / 正在识别的话。
class _Utterance {
  _Utterance(this.session,
      {required this.push, required this.audibleAtStart, required this.startedAtMs})
      : clock = Stopwatch()..start();

  final RecognitionSession session;

  /// 按键说话（总是算数，按下就已经打断她了）
  final bool push;

  /// 开口时她正在出声
  final bool audibleAtStart;

  /// 开口的时刻（麦克风时间，毫秒）
  final int startedAtMs;
  final Stopwatch clock;

  /// 这句话已经让她停下来了
  bool bargedIn = false;

  /// 已经按哪句文字让她先想着了、想过几次
  String hinted = '';
  int hints = 0;
  double peakRms = 0;
  int bytes = 0;
  int? endedAtMs;
}

/// 语音输入：按键说话（按住说、松开发送）与开放麦（自动断句）。
///
/// 麦克风数据来自原生桥；每句话边说边交给语音识别（流式识别边说边出字，
/// 说完约 0.3 秒拿到结果；整段识别要说完再上传）。识别出的文字按说话的先后
/// 交给 [onText]，由主页当作一条普通消息发出。
///
/// 不丢话：识别还没出结果时你接着说的下一句照样录、照样识别；她在准备回复
/// （还没出声）时你说的话会发出去（发出去就会打断那条还没念的回复）；
/// 她正在说话时你说的短句先识别，是“嗯”“好的”这类应声才丢掉，其余等她说完再发。
///
/// 她正在说话时你开口（开放麦）：流式识别边说边出字，一听出不是“嗯”“哈哈”这类应声，
/// 就让她停下来听你说（约 1 秒）；识别服务不出字时（整段识别）还是你连续说满两秒才打断。
///
/// 游戏陪伴里你可能在跟队友说话（[nameRequired]）：开放麦听到的话要喊了她的名字，
/// 或者正接着她刚说的话（她说完 [followUpWindow] 以内开口），才算在跟她说；
/// 她说话时你开口、又没叫她，就当是在跟队友说，不打断她也不发给她。按键说话总是算。
class VoiceInput {
  VoiceInput({
    required this.bridge,
    required SpeechRecognizer Function() recognizer,
    required this.onText,
    this.onState,
    this.onError,
    this.onProblem,
    this.onSpeechStart,
    this.isSpeaking,
    this.isBusy,
    this.canListen,
    this.onLog,
    this.nameRequired,
    this.callsHer,
    this.onOverheard,
    this.onLikelyDone,
    EnergyVad? vad,
  })  : _recognizerOf = recognizer,
        _vad = vad ?? EnergyVad();

  final DesktopBridge bridge;
  final SpeechRecognizer Function() _recognizerOf;

  /// 识别出一句话
  final Future<void> Function(String text) onText;

  /// 状态变化，或者边说边出的文字有更新
  final void Function(VoiceInputState state)? onState;
  final void Function(String message)? onError;

  /// 按键说的话没成。[onError] 只在窗口里提示，窗口藏着时看不到，要靠这个让她开口说。
  final void Function(VoiceProblem problem)? onProblem;

  /// 该让她停下来听你说了：按下说话键、她闲着时你一开口、
  /// 或者她正在说话时你连续说满 [bargeInMs]。
  final void Function()? onSpeechStart;

  /// 她的声音此刻是不是正在播放。开放麦在她说话时听到你的声音不会马上打断她：
  /// 你连续说满 [bargeInMs] 才打断。
  final bool Function()? isSpeaking;

  /// 她是不是在忙（正在想回复、正在准备声音、正在说话）。
  final bool Function()? isBusy;

  /// 她说话时，识别服务不出字（整段识别）的话，你要连续说这么久才算真的想打断她
  static const bargeInMs = 2000;

  /// 现在是不是要喊她名字才算在跟她说话（游戏陪伴里你可能在跟队友说话）。为 null 时都算。
  final bool Function()? nameRequired;

  /// 这句话里有没有喊她（名字、叫法、识别成同音字的名字）。
  final bool Function(String text)? callsHer;

  /// 开放麦听到了、但判断不是在跟她说的话（没发给她）。
  final void Function(String text)? onOverheard;

  /// 你多半说完了（停顿了一小会儿、或者松开了说话键），最终结果还没出来：[text] 是目前听到的。
  /// 她可以先想着怎么回；你接着往下说，会带着新的文字再来一次。
  final void Function(String text)? onLikelyDone;

  /// 停顿这么久就先想着（真正算说完还要再等一会儿）
  static const likelyDoneMs = 300;

  /// 一句话最多先想几次：说话爱停顿的人，别每顿一下都想一遍
  static const _maxHints = 2;

  /// 她说完（或者准备回话）之后这么久以内你开口，算接着跟她说，不用再喊名字
  static const followUpWindow = Duration(seconds: 12);

  /// 开放麦此刻能不能听：她自己在外放说话时要捂住耳朵，否则会听见自己
  final bool Function()? canListen;

  /// 诊断日志（每句话的时长、音量、识别耗时、怎么处理的）。只记字数，不记说了什么
  final void Function(String line)? onLog;

  final EnergyVad _vad;
  StreamSubscription<Uint8List>? _subscription;

  /// 用哪个麦克风，空串是系统默认的
  String _device = '';

  /// 设置里正在试麦克风：收到的声音只用来显示音量，不当作在说话
  void Function(double rms)? _testing;

  /// 一整句里最响的 0.1 秒都不到这个音量：不是说得轻，是麦克风根本没在收音
  static const silentRms = 15.0;
  bool _micOn = false;
  bool _openMic = false;

  /// 开放麦正在录的这句
  _Utterance? _current;

  /// 按键说话正在录的这句
  _Utterance? _push;

  /// 已经说完、还在等识别结果的句数
  int _pending = 0;

  /// 识别结果按说话先后交付
  Future<void> _delivery = Future.value();

  /// 她说话时你说的短句：等她说完再发
  final List<String> _deferred = [];

  String _partial = '';
  VoiceInputState _state = VoiceInputState.off;

  /// 麦克风时间：收到的音频一共多长（毫秒）。开放麦开着时一直在走，用来算“她说完多久了”。
  int _micMs = 0;

  /// 上一次她在说话或在准备回话的麦克风时间；还没有过是 null
  int? _herActiveAtMs;

  /// 最近一句没发给她的话（界面上提示几秒）
  String? _overheard;
  final Stopwatch _overheardClock = Stopwatch();

  /// 最近几秒里没发给她的那句话（游戏陪伴里当作在跟队友说的），没有就是 null。
  String? get recentOverheard =>
      _overheard != null && _overheardClock.elapsed < const Duration(seconds: 4)
          ? _overheard
          : null;

  /// 按键说话最短要按这么久，免得误触
  static const _minPushBytes = 16000 * 2 * 3 ~/ 10; // 0.3 秒
  /// 按键说话单句最长 30 秒
  static const _maxPushBytes = 16000 * 2 * 30;

  /// 服务端判定说完时，本地也至少安静了这么久才收尾（你还在说就接着录）
  static const _endpointQuietMs = 200;

  VoiceInputState get state => _state;
  bool get openMic => _openMic;

  /// 正在说的这句话到目前为止识别出的文字（流式识别才有）
  String get partialText => _partial;

  bool get _audible => isSpeaking?.call() ?? false;
  bool get _busy => isBusy?.call() ?? _audible;

  void _log(String line) => onLog?.call(line);

  void _setState(VoiceInputState next) {
    if (next == _state) return;
    _state = next;
    onState?.call(next);
  }

  void _syncState() {
    if (_push != null || _vad.speaking) {
      return _setState(VoiceInputState.recording);
    }
    if (_pending > 0) return _setState(VoiceInputState.transcribing);
    _setState(_openMic ? VoiceInputState.listening : VoiceInputState.off);
  }

  Future<bool> _ensureMic() async {
    if (_micOn) return true;
    _subscription ??= bridge.micChunks.listen(_onChunk);
    _micOn = await bridge.micStart(device: _device);
    if (!_micOn) onError?.call('打不开麦克风，请检查系统的麦克风权限和录音设备');
    return _micOn;
  }

  /// 换一个麦克风；正开着的话当场换过去。
  Future<void> setDevice(String id) async {
    if (id == _device) return;
    _device = id;
    if (!_micOn) return;
    await bridge.micStop();
    _micOn = await bridge.micStart(device: id);
  }

  /// 试麦克风：每 0.1 秒报一次音量。打不开返回 false。
  Future<bool> startTest(void Function(double rms) onLevel) async {
    _testing = onLevel;
    _vad.reset();
    _cancelCurrent('在设置里测试麦克风');
    if (await _ensureMic()) return true;
    _testing = null;
    return false;
  }

  Future<void> stopTest() async {
    if (_testing == null) return;
    _testing = null;
    await _releaseMicIfIdle();
  }

  Future<void> _releaseMicIfIdle() async {
    if (_openMic || _push != null || _testing != null || !_micOn) return;
    _micOn = false;
    await bridge.micStop();
  }

  /// 打开或关闭开放麦。
  Future<void> setOpenMic(bool enabled) async {
    if (enabled == _openMic) return;
    _openMic = enabled;
    _vad.reset();
    _cancelCurrent('开放麦关闭');
    if (enabled) {
      if (!await _ensureMic()) _openMic = false;
    } else {
      _deferred.clear();
      await _releaseMicIfIdle();
    }
    _syncState();
  }

  _Utterance _startUtterance({required bool push}) {
    final audible = _audible;
    late final _Utterance utterance;
    utterance = _Utterance(
      _recognizerOf().start(
        onPartial: (text) {
          if (identical(_current, utterance) || identical(_push, utterance)) {
            _partial = text;
            _bargeInByText(utterance, text);
            onState?.call(_state);
          }
        },
        onEndpoint: () => _onEndpoint(utterance),
      ),
      push: push,
      audibleAtStart: audible,
      startedAtMs: _micMs,
    );
    _partial = '';
    _log('开口 ${push ? '（按键）' : ''}她${audible ? '正在说话' : _busy ? '在准备回复' : '闲着'}'
        ' · 识别=${_recognizerOf().id}');
    return utterance;
  }

  /// 按下说话键。
  Future<void> pushStart() async {
    if (_push != null) return;
    if (!_recognizerOf().available) {
      onError?.call('语音输入需要先在设置的「语音输入」里填好密钥');
      return;
    }
    if (!await _ensureMic()) {
      onProblem?.call(VoiceProblem.noMic);
      return;
    }
    // 开放麦正录着的半句并进按键这句里，不单独发
    _cancelCurrent('按下了说话键');
    _vad.reset();
    final utterance = _startUtterance(push: true)..bargedIn = true;
    _push = utterance;
    onSpeechStart?.call();
    _syncState();
  }

  /// 按着说话键又按了别的（Ctrl + C 之类）：不是在说话，录的不要了。
  Future<void> pushCancel() async {
    final utterance = _push;
    if (utterance == null) return;
    _push = null;
    utterance.session.cancel();
    _partial = '';
    _log('按着说话键又按了别的键，不发');
    await _releaseMicIfIdle();
    _syncState();
  }

  /// 松开说话键：结束录音并识别。
  Future<void> pushEnd() async {
    final utterance = _push;
    if (utterance == null) return;
    _push = null;
    final silent =
        utterance.peakRms < silentRms && utterance.bytes >= 16000;
    if (utterance.bytes >= _minPushBytes && !silent) _hint(utterance);
    await _releaseMicIfIdle();
    if (utterance.bytes < _minPushBytes) {
      utterance.session.cancel();
      _log('按键太短（${utterance.bytes ~/ 32} 毫秒），不发');
      _syncState();
      return;
    }
    if (silent) {
      // 没有声音就不用等识别了，马上告诉你
      utterance.session.cancel();
      _partial = '';
      _log('麦克风没有声音（${utterance.bytes ~/ 32} 毫秒，'
          '峰值音量 ${utterance.peakRms.round()}），不发');
      _syncState();
      onError?.call('没有收到麦克风的声音。请检查耳机的静音开关，或在设置的「声音」里更换并测试麦克风');
      onProblem?.call(VoiceProblem.silent);
      return;
    }
    await _finish(utterance);
  }

  /// 她正在说话时你开口：边说边出的字里一听出不是应声（“嗯”“哈哈”“好的”），就让她停下来听你说。
  /// 要喊名字的场合（游戏陪伴）只有听到她的名字才打断。
  void _bargeInByText(_Utterance utterance, String text) {
    if (utterance.push || utterance.bargedIn || !identical(_current, utterance)) {
      return;
    }
    if (!_audible) return;
    if (_mustCallHer) {
      if (!(callsHer?.call(text) ?? false)) return;
    } else if (isBackchannel(text) || _plainLength(text) < 2) {
      return;
    }
    utterance.bargedIn = true;
    _log('听出你在说话（${_plainLength(text)} 个字），打断她');
    onSpeechStart?.call();
  }

  /// 你多半说完了：把目前听到的交出去，让她先想着。
  void _hint(_Utterance utterance) {
    if (onLikelyDone == null || utterance.hints >= _maxHints) return;
    final text = AsrService.cleanTranscript(_partial);
    if (text == utterance.hinted ||
        _plainLength(text) < 2 ||
        isBackchannel(text) ||
        !_addressed(utterance, text)) {
      return;
    }
    if (!utterance.push && !utterance.bargedIn && (_audible || _busy)) return;
    utterance
      ..hinted = text
      ..hints += 1;
    onLikelyDone!(text);
  }

  bool get _mustCallHer => nameRequired?.call() ?? false;

  /// 开放麦听到的这句话是不是在跟她说（见类说明）。
  bool _addressed(_Utterance utterance, String text) {
    if (utterance.push || !_mustCallHer) return true;
    if (callsHer?.call(text) ?? false) return true;
    // 她正说着话你开口、又没叫她：在跟队友说
    if (utterance.audibleAtStart) return false;
    final herAt = _herActiveAtMs;
    return herAt != null &&
        utterance.startedAtMs - herAt <= followUpWindow.inMilliseconds;
  }

  void _onChunk(Uint8List chunk) {
    final testing = _testing;
    if (testing != null) return testing(pcm16Rms(chunk));
    _micMs += chunk.length ~/ 32; // 16 kHz、16 位单声道：每毫秒 32 字节
    if (_audible || _busy) _herActiveAtMs = _micMs;
    final push = _push;
    if (push != null) {
      push.session.addAudio(chunk);
      push.bytes += chunk.length;
      final rms = pcm16Rms(chunk);
      if (rms > push.peakRms) push.peakRms = rms;
      if (push.bytes >= _maxPushBytes) unawaited(pushEnd());
      return;
    }
    if (!_openMic) return;
    _flushDeferred();
    if (!(canListen?.call() ?? true)) {
      if (_vad.speaking || _current != null) {
        _vad.reset();
        _cancelCurrent('她在外放说话，不听');
        _syncState();
      }
      return;
    }

    final wasSpeaking = _vad.speaking;
    var started = false;
    final utterance = _vad.add(
      chunk,
      onStart: () => started = true,
    );
    if (started) {
      final current = _startUtterance(push: false);
      _current = current;
      // 开口前留的一小段和刚才这块一起送进去，免得吞掉第一个字
      for (final piece in _vad.speechSoFar) {
        current.session.addAudio(piece);
        current.bytes += piece.length;
      }
      _setState(VoiceInputState.recording);
    } else if (wasSpeaking) {
      final current = _current;
      if (current != null) {
        current.session.addAudio(chunk);
        current.bytes += chunk.length;
      }
    }
    final current = _current;
    if (current != null) {
      final rms = pcm16Rms(chunk);
      if (rms > current.peakRms) current.peakRms = rms;
    }

    if (_vad.speaking && current != null && !current.bargedIn) {
      final audible = _audible;
      if (!audible && !_busy) {
        // 她闲着：你一开口就算数（顺便让语音连接提前准备好）
        current.bargedIn = true;
        onSpeechStart?.call();
      } else if (audible &&
          _vad.voicedMs >= bargeInMs &&
          !_mustCallHer &&
          (!_recognizerOf().streaming || _partial.isEmpty)) {
        // 她在说话、识别服务又没出字（整段识别，或者流式识别还没听出字）：你连续说满两秒才打断她。
        // 流式识别出了字就按字判断（见 _bargeInByText），说的是“嗯嗯嗯”就不打断。
        // 要喊名字的场合不按时长打断：可能是在跟队友说
        current.bargedIn = true;
        _log('说满两秒，打断她');
        onSpeechStart?.call();
      }
    }

    if (_vad.speaking && current != null && _vad.quietMs >= likelyDoneMs) {
      _hint(current);
    }

    if (wasSpeaking && !_vad.speaking) {
      if (utterance != null || _recognizerOf().streaming) {
        // 流式识别已经边说边听了：短短一句（“等一下”）也交给它判断，
        // 是杂音的话它会返回空文字，不会发出去
        _endCurrent();
      } else {
        _cancelCurrent('太短，当作杂音');
        _syncState();
      }
    }
  }

  /// 流式识别判定这句话说完了：本地也安静了一小会儿就立刻收尾，
  /// 不再等本地断句的 0.9 秒。
  void _onEndpoint(_Utterance utterance) {
    if (!identical(_current, utterance)) return;
    if (_vad.quietMs < _endpointQuietMs) return;
    _log('识别服务判定说完（本地已安静 ${_vad.quietMs} 毫秒）');
    _vad.reset();
    _endCurrent();
  }

  void _endCurrent() {
    final utterance = _current;
    _current = null;
    if (utterance == null) return;
    unawaited(_finish(utterance));
  }

  void _cancelCurrent(String reason) {
    final utterance = _current;
    _current = null;
    if (utterance == null) return;
    utterance.session.cancel();
    _partial = '';
    _log('丢弃这句：$reason');
  }

  /// 收尾一句话：送去出最终结果，按说话的先后交付。返回的 Future 在这句交付完时完成。
  Future<void> _finish(_Utterance utterance) {
    utterance.endedAtMs = utterance.clock.elapsedMilliseconds;
    _pending++;
    _syncState();
    final result = utterance.session.finish();
    // 结果没人等之前出错，不要变成未处理的异步错误（_deliver 会处理）
    result.ignore();
    return _delivery = _delivery.then((_) => _deliver(utterance, result));
  }

  Future<void> _deliver(_Utterance utterance, Future<String> result) async {
    final endedAt = utterance.endedAtMs ?? 0;
    final audio = '${utterance.bytes ~/ 32} 毫秒，峰值音量 ${utterance.peakRms.round()}';
    try {
      final text = await result;
      final latency = utterance.clock.elapsedMilliseconds - endedAt;
      if (text.isEmpty) {
        _log('识别为空（$audio，用时 $latency 毫秒）');
        return;
      }
      final String decision;
      if (!_addressed(utterance, text)) {
        decision = '没叫她，当作在跟别人说，不发';
        _overheard = text;
        _overheardClock
          ..reset()
          ..start();
        onOverheard?.call(text);
      } else if (utterance.push || utterance.bargedIn) {
        decision = '发出';
        _send(text);
      } else if ((_audible || _busy) && isBackchannel(text)) {
        decision = '只是应声，不发';
      } else if (_audible) {
        decision = '她还在说，等她说完再发';
        _deferred.add(text);
      } else {
        // 她在准备回复但还没出声：这句话照常发出（会顶掉那条还没念的回复）
        decision = '发出';
        _send(text);
      }
      _log('识别出 ${_plainLength(text)} 个字'
          '（$audio，说完后 $latency 毫秒出结果）→ $decision');
    } on AsrException catch (error) {
      _log('识别失败：${error.message}（$audio）');
      onError?.call(error.message);
      if (utterance.push) onProblem?.call(VoiceProblem.failed);
    } catch (error) {
      debugPrint('[VoiceInput] transcribe failed: $error');
      _log('识别失败：$error');
      onError?.call('语音识别失败，请再说一次');
      if (utterance.push) onProblem?.call(VoiceProblem.failed);
    } finally {
      _pending--;
      if (!identical(_push, utterance) && !identical(_current, utterance)) {
        if (_push == null && _current == null) _partial = '';
      }
      _syncState();
    }
  }

  void _send(String text) {
    unawaited(onText(text).catchError((Object error) {
      debugPrint('[VoiceInput] onText failed: $error');
    }));
  }

  /// 她说完了、也没在准备下一句，你也没在说话：把攒着的短句发出去。
  void _flushDeferred() {
    if (_deferred.isEmpty || _audible || _busy || _vad.speaking) return;
    final text = _deferred.join(' ');
    _deferred.clear();
    _log('她说完了，补发刚才那句（${_plainLength(text)} 个字）');
    _send(text);
  }

  Future<void> dispose() async {
    _openMic = false;
    _cancelCurrent('退出');
    final push = _push;
    _push = null;
    push?.session.cancel();
    _deferred.clear();
    await _subscription?.cancel();
    _subscription = null;
    if (_micOn) {
      _micOn = false;
      await bridge.micStop();
    }
  }
}
