import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/character.dart';
import 'llm_provider.dart' show isFreeTierExhausted, qwenFreeTierMessage;
import 'speech_engine.dart';
import 'storage_service.dart';
import 'voice_profiles.dart';

export 'speech_engine.dart';
export 'spoken_text.dart';

class QwenTtsException extends SpeechException {
  const QwenTtsException(super.message, {super.retrySame});
}

typedef WebSocketConnector = Future<WebSocket> Function(
    String url, Map<String, String> headers);

/// 一次流式合成：文字可以分段送入，音频（MP3）边合成边从 [audio] 流出。
class QwenSpeechSession implements SpeechSession {
  QwenSpeechSession._(this._connection, this._startPayload)
      : _taskId = _uuid();

  final _QwenConnection _connection;
  final Map<String, dynamic> _startPayload;
  final String _taskId;
  final _audio = StreamController<List<int>>();
  final _ready = Completer<void>();
  final _done = Completer<void>();
  final List<String> _pending = [];
  bool _started = false;
  bool _finishRequested = false;
  bool _finishSent = false;
  bool _closed = false;

  /// 输入、输出 Token 数（合成结束后才有）。
  int inputTokens = 0;
  int outputTokens = 0;

  @override
  Stream<List<int>> get audio => _audio.stream;

  /// 第一段音频到达时完成；合成失败时以 [QwenTtsException] 结束。
  @override
  Future<void> get ready => _ready.future;

  /// 合成结束（成功、失败或取消）时完成。
  Future<void> get done => _done.future;

  void _begin() {
    _connection.send({
      'header': {
        'action': 'run-task',
        'task_id': _taskId,
        'streaming': 'duplex',
      },
      'payload': _startPayload,
    });
  }

  /// 送入一段文字。服务端自己按句切分，凑成完整的一句就开始合成。
  @override
  void addText(String text) {
    if (_closed || _finishRequested || text.isEmpty) return;
    if (_started) {
      _sendText(text);
    } else {
      _pending.add(text);
    }
  }

  /// 文字送完了：让服务端把剩下的内容合成完。
  @override
  void finish() {
    if (_closed || _finishRequested) return;
    _finishRequested = true;
    if (_started) _sendFinish();
  }

  void _sendText(String text) {
    _connection.send({
      'header': {
        'action': 'continue-task',
        'task_id': _taskId,
        'streaming': 'duplex',
      },
      'payload': {
        'input': {'text': text},
      },
    });
  }

  void _sendFinish() {
    if (_finishSent) return;
    _finishSent = true;
    _connection.send({
      'header': {
        'action': 'finish-task',
        'task_id': _taskId,
        'streaming': 'duplex',
      },
      'payload': {'input': <String, dynamic>{}},
    });
  }

  void _onBinary(List<int> data) {
    if (_closed) return;
    if (!_ready.isCompleted) _ready.complete();
    _audio.add(data);
  }

  void _onEvent(Map<String, dynamic> message) {
    final header = message['header'];
    if (header is! Map || header['task_id'] != _taskId) return;
    switch (header['event']) {
      case 'task-started':
        _started = true;
        for (final text in _pending) {
          _sendText(text);
        }
        _pending.clear();
        if (_finishRequested) _sendFinish();
      case 'task-finished':
        final usage = (message['payload'] as Map?)?['usage'];
        if (usage is Map) {
          inputTokens = (usage['input_tokens'] as num?)?.toInt() ?? 0;
          outputTokens = (usage['output_tokens'] as num?)?.toInt() ?? 0;
        }
        _close(reusable: true);
      case 'task-failed':
        debugPrint('QwenTts: task failed ${header['error_code']}: '
            '${header['error_message']}');
        _close(
            error: QwenTtsException(_friendlyError(
                '${header['error_code']}', '${header['error_message']}')));
    }
  }

  static String _friendlyError(String code, String message) {
    if (isFreeTierExhausted('$code $message')) return qwenFreeTierMessage;
    if (message.contains('voice') || message.contains('411')) {
      return '这个音色暂时用不了，请在设置里重新生成音色';
    }
    if (code.contains('Throttling')) return '语音服务繁忙，请稍后再试';
    if (code.contains('Arrearage')) return '百炼账户余额不足，请充值后再试';
    return '语音合成失败（$code），请重试';
  }

