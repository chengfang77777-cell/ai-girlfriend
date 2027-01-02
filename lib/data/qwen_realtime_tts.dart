import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import '../models/character.dart';
import 'doubao_tts.dart' show DoubaoSpeechSession;
import 'llm_provider.dart' show isFreeTierExhausted, qwenFreeTierMessage;
import 'qwen_tts.dart';
import 'storage_service.dart';
import 'voice_profiles.dart';

/// 用千问的实时对话模型（`qwen-audio-3.1-realtime-flash`）来念她的话。
///
/// 它本来是“听你说、自己想、自己答”的对话模型，这里只借它的声音：一次给它一句台词，让它
/// 照着念，回复仍然由选好的语言模型来写。它的免费额度和千问语音合成是分开算的。
///
/// 模型会把念的字也发回来，而且比声音早到。先对一下开头几个字，确实在照着念才放出声音；
/// 自己答起话来就换一条连接重念，还不行就报错，由上层换别的语音。
///
/// 协议按官方文档《Qwen-Audio-Realtime WebSocket 接入》《客户端事件》实现，
/// 2026-12-23 用真实接口验证过（22 句台词全部照念）。
class QwenRealtimeTts implements SpeechEngine {
  QwenRealtimeTts({
    required this.storage,
    required String Function() apiKey,
    http.Client? client,
    WebSocketConnector? connector,
    String httpBase = 'https://dashscope.aliyuncs.com',
    this.wsUrl = 'wss://dashscope.aliyuncs.com/api-ws/v1/realtime',
    this.silenceLimit = const Duration(seconds: 12),
    this.sampleWait = const Duration(seconds: 8),
    this.race = true,
    this.keepEvery = const Duration(seconds: 40),
    Future<Uint8List> Function(String asset)? loadSample,
  })  : _apiKey = apiKey,
        _loadSample = loadSample ??
            ((asset) async => (await rootBundle.load(asset)).buffer.asUint8List()),
        _voices = QwenTts(
            storage: storage,
            apiKey: apiKey,
            client: client,
            httpBase: httpBase),
        _connector = connector ??
            ((url, headers) => WebSocket.connect(url, headers: headers));

  static const model = 'qwen-audio-3.1-realtime-flash';

  /// 专属音色还没做好时用的系统音色（官方音色列表里的“龙安灵心”）。
  static const fallbackVoice = 'longanlingxin_v3.1';

  static const _instructions = '你是一台朗读机，不是聊天对象。用户发来的每条消息都是台词稿，'
      '你要一字不差地念出来：不回答、不续写、不解释、不增删改任何一个字。';

  /// 没有单独写念白语气的角色（自定义角色）用这句。
  static const _defaultTone = '语气轻柔放松，像面对面闲聊。';

  /// 连接这么久没有回音就重新连。实测服务端 133 秒没收到东西才断。
  static const _keepAlive = Duration(seconds: 100);

  /// 新建一条连接要 1～2.5 秒，比念一句话（约 1 秒）还慢。所以最近说过话的时候一直保着：
  /// 每隔 [keepEvery] 重发一次同样的设置，不产生用量（实测这样空 400 秒照样能用）。
  /// 超过 [_stayReady] 没说话就不保了，等你开始打字、说话时再连。
  final Duration keepEvery;
  static const _stayReady = Duration(minutes: 20);

  /// 专属音色没做成时，过这么久才再试，免得每句话都去试一次。
  static const _prepareCooldown = Duration(minutes: 1);

  final StorageService storage;
  final String wsUrl;

  /// 这么久没有任何回应就当作连接坏了。
  final Duration silenceLimit;

  /// 预设角色的音色有现成的录音，复刻只要几秒：先等这么久，还没好才用系统音色顶上。
  final Duration sampleWait;

