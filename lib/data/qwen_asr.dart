import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'llm_provider.dart' show isFreeTierExhausted, qwenFreeTierMessage;
import 'mimo_asr.dart';
import 'qwen_tts.dart' show WebSocketConnector;
import 'speech_recognizer.dart';

/// 千问流式语音识别（阿里云百炼 `qwen-audio-4-asr-streaming`）：边说边识别。
///
/// 协议按官方文档《Qwen-Audio-ASR-Streaming》的客户端事件、服务端事件实现
/// （2026-12-31 核对并用真实接口验证）：run-task → task-started → 二进制音频 →
/// finish-task → task-finished，识别结果在 `payload.output.sentence`。
///
/// [paraformerModel] 用的是同一套协议，只是不能直接传热词。
///
/// 只在你说话的时候才建连接、送音频。
class QwenAsr implements SpeechRecognizer {
  QwenAsr({
    required String Function() apiKey,
    WebSocketConnector? connector,
    this.url = 'wss://dashscope.aliyuncs.com/api-ws/v1/inference',
    this.endWindowMs = 600,
    this.connectTimeout = const Duration(seconds: 6),
    this.finalTimeout = const Duration(seconds: 5),
    this.modelId = model,
    List<String> Function()? hotwords,
  })  : _apiKey = apiKey,
        _hotwords = hotwords,
        _connector = connector ??
            ((url, headers) => WebSocket.connect(url, headers: headers));

  static const model = 'qwen-audio-4-asr-streaming';

  /// 每月 1 号自动发 10 小时免费额度的识别模型（2026-12-31 在用户的百炼「免费额度」页核对）。
  static const paraformerModel = 'paraformer-realtime-v2';

  final String modelId;

  /// 热词权重：官方取值 1～5，越大越倾向认成这个词。
  static const hotwordWeight = 4;

  final String Function() _apiKey;
  final WebSocketConnector _connector;
  final List<String> Function()? _hotwords;
  final String url;

  /// 停顿多久算一句话说完（毫秒）。
  final int endWindowMs;
  final Duration connectTimeout;
  final Duration finalTimeout;

  @override
  String get id => modelId == paraformerModel ? 'paraformer' : 'qwen4';

  @override
  bool get available => _apiKey().trim().isNotEmpty;

  @override
  bool get streaming => true;

  @override
  Future<void> warmUp() async {}

  @override
  RecognitionSession start({
    void Function(String text)? onPartial,
    void Function()? onEndpoint,
  }) =>
      _QwenAsrSession(this, onPartial, onEndpoint);

  Map<String, dynamic> get startPayload {
    final paraformer = modelId == paraformerModel;
    final words = <String>{
      for (final word in _hotwords?.call() ?? const <String>[])
        if (word.trim().isNotEmpty) word.trim(),
    }.take(20);
    return {
      'task_group': 'audio',
      'task': 'asr',
      'function': 'recognition',
      'model': modelId,
      'parameters': {
        'format': 'pcm',
        'sample_rate': 16000,
        // 不开的话一句说完才给字，边说边出的字就没有了
        if (!paraformer) 'intermediate_result_enabled': true,
        'max_sentence_silence': endWindowMs,
        'language_hints': ['zh', 'en'],
        if (words.isNotEmpty && !paraformer)
          'vocabulary': {for (final word in words) word: hotwordWeight},
      },
      'input': <String, dynamic>{},
    };
  }
}

class _QwenAsrSession implements RecognitionSession {
  _QwenAsrSession(this._owner, this._onPartial, this._onEndpoint) {
    unawaited(_connect());
  }

  final QwenAsr _owner;
  final void Function(String text)? _onPartial;
  final void Function()? _onEndpoint;
  final String _taskId = const Uuid().v4();

  WebSocket? _socket;

  /// 收到 task-started 之后才能送音频
  bool _started = false;
  bool _finishing = false;
  bool _closed = false;
  final BytesBuilder _pending = BytesBuilder(copy: true);
  final _final = Completer<String>();

  /// 按句子编号存的文字：一段话中间停顿过，会分成好几句
  final Map<int, String> _sentences = {};
  final Set<int> _ended = {};
  String _text = '';

  /// 每 100 毫秒的音频发一包（官方示例的分包）
  static const _packetBytes = 3200;

  Future<void> _connect() async {
    final key = _owner._apiKey().trim();
    if (key.isEmpty) {
      _fail(const AsrException('千问语音识别需要先填好阿里云百炼的 API Key'));
      return;
    }
    try {
      final socket = await _owner._connector(_owner.url,
          {'Authorization': 'Bearer $key'}).timeout(_owner.connectTimeout);
      if (_closed) {
        unawaited(socket.close().catchError((Object _) {}));
        return;
      }
      _socket = socket;
      socket.listen(_onData, onError: (Object error) {
        _fail(const AsrException('语音识别连接中断，请再说一次'));
      }, onDone: _onDone, cancelOnError: true);
      _send('run-task', _owner.startPayload);
    } on TimeoutException {
      _fail(const AsrException('语音识别连接超时，请检查网络'));
    } on WebSocketException catch (error) {
      debugPrint('[QwenAsr] handshake failed: $error');
      _fail(const AsrException('千问语音识别连不上：请确认百炼的 API Key 有效'));
    } on SocketException {
      _fail(const AsrException('语音识别连接失败，请检查网络'));
    } on HandshakeException {
      _fail(const AsrException('语音识别连接失败，请检查网络'));
    } catch (error) {
      debugPrint('[QwenAsr] connect failed: $error');
      _fail(const AsrException('语音识别连接失败，请再说一次'));
    }
  }