  void _close({Object? error, bool reusable = false, bool silent = false}) {
    if (_closed) return;
    _closed = true;
    if (!_ready.isCompleted) {
      _ready.completeError(error ?? const QwenTtsException('没有可朗读的内容'));
      // 没有人等 ready 时不要变成未处理的异步错误
      _ready.future.ignore();
    } else if (error != null && !silent) {
      _audio.addError(error);
    }
    _audio.close();
    if (!_done.isCompleted) _done.complete();
    _connection.release(this, reusable: reusable);
  }

  /// 取消：不再要后面的音频。连接会被关掉（服务端随之停止合成）。
  @override
  Future<void> cancel() async {
    _close(error: const QwenTtsException('语音已取消'), silent: true);
  }

  static String _uuid() {
    final random = Random.secure();
    String hex(int length) => List.generate(
        length, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }
}

/// 一条 WebSocket 连接。任务结束后保留一小会儿，下一句话直接复用，省掉握手时间
/// （实测握手要 0.6~4 秒，是出声慢的主要来源）。
class _QwenConnection {
  _QwenConnection(this._socket, this._onClosed) {
    _socket.listen(_onData, onDone: _onSocketDone, onError: (Object error) {
      debugPrint('QwenTts: socket error $error');
      _onSocketDone();
    }, cancelOnError: true);
  }

  final WebSocket _socket;
  final void Function(_QwenConnection) _onClosed;
  QwenSpeechSession? _session;
  bool alive = true;
  DateTime lastUsed = DateTime.now();

  bool get idle => alive && _session == null;

  void attach(QwenSpeechSession session) => _session = session;

  void send(Map<String, dynamic> message) {
    if (!alive) return;
    try {
      _socket.add(jsonEncode(message));
    } catch (error) {
      debugPrint('QwenTts: send failed $error');
      _onSocketDone();
    }
  }

  void _onData(dynamic data) {
    final session = _session;
    if (session == null) return;
    if (data is List<int>) {
      session._onBinary(data);
    } else if (data is String) {
      try {
        session._onEvent(jsonDecode(data) as Map<String, dynamic>);
      } catch (error) {
        debugPrint('QwenTts: bad event $error');
      }
    }
  }

  void _onSocketDone() {
    if (!alive) return;
    alive = false;
    final session = _session;
    _session = null;
    session?._close(error: const QwenTtsException('语音连接中断，请重试'));
    _onClosed(this);
  }

  void release(QwenSpeechSession session, {required bool reusable}) {
    if (!identical(_session, session)) return;
    _session = null;
    lastUsed = DateTime.now();
    if (!reusable) close();
  }

  void close() {
    if (!alive) return;
    alive = false;
    _session = null;
    _socket.close().catchError((Object _) {});
    _onClosed(this);
  }
}

/// 千问语音（阿里云百炼 Qwen-Audio-TTS）：为角色创建专属音色，并做流式语音合成。
///
/// 协议按官方文档《Qwen-Audio-TTS WebSocket API》《声音设计 API 参考》实现，
/// 2026-11-11 用真实接口验证过。
class QwenTts implements SpeechEngine {
  QwenTts({
    required this.storage,
    required String Function() apiKey,
    http.Client? client,
    WebSocketConnector? connector,
    this.httpBase = 'https://dashscope.aliyuncs.com',
    this.wsUrl = 'wss://dashscope.aliyuncs.com/api-ws/v1/inference',
    this.autoIterations = 2,
    this.cleanupDelay = const Duration(seconds: 30),
    this.modelId = model,
  })  : _apiKey = apiKey,
        _client = client ?? http.Client(),
        _connector = connector ??
            ((url, headers) => WebSocket.connect(url, headers: headers));

  static const model = 'qwen-audio-3.1-tts-flash';

  /// 精品音色版：音质更好，贵一些。
  static const plusModel = 'qwen-audio-3.1-tts-plus';

  /// 这个实例用的模型。专属音色和模型绑定（官方：后续合成必须使用同一模型），
  /// 所以两个模型各记各的音色。
  final String modelId;

  /// 专属音色创建失败时临时顶上的系统音色（官方音色列表里的“龙安欢”）。
  static const fallbackVoice = 'longanhuan_v3.1';