  /// 每次开口的第一段用两条连接同时念，哪条先出声用哪条，另一条马上断开。
  ///
  /// 服务端给出第一块声音的时间忽快忽慢：实测单条 0.8～2.7 秒，两条取快的最慢 1.25 秒。
  /// 只多用第一段的一点免费额度。
  final bool race;
  final Future<Uint8List> Function(String asset) _loadSample;
  final String Function() _apiKey;
  final WebSocketConnector _connector;

  /// 只用来管理账号里的音色（设计、复刻、删除）。
  final QwenTts _voices;

  /// 某个角色的专属音色在后台做好时回调（角色 ID）。
  void Function(String characterId)? onPrepared;

  /// 专属音色没做成时回调（角色 ID、原因）。
  void Function(String characterId, Object error)? onPrepareFailed;

  bool _disposed = false;
  Timer? _keeper;
  DateTime _wantedAt = DateTime.now();
  _Line? _line;

  /// 陪跑的那条连接
  _Line? _spare;
  bool _spareOpening = false;
  ({String voice, Future<_Line> future})? _connecting;
  String? _lastVoice;

  /// 每个音色念台词时的语气：换音色就换连接，连上时一起交代
  final Map<String, String> _tones = {};
  Future<void> _tail = Future.value();
  final Map<String, Future<String>> _pending = {};
  final Map<String, DateTime> _failedAt = {};

  @override
  String get id => 'qwen_realtime';

  @override
  bool get available => _apiKey().trim().isNotEmpty;

  @override
  String get audioFormat => 'pcm';

  @override
  int get audioSampleRate => 24000;

  @override
  String get fallbackVoiceId => fallbackVoice;

  /// 情绪由模型按文字自己把握（官方的情绪增强默认打开），不用标签。
  @override
  String emotionTag(String? emotion) => '';

  // ---------------------------------------------------------------- 音色

  /// 这个角色备了几个声音可以挑；自定义角色是 0（按描述现做）。
  static int samplesOf(Character character) =>
      VoiceProfiles.realtimeSamples[character.id]?.length ?? 0;

  /// 现在用的是第几个声音（从 0 开始）；等于 [samplesOf] 时是按描述现做的那个。
  int choiceOf(Character character) {
    final saved = storage.getSetting<dynamic>(_choiceKey(character));
    if (saved == _designed) return samplesOf(character);
    final index =
        VoiceProfiles.realtimeSamples[character.id]?.indexOf('$saved') ?? 0;
    return index < 0 ? 0 : index; // 录音已经不在了：回到默认的
  }

  static const _designed = 'designed';

  String _choiceKey(Character character) => '${id}_choice_v2:${character.id}';

  /// 第 [index] 个声音的名字。选了哪个按名字记，换顺序、删录音都不会错位。
  static String _nameOf(Character character, int index) =>
      index < samplesOf(character)
          ? VoiceProfiles.realtimeSamples[character.id]![index]
          : _designed;

  /// 用的是现成录音，还是按描述现做的
  bool _ready(Character character) =>
      choiceOf(character) < samplesOf(character);

  /// 按描述现做过一个（挑声音时多列一项）
  bool hasDesigned(Character character) =>
      storage.getSetting<dynamic>(
          _keyOf(character, samplesOf(character))) !=
      null;

  /// 正在用哪段现成录音（素材路径）。选的是按描述现做的那个时，给默认的录音；
  /// 自定义角色没有录音，返回 null。
  String? sampleOf(Character character) {
    final samples = samplesOf(character);
    if (samples == 0) return null;
    final choice = choiceOf(character);
    return 'assets/voices/${_nameOf(character, choice < samples ? choice : 0)}.mp3';
  }

  /// 换成下一段现成录音，只改选择、不做音色。
  Future<void> useNextSample(Character character) => storage.setSetting(
      _choiceKey(character),
      _nameOf(character, (choiceOf(character) + 1) % samplesOf(character)));

