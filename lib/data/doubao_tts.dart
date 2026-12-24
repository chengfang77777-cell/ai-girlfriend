import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/character.dart';
import 'speech_engine.dart';
import 'storage_service.dart';
import 'voice_profiles.dart';

class DoubaoTtsException extends SpeechException {
  const DoubaoTtsException(super.message);
}

/// 把一串首尾相接的 JSON 对象（HTTP Chunked 一块一块到达）拆成一个个完整的对象。
class JsonObjectSplitter {
  final StringBuffer _pending = StringBuffer();
  int _depth = 0;
  bool _inString = false;
  bool _escaped = false;

  /// 喂入新到的一段文字，返回这一段里凑完整的对象（原文）。
  List<String> add(String chunk) {
    final complete = <String>[];
    for (var i = 0; i < chunk.length; i++) {
      final char = chunk[i];
      if (_depth == 0 && char != '{') continue; // 对象之间的换行、空白
      _pending.write(char);
      if (_inString) {
        if (_escaped) {
          _escaped = false;
        } else if (char == r'\') {
          _escaped = true;
        } else if (char == '"') {
          _inString = false;
        }
        continue;
      }
      if (char == '"') {
        _inString = true;
      } else if (char == '{') {
        _depth++;
      } else if (char == '}') {
        _depth--;
        if (_depth == 0) {
          complete.add(_pending.toString());
          _pending.clear();
        }
      }
    }
    return complete;
  }
}

/// 合成一小段文字：音频（MP3）通过 [onAudio] 一块一块交出来。
typedef DoubaoSynthesizer = Future<void> Function(
    String text, void Function(List<int> audio) onAudio, bool Function() stop);

/// 第一段话写到逗号、已经有这么多个能念的字时就先送去合成，提供更充足的首段缓冲，避免紧接下一句前断档。
const doubaoFirstClauseChars = 10;

class _DoubaoPrefetch {
  final List<List<int>> chunks = [];
  bool forwardToAudio = false;
  Object? error;
  late final Future<void> future;
}

/// 豆包语音的一句话。单向流式接口要一次交齐整段文字，所以这里按句子攒文字：
/// 当前段在合成或播放时，在后台提前预取下一整句，消除句间卡顿并严格按序输出。
class DoubaoSpeechSession implements SpeechSession {
  DoubaoSpeechSession(this._synthesize);

  final DoubaoSynthesizer _synthesize;
  final _audio = StreamController<List<int>>();
  final _ready = Completer<void>();
  final _buffer = StringBuffer();
  final List<String> _queue = [];
  bool _finished = false;
  bool _closed = false;
  bool _working = false;
  bool _prefetchScheduled = false;
  _DoubaoPrefetch? _prefetch;

  static final _sentenceEnd = RegExp(r'[。！？!?…～；;\n]');
  static final _clauseEnd = RegExp(r'[，,、：:]');
  static final _speakable = RegExp(r'[一-鿿A-Za-z0-9]');

  /// 已经送出去合成的段数（第一段可以在逗号处切，后面按整句切）
  int _pieces = 0;

  @override
  Stream<List<int>> get audio => _audio.stream;

  @override
  Future<void> get ready => _ready.future;

  @override
  void addText(String text) {
    if (_closed || _finished || text.isEmpty) return;
    _buffer.write(text);
    _cut(all: false);
    if (_working) {
      _schedulePrefetch();
    } else {
      unawaited(_pump());
    }
  }

  @override
  void finish() {
    if (_closed || _finished) return;
    _finished = true;
    _cut(all: true);
    if (_working) {
      _schedulePrefetch();
    } else {
      unawaited(_pump());
    }
  }

  void _schedulePrefetch() {
    if (!_working ||
        _closed ||
        _prefetch != null ||
        _queue.isEmpty ||
        _prefetchScheduled) {
      return;
    }
    _prefetchScheduled = true;
    // Defer via microtask so synchronous batches in the same turn coalesce into one request.
    scheduleMicrotask(() {
      _prefetchScheduled = false;
      if (!_working || _closed || _prefetch != null || _queue.isEmpty) return;
      final text = _queue.join();
      _queue.clear();
      final task = _DoubaoPrefetch();
      _prefetch = task;
      task.future = _synthesize(text, (audio) {
        if (_closed) return;
        if (task.forwardToAudio) {
          if (!_ready.isCompleted) _ready.complete();
          _audio.add(audio);
        } else {
          task.chunks.add(audio);
        }
      }, () => _closed).catchError((Object error) {
        task.error = error;
      });
    });
  }