  /// 服务端空闲 60 秒会断开连接，留一点余量。
  static const _keepAlive = Duration(seconds: 45);

  final StorageService storage;
  final String Function() _apiKey;
  final http.Client _client;
  final WebSocketConnector _connector;
  final String httpBase;
  final String wsUrl;

  /// 新生成的音色默认在后台再重新生成几次，用最后一次的。同一段描述每次生成的
  /// 声音都不一样，用户实测每个角色重试两三次效果最好（2026-11-13）。
  /// 只对自动生成的音色做；用户手动“重新生成”就只生成一次。
  final int autoIterations;

  /// 后台迭代完以后，过这么久再删掉中间生成的音色（免得正在念的那句用的音色被删）。
  final Duration cleanupDelay;

  /// 正在后台迭代的角色
  final Set<String> _refining = {};

  /// 这个角色的音色是不是还在后台迭代
  bool isRefining(Character character) => _refining.contains(character.id);

  /// 后台每迭代出一个新音色时回调（角色 ID、第几次）
  void Function(String characterId, int iteration)? onRefined;

  _QwenConnection? _warm;
  Future<_QwenConnection>? _connecting;
  final Map<String, Future<String>> _pendingVoices = {};

  @override
  String get id => modelId == plusModel ? 'qwen_plus' : 'qwen';

  @override
  bool get available => _apiKey().trim().isNotEmpty;

  @override
  String get fallbackVoiceId => fallbackVoice;

  /// 合成出来的音频格式：'pcm'（16 位小端单声道，播放器收到第一块就出声）或 'mp3'。
  @override
  String audioFormat = 'pcm';

  @override
  int get audioSampleRate => 24000;

  // ---------------------------------------------------------------- 音色

  String _cacheKey(String characterId) => modelId == plusModel
      ? 'qwen_plus_voice_v1:$characterId'
      : 'qwen_voice_v1:$characterId';

  static String _fnv(String text) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(text)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// 由描述算出来的音色名前缀：'ag' + FNV-1a(角色ID|声音描述) 的 8 位十六进制
  /// （接口限制 10 个字符）。描述一改，前缀就变。自定义角色用它。
  static String voicePrefix(String characterId, String prompt) =>
      'ag${_fnv('$characterId|$prompt')}';

  /// 这个角色的音色名前缀：预设角色用设定里写死的（wenrou、qingmei…），
  /// 自定义角色由描述算出来。
  static String prefixOf(Character character, VoiceProfile profile) =>
      profile.prefix ?? voicePrefix(character.id, profile.prompt);

  /// 声音描述的指纹：前缀固定的角色靠它判断“描述改过了，得重新生成”。
  static String promptHash(String prompt) => _fnv(prompt);

  /// 这个角色当前记下的专属音色 ID；还没创建过、或声音描述改过时为 null。
  @override
  String? cachedVoice(Character character) {
    final profile = VoiceProfiles.forCharacter(character);
    final cached = storage.getSetting<dynamic>(_cacheKey(character.id));
    if (cached is Map &&
        cached['prefix'] == prefixOf(character, profile) &&
        cached['prompt'] == promptHash(profile.prompt) &&
        cached['voiceId'] is String) {
      return cached['voiceId'] as String;
    }
    return null;
  }

  /// [iterations] 是这个音色是第几次生成的；早于这个功能记下的音色没有这一项，
  /// 当作已经迭代完（那些是用户自己挑过的）。
  Future<void> _remember(
          Character character, VoiceProfile profile, String voiceId,
          {int? iterations}) =>
      storage.setSetting(_cacheKey(character.id), {
        'prefix': prefixOf(character, profile),
        'prompt': promptHash(profile.prompt),
        'voiceId': voiceId,
        'iterations': iterations ?? autoIterations + 1,
      });

  /// 还要在后台迭代时，开始迭代（同一个角色同时只跑一份）。
  void _scheduleRefine(Character character) {
    if (autoIterations <= 0 || _refining.contains(character.id)) return;
    final cached = storage.getSetting<dynamic>(_cacheKey(character.id));
    final done = cached is Map ? cached['iterations'] : null;
    if (done is! int || done > autoIterations) return;
    _refining.add(character.id);
    unawaited(_refine(character).whenComplete(() {
      _refining.remove(character.id);
    }));
  }

