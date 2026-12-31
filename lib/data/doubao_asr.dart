import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'mimo_asr.dart';
import 'qwen_tts.dart' show WebSocketConnector;
import 'speech_recognizer.dart';

/// 豆包流式语音识别模型 2.5（火山引擎豆包语音）：和 2.0 同价、共用同一份额度，认人名和方言更准。
///
/// 协议按官方文档《实时语音识别》（Realtime 事件协议）实现，2026-12-31 核对并用真实接口验证：
/// 连上后发 `session.create`，收到 `session.created` 再送音频（Base64 的 JSON 帧）；
/// 说完发 `session.close`，等 `session.closed` 才算拿全。
///
/// 只在你说话的时候才建连接、送音频（按音频时长计费）。
class DoubaoAsr implements SpeechRecognizer {
  DoubaoAsr({
    required String Function() apiKey,
    WebSocketConnector? connector,
    this.url = 'wss://openspeech.bytedance.com/api/v3/speech-to-text/realtime',
    this.delay = 'medium',
    this.endWindowMs = 600,
    this.connectTimeout = const Duration(seconds: 6),
    this.finalTimeout = const Duration(seconds: 3),
    List<String> Function()? hotwords,
  })  : _apiKey = apiKey,
        _hotwords = hotwords,
        _connector = connector ??
            ((url, headers) => WebSocket.connect(url, headers: headers));

  static const model = 'seed-asr-realtime-2.5-261225';

  final String Function() _apiKey;
  final WebSocketConnector _connector;
  final List<String> Function()? _hotwords;
  final String url;

  /// 识别档位：low 最快、high 最准（官方取值 low / medium / high）。
  final String delay;

  /// 停顿多久算一句话说完（毫秒）。
  final int endWindowMs;
  final Duration connectTimeout;
  final Duration finalTimeout;

  @override
  String get id => 'doubao';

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
      _DoubaoAsrSession(this, onPartial, onEndpoint);

  Map<String, dynamic> get createEvent {
    final words = <String>{
      for (final word in _hotwords?.call() ?? const <String>[])
        if (word.trim().isNotEmpty) word.trim(),
    }.take(20).toList();
    return {
      'type': 'session.create',
      'session': {
        'type': 'transcription',
        'audio': {
          'input': {
            'format': {'type': 'pcm', 'rate': 16000},
            'transcription': {
              'model': model,
              'delay': delay,
              if (words.isNotEmpty) 'keywords': words,
            },
            'turn_detection': {
              'type': 'server_vad',
              'silence_duration_ms': endWindowMs,
            },
          },
        },
      },
      'extension': {
        'request': {
          'mode': 'transcribe',
          // 官方取值 1～3。越大越爱往热词上靠：实测 3 会把“文件”听成“温念”
          'hotword_recall_level': 1,
        },
      },
    };
  }
}

class _DoubaoAsrSession implements RecognitionSession {
  _DoubaoAsrSession(this._owner, this._onPartial, this._onEndpoint) {
    unawaited(_connect());
  }

  final DoubaoAsr _owner;
  final void Function(String text)? _onPartial;
  final void Function()? _onEndpoint;

  WebSocket? _socket;

  /// 收到 session.created 之后才能送音频
  bool _started = false;
  bool _finishing = false;
  bool _closed = false;
  final BytesBuilder _pending = BytesBuilder(copy: true);
  final _final = Completer<String>();

  /// 每句的文字，按出现的先后；中间停顿过就会分成好几句
  final Map<String, String> _items = {};

  /// 还没拿到最终文字的句子
  final Set<String> _unsettled = {};
  String _text = '';

  /// 每 100 毫秒的音频发一包（官方建议 20～100 毫秒）
  static const _packetBytes = 3200;