  /// 把攒够的整句从缓冲里切出来排队；[all] 为 true 时剩下的半句也一起送。
  void _cut({required bool all}) {
    final text = _buffer.toString();
    var end = all ? text.length : text.lastIndexOf(_sentenceEnd) + 1;
    if (end <= 0 && _pieces == 0) {
      // 还一段都没送：写到逗号、前面够长就先念这半句，她能早一点出声
      final comma = text.lastIndexOf(_clauseEnd) + 1;
      if (comma > 0 &&
          _speakable.allMatches(text.substring(0, comma)).length >=
              doubaoFirstClauseChars) {
        end = comma;
      }
    }
    // 连在一起的标点（……、？～）不要从中间切开
    while (end > 0 &&
        end < text.length &&
        _sentenceEnd.hasMatch(text[end])) {
      end++;
    }
    if (end <= 0) return;
    final piece = text.substring(0, end);
    _buffer
      ..clear()
      ..write(text.substring(end));
    if (_speakable.hasMatch(piece)) {
      _queue.add(piece.trim());
      _pieces++;
    }
  }

  Future<void> _pump() async {
    if (_working || _closed) return;
    _working = true;
    try {
      while (!_closed && (_queue.isNotEmpty || _prefetch != null)) {
        final prefetched = _prefetch;
        if (prefetched != null) {
          _prefetch = null;
          // If more sentences queued while prefetched was running, overlap the next one now.
          if (_queue.isNotEmpty) _schedulePrefetch();
          for (final chunk in prefetched.chunks) {
            if (_closed) break;
            if (!_ready.isCompleted) _ready.complete();
            _audio.add(chunk);
          }
          prefetched.chunks.clear();
          prefetched.forwardToAudio = true;
          await prefetched.future;
          if (prefetched.error != null) throw prefetched.error!;
          continue;
        }
        // 等上一段合成的工夫里又攒了几句：合成一次发出去
        final text = _queue.join();
        _queue.clear();
        await _synthesize(text, (audio) {
          if (_closed) return;
          if (!_ready.isCompleted) _ready.complete();
          _audio.add(audio);
        }, () => _closed);
      }
    } catch (error) {
      debugPrint('DoubaoTts: synthesis failed: $error');
      _close(
          error: error is SpeechException
              ? error
              : const DoubaoTtsException('豆包语音合成失败，请重试'));
      return;
    } finally {
      _working = false;
    }
    if (_finished && _queue.isEmpty && _prefetch == null) _close();
  }

  void _close({Object? error, bool silent = false}) {
    if (_closed) return;
    _closed = true;
    if (!_ready.isCompleted) {
      _ready.completeError(error ?? const DoubaoTtsException('没有可朗读的内容'));
      // 没有人等 ready 时不要变成未处理的异步错误
      _ready.future.ignore();
    } else if (error != null && !silent) {
      _audio.addError(error);
    }
    _audio.close();
  }

  @override
  Future<void> cancel() async {
    _close(error: const DoubaoTtsException('语音已取消'), silent: true);
  }
}

/// 豆包语音（火山引擎）：语音合成 2.0 + 音色设计。
///
/// 协议按官方文档实现（2026-11-12 核对）：
/// - 《HTTP Chunked/SSE 单向流式-V3》 `POST /api/v3/tts/unidirectional`
/// - 《音色设计》 `POST /api/v3/tts/voice_design`
/// - 《音色查询》 `POST /api/v3/tts/get_voice`
///
/// 鉴权用豆包语音控制台「API 管理」里的 API Key（请求头 `X-Api-Key`）。
/// 火山方舟的密钥在这里无效（实测返回 401 Invalid X-Api-Key）。
///
/// 音色设计要占用控制台里的“音色槽位”（S_ 开头的音色 ID），接口不能自己申请槽位，
/// 所以槽位 ID 由用户在设置里填。没有空槽位时，用音色列表里现成的 2.0 音色顶上。
///
/// **注意：写这段代码时手上没有可用的豆包语音密钥，没有用真实接口验证过。**
class DoubaoTts implements SpeechEngine {
  DoubaoTts({
    required this.storage,
    required String Function() apiKey,
    http.Client? client,
    this.base = 'https://openspeech.bytedance.com',
    this.pollInterval = const Duration(seconds: 2),
  })  : _apiKey = apiKey,
        // 服务端连接保活 1 分钟；Dart 默认空闲 15 秒就关，下一句又要重新握手（约 0.5 秒）
        _client = client ??
            IOClient(HttpClient()..idleTimeout = const Duration(seconds: 55));