  Future<void> _refine(Character character) async {
    final profile = VoiceProfiles.forCharacter(character);
    final prefix = prefixOf(character, profile);
    try {
      for (;;) {
        final cached = storage.getSetting<dynamic>(_cacheKey(character.id));
        final done = cached is Map ? cached['iterations'] : null;
        // 描述改了、被手动重新生成了（次数记满）都不再继续
        if (done is! int || done > autoIterations || cachedVoice(character) == null) {
          break;
        }
        final before = cached['voiceId'];
        final created = await _createVoice(profile, prefix);
        final now = storage.getSetting<dynamic>(_cacheKey(character.id));
        if (now is! Map || now['voiceId'] != before) {
          // 生成的工夫里用户手动换了音色：这个不要了
          await _deleteVoices([created.voiceId]);
          return;
        }
        await _remember(character, profile, created.voiceId,
            iterations: done + 1);
        debugPrint('QwenTts: ${character.id} voice iteration ${done + 1}');
        onRefined?.call(character.id, done + 1);
      }
      // 中间生成的那几个过一会儿再删
      await Future<void>.delayed(cleanupDelay);
      final keep = cachedVoice(character);
      if (keep == null) return;
      final all = await _listVoices(prefix, onlyUsable: false);
      await _deleteVoices(all.where((voiceId) => voiceId != keep));
    } catch (error) {
      debugPrint('QwenTts: background voice iteration failed: $error');
    }
  }

  // 下面四个给实时语音（QwenRealtimeTts）用：它的音色要先设计、再复刻到实时模型上。

  /// 按 [profile] 设计一次音色，只要试听录音（WAV），设计出来的音色本身随后删掉。
  /// 复刻要求录音不短于 10 秒，所以把这个角色会说的几句话连起来念。
  Future<Uint8List> designSample(VoiceProfile profile, String prefix) async {
    var text = profile.designText ?? profile.lines.join();
    if (text.length < 60) text = '$text我在这儿呢，今天过得怎么样？慢慢跟我说，我都想听。';
    if (text.length > 200) text = text.substring(0, 200);
    final created = await _createVoice(profile, prefix,
        previewText: text, timeout: const Duration(seconds: 120));
    unawaited(_deleteVoices([created.voiceId]));
    final preview = created.preview;
    if (preview == null) throw const QwenTtsException('音色创建失败，请稍后重试');
    return preview;
  }

  /// 用一段录音给 [targetModel] 复刻音色，返回音色 ID。[mime] 是录音的格式。
  Future<String> cloneVoice(
      Uint8List sample, String targetModel, String prefix,
      {String mime = 'audio/wav'}) async {
    final data = await _customization({
      'model': 'voice-enrollment',
      'input': {
        'action': 'create_voice',
        'target_model': targetModel,
        'prefix': prefix,
        'audio': 'data:$mime;base64,${base64Encode(sample)}',
        'language_hints': ['zh'],
      },
    });
    final output = data['output'];
    final voiceId = output is Map ? output['voice_id'] : null;
    if (voiceId is! String || voiceId.isEmpty) {
      throw const QwenTtsException('音色创建失败，请稍后重试');
    }
    return voiceId;
  }

  /// 账号里给 [targetModel] 复刻过、能用的音色。
  Future<List<String>> clonedVoices(String targetModel, String prefix) =>
      _listVoices(prefix, start: '$targetModel-$prefix-');

  Future<void> deleteVoices(Iterable<String> voiceIds) =>
      _deleteVoices(voiceIds);

  Future<void> _deleteVoices(Iterable<String> voiceIds) async {
    for (final voiceId in voiceIds) {
      try {
        await _customization({
          'model': 'voice-enrollment',
          'input': {'action': 'delete_voice', 'voice_id': voiceId},
        });
      } catch (error) {
        debugPrint('QwenTts: delete old voice failed: $error');
      }
    }
  }