  /// 换成第 [index] 个声音。做不出来就抛错，仍用原来那个。
  Future<void> choose(Character character, int index,
      {bool renew = false}) async {
    final before = _nameOf(character, choiceOf(character));
    // 后台正好在做原来那个：等它做完，免得记串
    try {
      await _pending[character.id];
    } catch (_) {
      // 原来那个没做成，不影响换成别的
    }
    await storage.setSetting(
        _choiceKey(character), _nameOf(character, index));
    if (!renew && cachedVoice(character) != null) return;
    try {
      await _prepare(character, reuse: !renew);
    } catch (_) {
      await storage.setSetting(_choiceKey(character), before);
      rethrow;
    }
  }

  /// 把还没有专属音色的都在后台做好，她们第一次开口就是自己的声音。一个个来，不挤着请求。
  Future<void> prepareAll(Iterable<Character> characters) async {
    for (final character in characters) {
      if (_disposed || !available) return;
      if (!_ready(character) || cachedVoice(character) != null) continue;
      try {
        await _start(character);
      } catch (_) {
        // 没做成的记过日志了，她说话时会再试
      }
    }
  }

  String _cacheKey(Character character) =>
      _keyOf(character, choiceOf(character));

  String _keyOf(Character character, int choice) => samplesOf(character) == 0
      ? '${id}_voice_v1:${character.id}'
      : '${id}_voice_v2:${character.id}:${_nameOf(character, choice)}';

  /// 音色是拿什么做的：现成录音是文件名，现做的是声音描述。换了就要重新做。
  String _source(Character character, VoiceProfile profile) =>
      _ready(character)
          ? 'assets/voices/${_nameOf(character, choiceOf(character))}.mp3'
          : profile.prompt;

  /// 账号里的音色名前缀。和千问语音的区分开，免得互相当成自己的。
  static String prefixOf(Character character, String source) =>
      'rt${QwenTts.voicePrefix(character.id, source).substring(2)}';

  /// 正在为这个角色做专属音色
  bool isPreparing(Character character) => _pending.containsKey(character.id);

  @override
  String? cachedVoice(Character character) {
    final cached = storage.getSetting<dynamic>(_cacheKey(character));
    final profile = VoiceProfiles.forRealtime(character);
    return cached is Map &&
            cached['prompt'] ==
                QwenTts.promptHash(_source(character, profile)) &&
            cached['voiceId'] is String
        ? cached['voiceId'] as String
        : null;
  }

  /// 预设角色几秒就能复刻好，稍等一下；自定义角色要将近一分钟，不让她干等：先用系统音色说，
  /// 做好了下一句自动换上。
  @override
  Future<String> ensureVoice(Character character) async {
    final cached = cachedVoice(character);
    if (cached != null) return cached;
    final failed = _failedAt[character.id];
    Future<void>? making = _pending[character.id];
    if (making == null &&
        (failed == null ||
            DateTime.now().difference(failed) > _prepareCooldown)) {
      making = _start(character);
    }
    if (making != null) {
      final done = making.then<void>((_) {}, onError: (Object _) {});
      if (_ready(character)) {
        await done.timeout(sampleWait, onTimeout: () {});
        return cachedVoice(character) ?? fallbackVoice;
      }
    }
    return fallbackVoice;
  }

  Future<void> _start(Character character) async {
    try {
      await _prepare(character, reuse: true);
      onPrepared?.call(character.id);
    } catch (error) {
      _failedAt[character.id] = DateTime.now();
      debugPrint('QwenRealtimeTts: voice not ready: $error');
      onPrepareFailed?.call(character.id, error);
      rethrow;
    }
  }

  @override
  Future<Uint8List?> regenerateVoice(Character character) async {
    final samples = samplesOf(character);
    if (samples > 0) {
      await choose(character, samples, renew: true);
      return null;
    }
    // 后台正好在做第一个：等它做好就是新的
    await (_pending[character.id] ?? _prepare(character, reuse: false));
    return null;
  }