  final StorageService storage;
  final String Function() _apiKey;
  final http.Client _client;
  final String base;
  final Duration pollInterval;

  /// 用户在设置里填的音色槽位 ID 列表。
  static const slotsKey = 'doubao_voice_slots';

  /// 语音合成 2.0 的现成音色用这个资源，设计 / 复刻出来的音色用下面那个。
  static const presetResource = 'seed-tts-2.0';
  static const designedResource = 'seed-icl-2.0';

  /// 音色设计的文本提示词上限（官方文档：200 字）。
  static const maxPromptChars = 200;

  /// 没有槽位时各预设角色用的现成音色（官方音色列表里的 2.0 音色，按名字挑的，
  /// 没有试听核对过）。
  static const Map<String, String> presetVoices = {
    'preset_01': 'zh_female_wenrouxiaoya_uranus_bigtts', // 温柔小雅 2.0
    'preset_02': 'zh_female_linjianvhai_uranus_bigtts', // 邻家女孩 2.0
    'preset_03': 'zh_female_sajiaoxuemei_uranus_bigtts', // 撒娇学妹 2.0
    'preset_04': 'zh_female_zhixingnv_uranus_bigtts', // 知性女声 2.0
    'preset_05': 'zh_female_mengyatou_uranus_bigtts', // 萌丫头 2.0
    'preset_06': 'zh_female_qingchezizi_uranus_bigtts', // 清澈梓梓 2.0
    'preset_07': 'zh_female_wenroushunv_uranus_bigtts', // 温柔淑女 2.0
  };

  /// 柔美女友 2.0
  static const defaultVoice = 'zh_female_roumeinvyou_uranus_bigtts';

  /// 合成出来的音频格式：PCM 不用解码、播放器收到第一块就能出声。
  @override
  String audioFormat = 'pcm';
  static const sampleRate = 24000;

  @override
  int get audioSampleRate => sampleRate;

  /// 现成音色合成时带的语音指令（官方文档 `additions.context_texts`，不计费、不会被念出来）。
  static const softInstruction = '你可以用轻柔放松、像面对面闲聊一样的语气说话吗？';

  final Map<String, Future<String>> _pendingVoices = {};

  @override
  String get id => 'doubao';

  @override
  bool get available => _apiKey().trim().isNotEmpty;

  @override
  String get fallbackVoiceId => defaultVoice;

  @override
  String emotionTag(String? emotion) => '';

  /// 最近一次和服务端通信的时间（连接还活着的话下一句不用重新握手）。
  DateTime? _lastUsed;
  Future<void>? _warming;