  Future<void> _connect() async {
    final key = _owner._apiKey().trim();
    if (key.isEmpty) {
      _fail(const AsrException('豆包语音识别需要先填好豆包语音的 API Key'));
      return;
    }
    try {
      final socket = await _owner._connector(_owner.url, {
        'X-Api-Key': key,
        'X-Api-Request-Id': const Uuid().v4(),
      }).timeout(_owner.connectTimeout);
      if (_closed) {
        unawaited(socket.close().catchError((Object _) {}));
        return;
      }
      _socket = socket;
      socket.listen(_onData, onError: (Object error) {
        _fail(const AsrException('语音识别连接中断，请再说一次'));
      }, onDone: _onDone, cancelOnError: true);
      _send(_owner.createEvent);
    } on TimeoutException {
      _fail(const AsrException('语音识别连接超时，请检查网络'));
    } on WebSocketException catch (error) {
      debugPrint('[DoubaoAsr] handshake failed: $error');
      _fail(const AsrException('豆包语音识别连不上：请确认已开通流式语音识别、密钥是豆包语音的'));
    } on SocketException {
      _fail(const AsrException('语音识别连接失败，请检查网络'));
    } on HandshakeException {
      _fail(const AsrException('语音识别连接失败，请检查网络'));
    } catch (error) {
      debugPrint('[DoubaoAsr] connect failed: $error');
      _fail(const AsrException('语音识别连接失败，请再说一次'));
    }
  }

  void _send(Map<String, dynamic> event) {
    try {
      _socket?.add(jsonEncode(event));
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
    if (_socket == null || !_started || _closed) return;
    final data = _pending.takeBytes();
    var offset = 0;
    while (offset < data.length &&
        (_finishing || data.length - offset >= _packetBytes)) {
      final end = offset + _packetBytes < data.length
          ? offset + _packetBytes
          : data.length;
      _send({
        'type': 'input_audio_buffer.append',
        'audio': base64Encode(Uint8List.sublistView(data, offset, end)),
      });
      offset = end;
    }
    if (_finishing) {
      _send({'type': 'session.close'});
    } else if (offset < data.length) {
      _pending.add(Uint8List.sublistView(data, offset));
    }
  }

  void _onData(dynamic data) {
    if (data is! String || _closed) return;
    final Map<String, dynamic> event;
    try {
      event = jsonDecode(data) as Map<String, dynamic>;
    } catch (error) {
      debugPrint('[DoubaoAsr] bad event: $error');
      return;
    }
    switch (event['type']) {
      case 'session.created':
        _started = true;
        _flush();
      case 'conversation.item.input_audio_transcription.partial':
        if (event['item_id'] is String) _unsettled.add(event['item_id']);
        _onText(event, event['partial_transcript']);
      case 'conversation.item.input_audio_transcription.completed':
        _unsettled.remove(event['item_id']);
        _onText(event, event['transcript']);
        if (!_finishing) _onEndpoint?.call();
      case 'session.closed':
        _complete(_text);
      case 'session.failed':
      case 'error':
        final error = event['error'];
        final code = error is Map ? error['code'] : null;
        debugPrint('[DoubaoAsr] $code ${error is Map ? error['message'] : ''}');
        // error 只表示某一条请求被拒，会话还在；会话没建起来时才没法继续
        if (event['type'] == 'session.failed' || !_started) {
          _fail(AsrException('语音识别服务返回错误（$code）'));
        }
    }
  }

  void _onText(Map<String, dynamic> event, Object? text) {
    final id = event['item_id'];
    if (id is! String || text is! String) return;
    _items[id] = text;
    final all = _items.values.join();
    if (all == _text) return;
    _text = all;
    if (!_final.isCompleted) _onPartial?.call(all);
  }

  void _onDone() {
    if (_final.isCompleted) return;
    if (_finishing && _text.isNotEmpty && _unsettled.isEmpty) {
      _complete(_text);
    } else {
      _fail(const AsrException('语音识别连接中断，请再说一次'));
    }
  }

  @override
  Future<String> finish() {
    if (!_finishing && !_closed) {
      _finishing = true;
      // 还没连好时，收到 session.created 会再调用一次 _flush
      _flush();
    }
    return _final.future.timeout(_owner.finalTimeout, onTimeout: () {
      _close();
      // 只剩半句没定下来时不能交出去（会丢话）：报错，让别的识别把整句重新认一遍
      if (_text.isNotEmpty && _unsettled.isEmpty) {
        return AsrService.cleanTranscript(_text);
      }
      debugPrint('[DoubaoAsr] no result in time: started=$_started '
          'items=${_items.length} unsettled=${_unsettled.length}');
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