  /// 预设角色拿现成的录音复刻。自定义角色分两步：先按描述设计音色，再拿它的试听录音复刻到
  /// 实时模型上（音色设计不能直接指定实时模型）。官方说明设计和复刻都不收费。
  Future<String> _prepare(Character character, {required bool reuse}) {
    return _pending.putIfAbsent(character.id, () async {
      try {
        final profile = VoiceProfiles.forRealtime(character);
        final source = _source(character, profile), key = _cacheKey(character);
        final prefix = prefixOf(character, source);
        final old = await _voices.clonedVoices(model, prefix);
        final String voiceId;
        if (reuse && old.isNotEmpty) {
          voiceId = old.first; // 换了电脑：账号里已经有了
        } else if (_ready(character)) {
          voiceId = await _voices.cloneVoice(
              await _loadSample(source), model, prefix,
              mime: 'audio/mpeg');
        } else {
          final sample = await _voices.designSample(profile, prefix);
          voiceId = await _voices.cloneVoice(sample, model, prefix);
        }
        await storage.setSetting(key, {
          'prompt': QwenTts.promptHash(source),
          'voiceId': voiceId,
        });
        await _voices.deleteVoices(old.where((id) => id != voiceId));
        _failedAt.remove(character.id);
        return voiceId;
      } finally {
        _pending.remove(character.id);
      }
    });
  }

  // ---------------------------------------------------------------- 连接

  @override
  Future<void> warmUp() async {
    final voice = _lastVoice;
    if (!available || voice == null) return;
    _wantedAt = DateTime.now();
    _keepReady();
    await _bothLines(voice);
  }

  Future<void> _bothLines(String voice) async {
    unawaited(_openSpare(voice));
    try {
      await _connect(voice);
    } catch (error) {
      debugPrint('QwenRealtimeTts: warm-up failed: $error');
    }
  }

  void _keepReady() {
    if (_disposed || _keeper != null) return;
    _keeper = Timer.periodic(keepEvery, (timer) {
      final voice = _lastVoice;
      if (voice == null ||
          !available ||
          DateTime.now().difference(_wantedAt) > _stayReady) {
        timer.cancel();
        _keeper = null;
        return;
      }
      for (final line in [_line, _spare]) {
        if (line != null && !line.busy && _fresh(line, voice)) line.keep();
      }
      // 断了的（网络闪断、电脑睡过一觉）趁没人说话补上
      unawaited(_bothLines(voice));
    });
  }

  /// 接下来多半是她说话：记下她的声音，[warmUp] 才知道该提前连哪个。
  void expect(Character character) {
    final voice = cachedVoice(character);
    if (voice == null) return;
    _lastVoice = voice;
    final tone = VoiceProfiles.forRealtime(character).tone;
    if (tone != null) _tones[voice] = tone;
  }

  static bool _fresh(_Line? line, String voice) =>
      line != null &&
      line.alive &&
      line.voice == voice &&
      DateTime.now().difference(line.lastUsed) < _keepAlive;

  Future<void> _openSpare(String voice) async {
    if (!race || _spareOpening || _disposed) return;
    final spare = _spare;
    if (spare != null) {
      if (spare.busy || _fresh(spare, voice)) return;
      _spare = null;
      spare.close();
    }
    _spareOpening = true;
    try {
      final line = await _open(voice);
      _disposed ? line.close() : _spare = line;
    } catch (error) {
      debugPrint('QwenRealtimeTts: spare line failed: $error');
    } finally {
      _spareOpening = false;
    }
  }

  /// 音色只能在连上以后设置一次，所以换音色要换一条连接。
  Future<_Line> _connect(String voice) {
    final line = _line;
    if (line != null) {
      if (line.alive &&
          line.voice == voice &&
          (line.busy ||
              DateTime.now().difference(line.lastUsed) < _keepAlive)) {
        return Future.value(line);
      }
      if (!line.busy) line.close();
    }
    final connecting = _connecting;
    if (connecting != null && connecting.voice == voice) {
      return connecting.future;
    }
    final future = _open(voice);
    final entry = (voice: voice, future: future);
    _connecting = entry;
    future.then<void>((opened) => _line = opened, onError: (Object _) {}).ignore();
    future.whenComplete(() {
      if (_connecting == entry) _connecting = null;
    }).ignore();
    return future;
  }

