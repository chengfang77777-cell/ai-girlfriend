import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/character.dart';
import 'doubao_tts.dart' show DoubaoSpeechSession, DoubaoTtsException;
import 'speech_engine.dart';
import 'storage_service.dart';

/// 豆包语音合成 3.0（`doubao-seed-tts-3.0`）。
///
/// 协议按官方文档《单向流式语音合成（HTTP）》实现（2026-12-23 核对）：
/// `POST https://voice.cn-beijing.volces.com/api/v3/text-to-speech/{voice_id}/streaming`，
/// 请求头 `X-Api-Key`，返回一行一个 JSON 事件（ready / audio / final / error）。
///
/// 和 2.0 的不同：换了地址和返回格式；只认《音色列表-TTS3.0》里的现成音色，2.0 的音色和
/// 音色设计的槽位（S_ 开头）都不能用；情绪直接写成 `[sad]` 这样的标签。
class DoubaoTts3 implements SpeechEngine {
  DoubaoTts3({
    required String Function() apiKey,
    this.storage,
    http.Client? client,
    this.base = 'https://voice.cn-beijing.volces.com',
  })  : _apiKey = apiKey,
        // 和 2.0 一样把空闲连接多留一会儿，下一句不用重新握手
        _client = client ??
            IOClient(HttpClient()..idleTimeout = const Duration(seconds: 55));

  final String Function() _apiKey;

  /// 记住每个角色换成了哪个音色；没有时只用默认的。
  final StorageService? storage;
  final http.Client _client;
  final String base;

  static const model = 'doubao-seed-tts-3.0';

  /// 各预设角色用的现成音色（官方《音色列表-TTS3.0》，按名字挑的，没有试听核对过）。
  static const Map<String, String> presetVoices = {
    'preset_01': 'multi_female_wenrouxiaoya_v3_uranus_bigtts', // 温柔小雅 3.0
    'preset_02': 'multi_female_xiaohe_taiwan_v3_uranus_bigtts', // 小何 3.0
    'preset_03': 'multi_female_qiaopinv_v3_uranus_bigtts', // 俏皮女声 3.0
    'preset_04': 'multi_female_zhixingnv_v3_uranus_bigtts', // 知性女声 3.0
    'preset_05': 'multi_female_tuanzi_v3_uranus_bigtts', // 团子 3.0
    'preset_06': 'multi_female_liuchangnv_v3_uranus_bigtts', // 流畅女声 3.0
    'preset_07': 'multi_female_wenroushunv_v3_uranus_bigtts', // 温柔淑女 3.0
  };

  /// 温柔小雅 3.0
  static const defaultVoice = 'multi_female_wenrouxiaoya_v3_uranus_bigtts';

  /// 表达指令（官方文档 `voice_settings.instructions`，不会被念出来）。
  static const softInstruction = '用轻柔放松、像面对面闲聊一样的语气说话';

  static const sampleRate = 24000;

  @override
  String get id => 'doubao3';

  @override
  bool get available => _apiKey().trim().isNotEmpty;

  @override
  String get audioFormat => 'pcm';

  @override
  int get audioSampleRate => sampleRate;

  @override
  String get fallbackVoiceId => defaultVoice;

  /// 只标三种强情绪，其余的交给模型按文字自己把握（和千问语音一致）。
  @override
  String emotionTag(String? emotion) => switch (emotion) {
        'sad' => '[sad]',
        'angry' => '[angry]',
        'surprised' => '[surprised]',
        _ => '',
      };

  static String _voiceKey(Character character) =>
      'doubao3_voice_v1:${character.id}';

  String voiceOf(Character character) {
    final chosen = storage?.getSetting<dynamic>(_voiceKey(character));
    return presetVoices.containsValue(chosen)
        ? chosen as String
        : presetVoices[character.id] ?? defaultVoice;
  }

  @override
  String? cachedVoice(Character character) => voiceOf(character);

  @override
  Future<String> ensureVoice(Character character) =>
      Future.value(voiceOf(character));

