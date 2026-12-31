import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'speech_http_client.dart';

/// 16 位小端 PCM 的均方根音量（0~32768）。
double pcm16Rms(Uint8List pcm) {
  final samples = pcm.lengthInBytes ~/ 2;
  if (samples == 0) return 0;
  final data = ByteData.sublistView(pcm);
  var sum = 0.0;
  for (var i = 0; i < samples; i++) {
    final value = data.getInt16(i * 2, Endian.little);
    sum += value * value;
  }
  return math.sqrt(sum / samples);
}

/// 给裸 PCM 加上 WAV 文件头（单声道、16 位）。
Uint8List wavFromPcm16(Uint8List pcm, {int sampleRate = 16000}) {
  final header = ByteData(44);
  void tag(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      header.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // 单声道
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...pcm]);
}

class AsrException implements Exception {
  const AsrException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 小米 MiMo 语音识别（mimo-v2.5-asr）。
/// 接口格式依据官方文档「语音识别」（2026-07-16 更新，2026-11-10 核对）：
/// Chat Completions + `input_audio` 内容块，音频为 WAV 的 Base64 Data URL。
class AsrService {
  AsrService({
    required String? Function() apiKey,
    Future<http.Client> Function()? clientFactory,
    this.timeout = const Duration(seconds: 20),
  })  : _apiKey = apiKey,
        _clientFactory = clientFactory ?? createSpeechHttpClient;

  final String? Function() _apiKey;
  final Future<http.Client> Function() _clientFactory;
  final Duration timeout;

  static const _endpoint = 'https://api.xiaomimimo.com/v1/chat/completions';
  static const model = 'mimo-v2.5-asr';

  bool get hasApiKey => (_apiKey()?.trim() ?? '').isNotEmpty;

  /// 把一段 16 kHz 单声道 PCM 转成文字；没听清时返回空串。
  Future<String> transcribe(Uint8List pcm) async {
    final key = _apiKey()?.trim() ?? '';
    if (key.isEmpty) throw const AsrException('语音识别需要先在设置里填写 MiMo API Key');
    final wav = wavFromPcm16(pcm);
    final client = await _client();
    try {
      final response = await client
          .post(
            Uri.parse(_endpoint),
            headers: {'Content-Type': 'application/json', 'api-key': key},
            body: jsonEncode({
              'model': model,
              'messages': [
                {
                  'role': 'user',
                  'content': [
                    {
                      'type': 'input_audio',
                      'input_audio': {
                        'data': 'data:audio/wav;base64,${base64Encode(wav)}',
                      },
                    },
                  ],
                },
              ],
              'asr_options': {'language': 'zh'},
            }),
          )
          .timeout(timeout);
      if (response.statusCode != 200) {
        final code = response.statusCode;
        debugPrint('ASR: HTTP $code');
        throw AsrException(code == 401 || code == 403
            ? '语音识别认证失败，请检查 MiMo API Key'
            : code == 429
                ? '语音识别服务繁忙或额度不足，请稍后再试'
                : '语音识别服务返回错误（$code）');
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final content = data['choices']?[0]?['message']?['content'];
      return cleanTranscript(content is String ? content : '');
    } on TimeoutException {
      _drop(client);
      throw const AsrException('语音识别超时，请再说一次');
    } on http.ClientException {
      _drop(client);
      throw const AsrException('语音识别连接失败，请检查网络');
    }
  }

  /// 连接复用：同一个客户端一直用到出错（或 [dispose]）为止。
  /// 原来每句话都新建连接、还要读三次系统代理设置，白白多花 0.5 秒左右。
  http.Client? _shared;
  Future<http.Client>? _creating;

  Future<http.Client> _client() {
    final shared = _shared;
    if (shared != null) return Future.value(shared);
    return _creating ??= _clientFactory().then((client) {
      _shared = client;
      _creating = null;
      return client;
    }, onError: (Object error) {
      _creating = null;
      throw error;
    });
  }

  void _drop(http.Client client) {
    if (identical(_shared, client)) _shared = null;
    client.close();
  }

  void dispose() {
    _shared?.close();
    _shared = null;
  }

  /// 去掉首尾空白；只有标点或语气噪声时当作没听清。
  static String cleanTranscript(String text) {
    var clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    // 千问 4.0 偶尔把整句话放进一对引号里
    final quoted = RegExp(r'^[“"]([^“”"]*)[”"]$').firstMatch(clean);
    if (quoted != null) clean = quoted[1]!.trim();
    final meaningful =
        clean.replaceAll(RegExp(r'[\s，。！？、,.!?~～…·\-—]+'), '');
    return meaningful.isEmpty ? '' : clean;
  }
}