  Future<_Line> _open(String voice) async {
    final key = _apiKey().trim();
    if (key.isEmpty) throw const QwenTtsException('请在设置中填写阿里云百炼 API Key');
    _Line? line;
    try {
      final socket = await _connector(
              '$wsUrl?model=$model', {'Authorization': 'Bearer $key'})
          .timeout(const Duration(seconds: 10));
      line = _Line(socket, voice);
      await line.configure({
        'modalities': ['text', 'audio'],
        'voice': voice,
        'turn_detection': null,
        // 每句台词互不相干，不用带前面的
        'max_history_turns': 1,
        'instructions': '$_instructions${_tones[voice] ?? _defaultTone}',
      }).timeout(const Duration(seconds: 10));
      return line;
    } on TimeoutException {
      line?.close();
      throw const QwenTtsException('语音连接超时，请检查网络');
    } on WebSocketException catch (error) {
      debugPrint('QwenRealtimeTts: connect failed: $error');
      throw QwenTtsException(
          error.message.contains('401') || error.message.contains('403')
              ? '百炼拒绝了连接：API Key 无效，或者这个模型的免费额度用完了'
              : '连不上语音服务，请检查网络');
    } on SocketException {
      throw const QwenTtsException('连不上语音服务，请检查网络');
    } on HandshakeException {
      throw const QwenTtsException('连不上语音服务，请检查网络');
    } catch (_) {
      line?.close();
      rethrow;
    }
  }

  // ---------------------------------------------------------------- 念

  @override
  Future<SpeechSession> start(
      {required Character character, required String voice}) async {
    if (!available) throw const QwenTtsException('请在设置中填写阿里云百炼 API Key');
    _lastVoice = voice;
    final tone = VoiceProfiles.forRealtime(character).tone;
    if (tone != null) _tones[voice] = tone;
    unawaited(warmUp());
    var opening = true;
    return DoubaoSpeechSession((text, onAudio, stop) {
      final first = opening;
      opening = false;
      return _enqueue(text, voice, onAudio, stop, first: first);
    });
  }

  /// 一条连接同时只能念一句，提前合成的下一句排在后面。
  Future<void> _enqueue(String text, String voice,
      void Function(List<int> audio) onAudio, bool Function() stop,
      {required bool first}) async {
    final previous = _tail;
    final mine = Completer<void>();
    _tail = mine.future;
    try {
      await previous;
      for (var attempt = 0; attempt < 2; attempt++) {
        if (stop()) return;
        final line = await _connect(voice);
        if (stop()) return;
        final spare = _spare;
        final raced = race &&
            first &&
            attempt == 0 &&
            spare != null &&
            !spare.busy &&
            _fresh(spare, voice);
        if (await (raced
            ? _readFastest([line, spare], text, onAudio, stop)
            : _read(line, text, onAudio, stop))) {
          return;
        }
        debugPrint('QwenRealtimeTts: off script, retrying');
      }
      throw const QwenTtsException('千问实时语音没有照着念，请重试', retrySame: false);
    } finally {
      mine.complete();
      // 念到一半被打断的连接不能再用：马上补一条，下一句才不用等它连
      if (!_disposed && voice == _lastVoice && !_fresh(_line, voice)) {
        unawaited(_bothLines(voice));
      }
    }
  }