  /// 取这个角色的专属音色，没有就创建。本机记过就直接用；
  /// 换了电脑但账号里已有这个前缀的音色时，会找回来接着用。
  /// 本机记的是同一个前缀、但声音描述已经改过时，重新生成并删掉旧的。
  @override
  Future<String> ensureVoice(Character character) {
    final cached = cachedVoice(character);
    if (cached != null) {
      // 上次没迭代完就退出了：接着在后台迭代
      _scheduleRefine(character);
      return Future.value(cached);
    }
    final profile = VoiceProfiles.forCharacter(character);
    final prefix = prefixOf(character, profile);
    return _pendingVoices.putIfAbsent(prefix, () async {
      try {
        final remembered = storage.getSetting<dynamic>(_cacheKey(character.id));
        final outdated = remembered is Map && remembered['prefix'] == prefix;
        final existing =
            await _listVoices(prefix, onlyUsable: !outdated);
        final String voiceId;
        if (!outdated && existing.isNotEmpty) {
          // 账号里已经有（换了电脑）：那是用过的音色，不再迭代
          voiceId = existing.first;
          await _remember(character, profile, voiceId);
        } else {
          voiceId = (await _createVoice(profile, prefix)).voiceId;
          if (outdated) await _deleteVoices(existing);
          // 先用第一次生成的，后台再迭代
          await _remember(character, profile, voiceId, iterations: 1);
          _scheduleRefine(character);
        }
        return voiceId;
      } finally {
        _pendingVoices.remove(prefix);
      }
    });
  }

  /// 重新生成这个角色的音色（同一段描述每次生成的声音都不太一样）。
  /// 返回新音色的试听音频（WAV）。旧音色会从账号里删掉。
  @override
  Future<Uint8List?> regenerateVoice(Character character) async {
    final profile = VoiceProfiles.forCharacter(character);
    final prefix = prefixOf(character, profile);
    final old = await _listVoices(prefix, onlyUsable: false);
    final created = await _createVoice(profile, prefix);
    await _remember(character, profile, created.voiceId);
    await _deleteVoices(old);
    return created.preview;
  }

  Future<List<String>> _listVoices(String prefix,
      {bool onlyUsable = true, String? start}) async {
    final data = await _customization({
      'model': 'voice-enrollment',
      'input': {
        'action': 'list_voice',
        'prefix': prefix,
        'page_size': 20,
        'page_index': 0,
      },
    });
    final list = (data['output'] as Map?)?['voice_list'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map &&
            item['voice_id'] is String &&
            (item['voice_id'] as String)
                .startsWith(start ?? '$modelId-vd-$prefix-') &&
            (!onlyUsable || item['status'] == 'OK'))
          item['voice_id'] as String,
    ];
  }

  Future<({String voiceId, Uint8List? preview})> _createVoice(
      VoiceProfile profile, String prefix,
      {String? previewText,
      Duration timeout = const Duration(seconds: 40)}) async {
    final data = await _customization({
      'model': 'voice-enrollment',
      'input': {
        'action': 'create_voice',
        'target_model': modelId,
        'voice_prompt': profile.prompt,
        'preview_text': previewText ?? profile.previewText,
        'prefix': prefix,
        'language_hints': ['zh'],
      },
      'parameters': {'sample_rate': 24000, 'response_format': 'wav'},
    }, timeout: timeout);
    final output = data['output'];
    final voiceId = output is Map ? output['voice_id'] : null;
    if (voiceId is! String || voiceId.isEmpty) {
      throw const QwenTtsException('音色创建失败，请稍后重试');
    }
    final encoded = (output as Map)['preview_audio'] is Map
        ? (output['preview_audio'] as Map)['data']
        : null;
    Uint8List? preview;
    if (encoded is String && encoded.isNotEmpty) {
      try {
        preview = base64Decode(encoded);
      } catch (_) {
        // 试听音频坏了不影响音色本身
      }
    }
    return (voiceId: voiceId, preview: preview);
  }