  /// 提前把连接建好：她开始准备回复时调用，语言模型写第一句的工夫里把握手做完。
  @override
  Future<void> warmUp() {
    if (!available) return Future.value();
    final last = _lastUsed;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 45)) {
      return Future.value();
    }
    return _warming ??= () async {
      try {
        // 任意一个请求都能把连接留在连接池里；根路径不计费、马上返回
        await _client
            .get(Uri.parse('$base/'))
            .timeout(const Duration(seconds: 5));
        _lastUsed = DateTime.now();
      } catch (error) {
        debugPrint('DoubaoTts: warm-up failed: $error');
      } finally {
        _warming = null;
      }
    }();
  }

  // ---------------------------------------------------------------- 音色

  static String _cacheKey(String characterId) =>
      'doubao_voice_v1:$characterId';

  static String _fnv(String text) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(text)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  /// 把用户输入的“S_aaa, S_bbb”整理成槽位 ID 列表。
  static List<String> parseSlots(String text) {
    final result = <String>[];
    for (final part in text.split(RegExp(r'[,，;；\s]+'))) {
      final slot = part.trim();
      if (slot.isNotEmpty && !result.contains(slot)) result.add(slot);
    }
    return result;
  }

  List<String> get slots {
    final value = storage.getSetting<dynamic>(slotsKey);
    return value is List ? value.whereType<String>().toList() : const [];
  }

  Future<void> saveSlots(List<String> value) =>
      storage.setSetting(slotsKey, value);

  /// 没有槽位时这个角色用的现成音色。
  String presetVoice(Character character) =>
      presetVoices[character.id] ?? defaultVoice;

  Map<dynamic, dynamic>? _assignment(String characterId) {
    final value = storage.getSetting<dynamic>(_cacheKey(characterId));
    return value is Map ? value : null;
  }

  /// 这个角色已经设计好的专属音色；还没设计、描述改过、或槽位被拿掉时为 null。
  String? designedVoice(Character character) {
    final assignment = _assignment(character.id);
    final speaker = assignment?['speaker'];
    if (speaker is String &&
        slots.contains(speaker) &&
        assignment?['prompt'] ==
            _fnv(VoiceProfiles.forCharacter(character).prompt)) {
      return speaker;
    }
    return null;
  }

  /// 不用联网就能确定的音色：设计好的专属音色；或者没有空槽位、只能用现成音色时
  /// 的那个现成音色。为 null 表示这次要先设计音色（会慢一些）。
  @override
  String? cachedVoice(Character character) {
    final designed = designedVoice(character);
    if (designed != null) return designed;
    if (_slotFor(character, _otherCharacters(character)) == null) {
      return presetVoice(character);
    }
    return null;
  }

  /// 给这个角色找一个槽位：原来占着的优先，否则找一个别的角色没占的。
  String? _slotFor(Character character, Iterable<String> otherCharacterIds) {
    final available = slots;
    if (available.isEmpty) return null;
    final mine = _assignment(character.id)?['speaker'];
    if (mine is String && available.contains(mine)) return mine;
    final taken = <String>{
      for (final id in otherCharacterIds)
        if (_assignment(id)?['speaker'] case final String speaker) speaker,
    };
    for (final slot in available) {
      if (!taken.contains(slot)) return slot;
    }
    return null;
  }

  Iterable<String> _otherCharacters(Character character) {
    final ids = <String>{...VoiceProfiles.presets.keys};
    try {
      ids.addAll(storage.getAllCharacters().map((c) => c.id));
    } catch (_) {}
    ids.remove(character.id);
    return ids;
  }

  /// 取这个角色的音色：设计过就直接用；有空槽位就按声音描述设计一个；
  /// 没有槽位时用现成音色。
  @override
  Future<String> ensureVoice(Character character) {
    final cached = cachedVoice(character);
    if (cached != null) return Future.value(cached);
    final slot = _slotFor(character, _otherCharacters(character));
    if (slot == null) return Future.value(presetVoice(character));
    return _pendingVoices.putIfAbsent(character.id, () async {
      try {
        await _design(character, slot);
        return slot;
      } finally {
        _pendingVoices.remove(character.id);
      }
    });
  }

  @override
  Future<Uint8List?> regenerateVoice(Character character) async {
    final slot = _slotFor(character, _otherCharacters(character));
    if (slot == null) {
      throw const DoubaoTtsException(
          '没有空的音色槽位：请在设置里填上豆包语音控制台「音色库 - 我的音色」里的音色 ID');
    }
    await _design(character, slot);
    return null;
  }

  Future<void> _design(Character character, String slot) async {
    final profile = VoiceProfiles.forCharacter(character);
    final prompt = profile.prompt.length > maxPromptChars
        ? profile.prompt.substring(0, maxPromptChars)
        : profile.prompt;
    var data = await _post('/api/v3/tts/voice_design', {
      'speaker_id': slot,
      'text': profile.previewText,
      'prompt': {'text_prompt': prompt},
      'language': 0,
    });
    // 1 = 还在生成；2、4 = 可以用了；3 = 失败
    for (var attempt = 0; data['status'] == 1 && attempt < 20; attempt++) {
      await Future<void>.delayed(pollInterval);
      data = await _post('/api/v3/tts/get_voice', {'speaker_id': slot});
    }
    final status = data['status'];
    if (status != 2 && status != 4) {
      throw DoubaoTtsException(status == 1 ? '音色还在生成，请稍后再试' : '音色设计失败，请重试');
    }
    await storage.setSetting(_cacheKey(character.id),
        {'speaker': slot, 'prompt': _fnv(profile.prompt)});
  }

  // ---------------------------------------------------------------- 请求

  Map<String, String> _headers(String key, {String? resource}) => {
        'Content-Type': 'application/json',
        'X-Api-Key': key,
        if (resource != null) 'X-Api-Resource-Id': resource,
        'X-Api-Request-Id': _uuid(),
      };

  String _requireKey() {
    final key = _apiKey().trim();
    if (key.isEmpty) throw const DoubaoTtsException('请在设置中填写豆包语音的 API Key');
    return key;
  }

  static DoubaoTtsException _failure(int status, String body) {
    Object? code;
    var message = '';
    try {
      final decoded = jsonDecode(body);
      final source = decoded is Map && decoded['header'] is Map
          ? decoded['header'] as Map
          : decoded;
      if (source is Map) {
        code = source['code'];
        message = '${source['message'] ?? ''}';
      }
    } catch (_) {
      // 不是 JSON：只按状态码提示
    }
    debugPrint('DoubaoTts: HTTP $status code $code $message');
    if (status == 401 || message.contains('Invalid X-Api-Key')) {
      return const DoubaoTtsException(
          '豆包语音的 API Key 无效：请到豆包语音控制台的「API 管理」里创建，火山方舟的密钥在这里不能用');
    }
    if (code == 45001123) {
      return const DoubaoTtsException('这个音色槽位的设计次数用完了，请换一个槽位');
    }
    if (status == 403 || message.contains('grant')) {
      return const DoubaoTtsException('豆包语音服务还没开通或额度不足，请到豆包语音控制台检查');
    }
    return DoubaoTtsException('豆包语音返回错误（${code ?? status}），请重试');
  }

  Future<Map<String, dynamic>> _post(
      String path, Map<String, dynamic> body) async {
    final key = _requireKey();
    final http.Response response;
    try {
      response = await _client
          .post(Uri.parse('$base$path'),
              headers: _headers(key), body: jsonEncode(body))
          .timeout(const Duration(seconds: 60));
    } on TimeoutException {
      throw const DoubaoTtsException('音色服务响应超时，请重试');
    } on http.ClientException {
      throw const DoubaoTtsException('连不上豆包语音服务，请检查网络');
    } on SocketException {
      throw const DoubaoTtsException('连不上豆包语音服务，请检查网络');
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (response.statusCode != 200) throw _failure(response.statusCode, text);
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
  }

  /// 合成一小段文字，音频边到边交给 [onAudio]。[sectionId] 相同的几段会被当成
  /// 同一段话的上下文，语气更连贯（官方文档 `additions.section_id`，2.0 音色支持）。
  Future<void> _synthesize(String text, String voice,
      void Function(List<int> audio) onAudio, bool Function() stop,
      {String? sectionId}) async {
    final key = _requireKey();
    _lastUsed = DateTime.now();
    final designed = voice.startsWith('S_');
    final request = http.Request(
        'POST', Uri.parse('$base/api/v3/tts/unidirectional'))
      ..headers.addAll(_headers(key,
          resource: designed ? designedResource : presetResource))
      ..body = jsonEncode({
        'user': {'uid': 'ai_girlfriend'},
        'req_params': {
          'text': text,
          'speaker': voice,
          'audio_params': {'format': audioFormat, 'sample_rate': sampleRate},
          'additions': jsonEncode({
            // 语音指令只对 2.0 的现成音色生效；设计出来的音色靠声音描述本身
            if (!designed) 'context_texts': [softInstruction],
            if (sectionId != null) 'section_id': sectionId,
          }),
        },
      });
    final http.StreamedResponse response;
    try {
      response =
          await _client.send(request).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const DoubaoTtsException('豆包语音连接超时，请检查网络');
    } on http.ClientException {
      throw const DoubaoTtsException('连不上豆包语音服务，请检查网络');
    } on SocketException {
      throw const DoubaoTtsException('连不上豆包语音服务，请检查网络');
    }
    if (response.statusCode != 200) {
      throw _failure(
          response.statusCode, await response.stream.bytesToString());
    }
    final splitter = JsonObjectSplitter();
    await for (final chunk in response.stream
        .transform(utf8.decoder)
        .timeout(const Duration(seconds: 20))) {
      if (stop()) break;
      for (final object in splitter.add(chunk)) {
        final Map<String, dynamic> item;
        try {
          item = jsonDecode(object) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }
        final data = item['data'];
        if (data is String && data.isNotEmpty) {
          onAudio(base64Decode(data));
          continue;
        }
        // 0 = 中间帧，20000000 = 正常结束；其余是出错
        final code = item['code'];
        if (code is int && code != 0 && code != 20000000) {
          throw _failure(200, object);
        }
      }
    }
  }

  @override
  Future<SpeechSession> start(
      {required Character character, required String voice}) async {
    _requireKey();
    final sectionId = _uuid();
    return DoubaoSpeechSession((text, onAudio, stop) =>
        _synthesize(text, voice, onAudio, stop, sectionId: sectionId));
  }

  static String _uuid() {
    final random = Random.secure();
    String hex(int length) => List.generate(
        length, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  void dispose() {}
}