  /// 两条连接同时念同一段，先出声的那条念下去，另一条断开。
  Future<bool> _readFastest(List<_Line> lines, String text,
      void Function(List<int> audio) onAudio, bool Function() stop) async {
    _Line? winner;
    final result = Completer<bool>();
    var left = lines.length;
    Object? failure;
    for (final line in lines) {
      Object? mine;
      _read(line, text, (audio) {
        if (winner == null) {
          winner = line;
          _line = line;
          _spare = null;
        }
        if (identical(winner, line)) onAudio(audio);
      }, () => stop() || (winner != null && !identical(winner, line)))
          .then<bool>((done) => done, onError: (Object error) {
        failure = mine = error;
        return false;
      }).then((done) {
        left--;
        if (result.isCompleted) return;
        if (identical(winner, line)) {
          final error = mine;
          done || error == null
              ? result.complete(done)
              : result.completeError(error);
        } else if (winner == null && left == 0) {
          final error = failure;
          error == null || stop()
              ? result.complete(stop())
              : result.completeError(error);
        }
      });
    }
    try {
      return await result.future;
    } finally {
      final voice = lines.first.voice;
      if (_line != null && !_line!.alive) _line = null;
      if (_spare != null && !_spare!.alive) _spare = null;
      // 跑输的那条已经断开，趁她说话的工夫再备一条
      unawaited(_openSpare(voice));
    }
  }

  /// 念一句。照着念完返回 true；没照着念返回 false（这时一点声音都没放出去）。
  Future<bool> _read(_Line line, String text,
      void Function(List<int> audio) onAudio, bool Function() stop) async {
    final done = Completer<bool>();
    final said = StringBuffer();
    final held = <List<int>>[];
    var approved = false;
    var heard = false;
    var lastEvent = DateTime.now();

    void finish(bool result) {
      if (!done.isCompleted) done.complete(result);
    }

    void fail(String message) {
      if (!done.isCompleted) done.completeError(QwenTtsException(message));
    }

    void check({required bool complete}) {
      if (approved || done.isCompleted) return;
      final result = followsScript(text, said.toString(), complete: complete);
      if (result == false) finish(false);
      if (result != true) return;
      approved = true;
      held.forEach(onAudio);
      held.clear();
    }

    line.busy = true;
    line.onClosed = () => fail('语音连接中断，请重试');
    line.onEvent = (event) {
      if (done.isCompleted || stop()) return;
      lastEvent = DateTime.now();
      switch (event['type']) {
        case 'response.audio_transcript.delta':
          said.write(event['delta'] ?? '');
          check(complete: false);
        case 'response.audio_transcript.done':
          check(complete: true);
        case 'response.audio.delta':
          final data = event['delta'];
          if (data is! String || data.isEmpty) return;
          final audio = base64Decode(data);
          heard = true;
          approved ? onAudio(audio) : held.add(audio);
        case 'response.done':
          final response = event['response'];
          if (response is Map && response['status'] == 'failed') {
            fail(_messageOf(response['status_details']));
            return;
          }
          check(complete: true);
          // 偶尔说念完了却一点声音都没给：当作没念，换条连接重来，不然她会哑一句
          finish(approved && heard);
        case 'error':
          fail(_messageOf(event['error']));
      }
    };
    // 被打断时马上收手；太久没动静当作连接坏了
    final watchdog = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (stop()) {
        finish(true);
      } else if (DateTime.now().difference(lastEvent) > silenceLimit) {
        fail('语音响应超时，请重试');
      }
    });
    var clean = false;
    try {
      line
        ..send({
          'type': 'conversation.item.create',
          'item': {
            'type': 'message',
            'role': 'user',
            'content': [
              {'type': 'input_text', 'text': '【台词稿】$text'}
            ],
          },
        })
        ..send({'type': 'response.create'});
      final result = await done.future;
      clean = result && !stop();
      return result;
    } finally {
      watchdog.cancel();
      line
        ..busy = false
        ..onEvent = null
        ..onClosed = null
        ..lastUsed = DateTime.now();
      // 没念完就停下的连接里还会冒出这一句剩下的声音，不能留给下一句用
      if (!clean || !(identical(_line, line) || identical(_spare, line))) {
        line.close();
      }
    }
  }

  static String _messageOf(Object? error) {
    final text = '$error';
    debugPrint('QwenRealtimeTts: $text');
    if (isFreeTierExhausted(text)) return qwenFreeTierMessage;
    if (text.toLowerCase().contains('voice')) {
      return '这个音色暂时用不了，请在设置里重新生成音色';
    }
    return '千问实时语音返回错误，请重试';
  }

  static String _plain(String text) => text
      .replaceAll(RegExp(r'\[[a-z ]+\]'), '')
      .replaceAll(RegExp(r'[^一-鿿A-Za-z0-9]'), '')
      .toLowerCase();

  static final _interjection = RegExp('^[诶欸哎唉嗳嗨嘿喂嗯恩唔呜呣哼哈啊呀哇哦噢喔呃额]+');

  /// 模型念的 [said] 是不是照着 [script]：只对开头几个字，能容一个字的出入。
  /// 念的字还不够判断时返回 null；[complete] 表示已经念完。
  @visibleForTesting
  static bool? followsScript(String script, String said,
      {required bool complete}) {
    var expected = _plain(script);
    var actual = _plain(said);
    // 开头的语气词写法不一（“诶诶”会写成“哎哎”），后面还有话就不拿它来比
    final spoken = expected.replaceFirst(_interjection, '');
    if (spoken.isNotEmpty) {
      expected = spoken;
      actual = actual.replaceFirst(_interjection, '');
    }
    final head = min(6, expected.length);
    // 很短的句子要等念完再判断：“嗯。”后面跟着一大段，也是自己答起话来了
    if (actual.length < head || (expected.length <= 4 && !complete)) {
      return complete ? false : null;
    }
    var different = 0;
    for (var i = 0; i < head; i++) {
      if (expected[i] != actual[i]) different++;
    }
    if (complete && actual.length > expected.length * 1.5 + 4) return false;
    return different <= (head >= 5 ? 1 : 0);
  }

  void dispose() {
    _disposed = true;
    _keeper?.cancel();
    _line?.close();
    _line = null;
    _spare?.close();
    _spare = null;
    _voices.dispose();
  }
}