  Future<Map<String, dynamic>> _customization(Map<String, dynamic> body,
      {Duration timeout = const Duration(seconds: 40)}) async {
    final key = _apiKey().trim();
    if (key.isEmpty) throw const QwenTtsException('请在设置中填写阿里云百炼 API Key');
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$httpBase/api/v1/services/audio/tts/customization'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const QwenTtsException('音色服务响应超时，请重试');
    } on http.ClientException {
      throw const QwenTtsException('连不上音色服务，请检查网络');
    } on SocketException {
      throw const QwenTtsException('连不上音色服务，请检查网络');
    } on HandshakeException {
      throw const QwenTtsException('连不上音色服务，请检查网络');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const QwenTtsException('百炼 API Key 无效或没有权限，请在设置中检查');
    }
    if (response.statusCode != 200) {
      debugPrint('QwenTts: customization HTTP ${response.statusCode}');
      throw QwenTtsException('音色服务返回错误（${response.statusCode}），请重试');
    }
    return jsonDecode(utf8.decode(response.bodyBytes, allowMalformed: true))
        as Map<String, dynamic>;
  }

  // ---------------------------------------------------------------- 合成

  /// 把不同情绪映射成模型的情感标签（写在这句话最前面，不会被读出来）。
  /// 只标三种强情绪；其余的交给模型按文字内容自己把握，免得演过头。
  @override
  String emotionTag(String? emotion) => switch (emotion) {
        'sad' => '[sad]',
        'angry' => '[angry]',
        'surprised' => '[amazed]',
        _ => '',
      };

  /// 提前把连接建好（用户开始打字或开始说话时调用），失败不报错。
  @override
  Future<void> warmUp() async {
    if (!available) return;
    try {
      await _connection();
    } catch (error) {
      debugPrint('QwenTts: warm-up failed: $error');
    }
  }

  Future<_QwenConnection> _connection() async {
    final warm = _warm;
    if (warm != null &&
        warm.idle &&
        DateTime.now().difference(warm.lastUsed) < _keepAlive) {
      return warm;
    }
    if (warm != null && warm.idle) warm.close();
    final pending = _connecting;
    if (pending != null) return pending;
    final key = _apiKey().trim();
    if (key.isEmpty) throw const QwenTtsException('请在设置中填写阿里云百炼 API Key');
    final future = () async {
      try {
        final socket = await _connector(wsUrl, {'Authorization': 'Bearer $key'})
            .timeout(const Duration(seconds: 10));
        final connection = _QwenConnection(socket, (closed) {
          if (identical(_warm, closed)) _warm = null;
        });
        _warm = connection;
        return connection;
      } on TimeoutException {
        throw const QwenTtsException('语音连接超时，请检查网络');
      } on WebSocketException catch (error) {
        debugPrint('QwenTts: connect failed: $error');
        throw QwenTtsException(error.message.contains('401') ||
                error.message.contains('403')
            ? '百炼 API Key 无效或没有权限，请在设置中检查'
            : '连不上语音服务，请检查网络');
      } on SocketException {
        throw const QwenTtsException('连不上语音服务，请检查网络');
      } on HandshakeException {
        throw const QwenTtsException('连不上语音服务，请检查网络');
      }
    }();
    _connecting = future;
    try {
      return await future;
    } finally {
      _connecting = null;
    }
  }

  /// 开始一次流式合成。[voice] 是音色 ID，[rate] 是语速倍率（0.5~2.0）；
  /// [instruction] 用自然语言描述语种和说话方式（官方文档「实时语音合成 · 指令控制」：
  /// 本模型的系统音色、复刻音色和设计音色都支持），不会被念出来。
  Future<QwenSpeechSession> open(
      {required String voice, double rate = 1.0, String? instruction}) async {
    var connection = await _connection();
    if (!connection.idle) {
      // 上一句还没结束（比如被打断）：关掉它，另起一条连接
      connection.close();
      connection = await _connection();
    }
    final session = QwenSpeechSession._(connection, {
      'task_group': 'audio',
      'task': 'tts',
      'function': 'SpeechSynthesizer',
      'model': modelId,
      'parameters': {
        'text_type': 'PlainText',
        'voice': voice,
        'format': audioFormat,
        'sample_rate': audioSampleRate,
        if (audioFormat == 'mp3') 'bit_rate': 64,
        'volume': 50,
        'rate': rate.clamp(0.5, 2.0),
        'pitch': 1.0,
        if (instruction != null && instruction.trim().isNotEmpty)
          'instruction': instruction.trim(),
      },
      'input': <String, dynamic>{},
    });
    connection.attach(session);
    session._begin();
    return session;
  }

  @override
  Future<SpeechSession> start(
          {required Character character, required String voice}) =>
      open(voice: voice, rate: VoiceProfiles.forCharacter(character).rate);

  void dispose() {
    _warm?.close();
    _warm = null;
  }
}