  /// 3.0 只有现成的音色，不能按人设生成：换成下一个，换完一圈回到原来那个。
  @override
  Future<Uint8List?> regenerateVoice(Character character) async {
    final voices = presetVoices.values.toList();
    final next =
        voices[(voices.indexOf(voiceOf(character)) + 1) % voices.length];
    await storage?.setSetting(_voiceKey(character), next);
    return null;
  }

  DateTime? _lastUsed;
  Future<void>? _warming;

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
        await _client
            .get(Uri.parse('$base/'))
            .timeout(const Duration(seconds: 5));
        _lastUsed = DateTime.now();
      } catch (error) {
        debugPrint('DoubaoTts3: warm-up failed: $error');
      } finally {
        _warming = null;
      }
    }();
  }

  @override
  Future<SpeechSession> start(
      {required Character character, required String voice}) async {
    _requireKey();
    return DoubaoSpeechSession(
        (text, onAudio, stop) => _synthesize(text, voice, onAudio, stop));
  }

  String _requireKey() {
    final key = _apiKey().trim();
    if (key.isEmpty) throw const DoubaoTtsException('请在设置中填写豆包语音的 API Key');
    return key;
  }

  /// 合成一小段文字，音频边到边交给 [onAudio]。
  ///
  /// 没有传 `session_id`：官方要求同一个 session 的请求要一个接一个发，而这里会提前
  /// 合成下一句，两个请求会重叠。
  Future<void> _synthesize(String text, String voice,
      void Function(List<int> audio) onAudio, bool Function() stop) async {
    final key = _requireKey();
    _lastUsed = DateTime.now();
    final request = http.Request(
        'POST',
        Uri.parse('$base/api/v3/text-to-speech/'
            '${Uri.encodeComponent(voice)}/streaming'))
      ..headers.addAll({
        'Content-Type': 'application/json',
        'X-Api-Key': key,
        'X-Request-Id': _uuid(),
      })
      ..body = jsonEncode({
        'text': text,
        'model_id': model,
        'language_code': 'zh',
        'output_format': {'format': audioFormat, 'sample_rate': sampleRate},
        'voice_settings': {
          'instructions': [softInstruction],
          // 官方：false 优先缩短第一段音频的等待时间，适合实时对话
          'fidelity_boost': false,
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
    var closed = false;
    await for (final line in response.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .timeout(const Duration(seconds: 20),
            onTimeout: (sink) => sink.addError(
                const DoubaoTtsException('豆包语音响应超时，请重试')))) {
      if (stop()) return;
      final Object? event;
      try {
        event = jsonDecode(line);
      } catch (_) {
        continue; // 空行
      }
      if (event is! Map) continue;
      switch (event['event']) {
        case 'audio':
          final data = event['audio'];
          if (data is String && data.isNotEmpty) onAudio(base64Decode(data));
        case 'error':
          throw _failure(200, line);
        case 'final':
          closed = true;
      }
    }
    if (!closed) throw const DoubaoTtsException('语音连接中断，请重试');
  }

  static DoubaoTtsException _failure(int status, String body) {
    var code = '';
    var message = '';
    try {
      final error = (jsonDecode(body) as Map)['error'];
      if (error is Map) {
        code = '${error['code'] ?? ''}';
        message = '${error['message'] ?? ''}';
      }
    } catch (_) {
      // 不是 JSON：只按状态码提示
    }
    debugPrint('DoubaoTts3: HTTP $status $code $message');
    if (status == 401 || message.contains('Invalid X-Api-Key')) {
      return const DoubaoTtsException(
          '豆包语音的 API Key 无效：请到豆包语音控制台的「API Key 管理」里创建，火山方舟的密钥在这里不能用');
    }
    if (status == 403) {
      return const DoubaoTtsException(
          '这把密钥还不能用豆包语音合成 3.0：请到豆包语音控制台开通，或检查额度');
    }
    if (status == 429) {
      return const DoubaoTtsException('豆包语音请求太频繁或额度用完了，请稍后再试');
    }
    return DoubaoTtsException(
        '豆包语音返回错误（${code.isEmpty ? status : code}），请重试');
  }

  static String _uuid() {
    final random = Random.secure();
    String hex(int length) => List.generate(
        length, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  void dispose() => _client.close();
}