/// 一条连到实时模型的连接。
class _Line {
  _Line(this._socket, this.voice) {
    _socket.listen((data) {
      if (data is! String) return;
      final Object? event;
      try {
        event = jsonDecode(data);
      } catch (_) {
        return;
      }
      if (event is! Map<String, dynamic>) return;
      lastUsed = DateTime.now();
      onEvent?.call(event);
    }, onDone: _closed, onError: (Object _) => _closed(), cancelOnError: true);
  }

  final WebSocket _socket;
  final String voice;
  bool alive = true;
  bool busy = false;

  /// 最后一次收到回音或念完一句的时间
  DateTime lastUsed = DateTime.now();
  Map<String, dynamic>? _session;
  void Function(Map<String, dynamic> event)? onEvent;
  void Function()? onClosed;

  void send(Map<String, dynamic> message) {
    if (alive) {
      _socket.add(jsonEncode(message));
    } else {
      onClosed?.call();
    }
  }

  /// 告诉服务端这条还要用：重发一次设置。
  void keep() {
    final session = _session;
    if (session != null) send({'type': 'session.update', 'session': session});
  }

  Future<void> configure(Map<String, dynamic> session) {
    _session = session;
    final ready = Completer<void>();
    onClosed = () {
      if (!ready.isCompleted) {
        ready.completeError(const QwenTtsException('语音连接中断，请重试'));
      }
    };
    onEvent = (event) {
      if (ready.isCompleted) return;
      if (event['type'] == 'session.updated') ready.complete();
      if (event['type'] == 'error') {
        ready.completeError(
            QwenTtsException(QwenRealtimeTts._messageOf(event['error'])));
      }
    };
    send({'type': 'session.update', 'session': session});
    return ready.future.whenComplete(() {
      onEvent = null;
      onClosed = null;
    });
  }

  void _closed() {
    if (!alive) return;
    alive = false;
    onClosed?.call();
  }

  void close() {
    if (!alive) return;
    alive = false;
    onClosed?.call();
    _socket.close().ignore();
  }
}