  void _send(String action, Map<String, dynamic> payload) {
    try {
      _socket?.add(jsonEncode({
        'header': {
          'action': action,
          'task_id': _taskId,
          'streaming': 'duplex',
        },
        'payload': payload,
      }));
    } catch (_) {
      _fail(const AsrException('语音识别连接中断，请再说一次'));
    }
  }

  @override
  void addAudio(Uint8List pcm) {
    if (_closed || _finishing) return;
    _pending.add(pcm);
    if (_pending.length >= _packetBytes) _flush();
  }

  /// 把攒着的音频发出去；说完了就连同尾巴一起发，再通知服务端结束。
  void _flush() {
    final socket = _socket;
    if (socket == null || !_started || _closed) return;
    final data = _pending.takeBytes();
    try {
      var offset = 0;
      while (data.length - offset >= _packetBytes) {
        socket.add(Uint8List.sublistView(data, offset, offset + _packetBytes));
        offset += _packetBytes;
      }
      if (offset < data.length) {
        final rest = Uint8List.sublistView(data, offset);
        if (_finishing) {
          socket.add(rest);
        } else {
          _pending.add(rest);
        }
      }
    } catch (_) {
      _fail(const AsrException('语音识别连接中断，请再说一次'));
      return;
    }
    if (_finishing) _send('finish-task', {'input': <String, dynamic>{}});
  }

  void _onData(dynamic data) {
    if (data is! String || _closed) return;
    final Map<String, dynamic> message;
    try {
      message = jsonDecode(data) as Map<String, dynamic>;
    } catch (error) {
      debugPrint('[QwenAsr] bad event: $error');
      return;
    }
    final header = message['header'];
    if (header is! Map) return;
    switch (header['event']) {
      case 'task-started':
        _started = true;
        _flush();
      case 'result-generated':
        final output = (message['payload'] as Map?)?['output'];
        final sentence = output is Map ? output['sentence'] : null;
        if (sentence is Map) _onSentence(sentence);
      case 'task-finished':
        _complete(_text);
      case 'task-failed':
        debugPrint('[QwenAsr] task failed: ${header['error_code']} '
            '${header['error_message']}');
        _fail(AsrException(isFreeTierExhausted(
                '${header['error_code']} ${header['error_message']}')
            ? qwenFreeTierMessage
            : '语音识别服务返回错误（${header['error_code']}）'));
    }
  }

  void _onSentence(Map<dynamic, dynamic> sentence) {
    if (sentence['heartbeat'] == true) return;
    // 没带句子编号时，用这句开始的时间（毫秒）区分
    final id = sentence['sentence_id'] ?? sentence['begin_time'];
    final text = sentence['text'];
    if (id is! int || text is! String) return;
    _sentences[id] = text;
    final all = (_sentences.keys.toList()..sort())
        .map((key) => _sentences[key])
        .join();
    if (all != _text) {
      _text = all;
      if (!_final.isCompleted) _onPartial?.call(all);
    }
    if (sentence['sentence_end'] == true && _ended.add(id) && !_finishing) {
      _onEndpoint?.call();
    }
  }

  void _onDone() {
    if (_final.isCompleted) return;
    if (_finishing && _text.isNotEmpty) {
      _complete(_text);
    } else {
      _fail(const AsrException('语音识别连接中断，请再说一次'));
    }
  }

  @override
  Future<String> finish() {
    if (!_finishing && !_closed) {
      _finishing = true;
      // 还没连好时，收到 task-started 会再调用一次 _flush
      _flush();
    }
    return _final.future.timeout(_owner.finalTimeout, onTimeout: () {
      _close();
      if (_text.isNotEmpty) return AsrService.cleanTranscript(_text);
      throw const AsrException('语音识别超时，请再说一次');
    });
  }

  void _complete(String text) {
    if (_final.isCompleted) return;
    _final.complete(AsrService.cleanTranscript(text));
    _close();
  }

  void _fail(AsrException error) {
    if (!_final.isCompleted) {
      _final.completeError(error);
      // 没人等结果时（这句被取消了）不要变成未处理的异步错误
      _final.future.ignore();
    }
    _close();
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    final socket = _socket;
    _socket = null;
    if (socket != null) unawaited(socket.close().catchError((Object _) {}));
  }

  @override
  void cancel() {
    if (!_final.isCompleted) _final.complete('');
    _close();
  }
}
