import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'mimo_asr.dart';
import 'qwen_tts.dart' show WebSocketConnector;
import 'speech_recognizer.dart';

/// 豆包流式语音识别模型 2.0（火山引擎豆包语音）：边说边把音频送上去，说完约 0.3 秒出最终文字。
///
/// 协议按官方文档《实时语音识别》《大模型流式语音识别 API》实现（2026-11-13 核对并用真实接口验证）：
/// - 地址 `wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async`（双向流式优化版）；
/// - 鉴权：新版控制台 API Key（请求头 `X-Api-Key`），资源 `volc.seedasr.sauc.duration`（小时版）；
/// - 二进制帧：4 字节头 + 4 字节大端长度 + 负载；请求 JSON、音频都用 gzip 压缩；
///   服务端回包头后多 4 字节序号；最后一包音频的 flags 为 0b0010，最终结果的 flags 带 0b0010。
///
/// 只在你说话的时候才建连接、送音频（按音频时长计费）。
class DoubaoAsr implements SpeechRecognizer {
  DoubaoAsr({
    required String Function() apiKey,
    WebSocketConnector? connector,
    this.url = 'wss://openspeech.bytedance.com/api/v3/sauc/bigmodel_async',
    this.resourceId = 'volc.seedasr.sauc.duration',
    this.endWindowMs = 600,
    this.connectTimeout = const Duration(seconds: 6),
    this.finalTimeout = const Duration(seconds: 5),
    List<String> Function()? hotwords,
  })  : _apiKey = apiKey,
        _hotwords = hotwords,
        _connector = connector ??
            ((url, headers) => WebSocket.connect(url, headers: headers));

  final String Function() _apiKey;
  final WebSocketConnector _connector;

  /// 热词（她的名字、你常叫她的叫法）：识别时优先认成这些词。
  /// 官方文档《大模型流式语音识别 API》：`request.corpus.context` 填
  /// `{"hotwords":[{"word":"..."}]}` 序列化后的字符串，双向流式最多约 100 个 token。
  final List<String> Function()? _hotwords;
  final String url;
  final String resourceId;

  /// 服务端静音判停的时长（毫秒）。到点就判定这句话说完（definite），
  /// 由 [RecognitionSession] 的 onEndpoint 告诉调用方。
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
      DoubaoAsrSession._(this, onPartial, onEndpoint);

  Map<String, dynamic> get requestPayload => {
        'user': {'uid': 'ai_girlfriend'},
        'audio': {
          'format': 'pcm',
          'codec': 'raw',
          'rate': 16000,
          'bits': 16,
          'channel': 1,
        },
        'request': {
          'model_name': 'bigmodel',
          'enable_itn': true,
          'enable_punc': true,
          'show_utterances': true,
          'result_type': 'full',
          'end_window_size': endWindowMs,
          if (_hotwordContext case final context?)
            'corpus': {'context': context},
        },
      };

  String? get _hotwordContext {
    final words = <String>{
      for (final word in _hotwords?.call() ?? const <String>[])
        if (word.trim().isNotEmpty) word.trim(),
    }.take(10).toList();
    if (words.isEmpty) return null;
    return jsonEncode({
      'hotwords': [for (final word in words) {'word': word}],
    });
  }
}

/// 二进制协议的编解码（官方文档《大模型流式语音识别 API》“WebSocket 二进制协议”一节）。
class DoubaoAsrProtocol {
  DoubaoAsrProtocol._();

  static const fullClientRequest = 0x1;
  static const audioOnlyRequest = 0x2;
  static const fullServerResponse = 0x9;
  static const serverError = 0xF;

  /// 打一帧：版本 1、头长 4 字节，负载 gzip 压缩。
  static Uint8List frame(int type, List<int> payload,
      {bool last = false, bool json = false}) {
    final compressed = gzip.encode(payload);
    final out = BytesBuilder(copy: false)
      ..add([
        0x11,
        (type << 4) | (last ? 0x2 : 0x0),
        ((json ? 0x1 : 0x0) << 4) | 0x1,
        0x00,
      ])
      ..add((ByteData(4)..setUint32(0, compressed.length)).buffer.asUint8List())
      ..add(compressed);
    return out.takeBytes();
  }

  /// 解一帧服务端消息。
  static DoubaoAsrMessage parse(List<int> data) {
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    if (bytes.length < 8) {
      throw const AsrException('语音识别返回了无法解析的数据');
    }
    final type = bytes[1] >> 4;
    final flags = bytes[1] & 0x0f;
    final compressed = (bytes[2] & 0x0f) == 0x1;
    final view = ByteData.sublistView(bytes);
    var offset = (bytes[0] & 0x0f) * 4;
    if (type == serverError) {
      final code = view.getUint32(offset);
      final size = view.getUint32(offset + 4);
      final end = (offset + 8 + size).clamp(offset + 8, bytes.length);
      return DoubaoAsrMessage.error(
          code, utf8.decode(bytes.sublist(offset + 8, end), allowMalformed: true));
    }
    if (flags & 0x1 != 0) offset += 4; // 序号
    final size = view.getUint32(offset);
    final end = (offset + 4 + size).clamp(offset + 4, bytes.length);
    List<int> payload = bytes.sublist(offset + 4, end);
    if (compressed && payload.isNotEmpty) payload = gzip.decode(payload);
    final decoded =
        payload.isEmpty ? const <String, dynamic>{} : jsonDecode(utf8.decode(payload));
    return DoubaoAsrMessage(
      last: flags & 0x2 != 0,
      body: decoded is Map<String, dynamic> ? decoded : const {},
    );
  }
}

/// 一条服务端消息。
class DoubaoAsrMessage {
  const DoubaoAsrMessage({required this.last, required this.body})
      : errorCode = null,
        errorMessage = null;

  const DoubaoAsrMessage.error(int this.errorCode, String this.errorMessage)
      : last = true,
        body = const {};

  final bool last;
  final Map<String, dynamic> body;
  final int? errorCode;
  final String? errorMessage;

  bool get isError => errorCode != null;

  Map<String, dynamic>? get _result {
    final result = body['result'];
    return result is Map<String, dynamic> ? result : null;
  }

  /// 到目前为止整段话的文字。
  String get text => '${_result?['text'] ?? ''}';

  /// 已经判定说完的分句数。
  int get definiteCount {
    final utterances = _result?['utterances'];
    if (utterances is! List) return 0;
    return utterances.where((u) => u is Map && u['definite'] == true).length;
  }
}

class DoubaoAsrSession implements RecognitionSession {
  DoubaoAsrSession._(this._owner, this._onPartial, this._onEndpoint) {
    unawaited(_connect());
  }

  final DoubaoAsr _owner;
  final void Function(String text)? _onPartial;
  final void Function()? _onEndpoint;

  WebSocket? _socket;
  final BytesBuilder _pending = BytesBuilder(copy: true);
  final _final = Completer<String>();
  bool _finishing = false;
  bool _closed = false;
  String _text = '';
  int _definite = 0;

  /// 每 200 毫秒的音频发一包（官方建议 100~200 毫秒，双向流式 200 毫秒最佳）
  static const _packetBytes = 6400;

  Future<void> _connect() async {
    final key = _owner._apiKey().trim();
    if (key.isEmpty) {
      _fail(const AsrException('豆包语音识别需要先填好豆包语音的 API Key'));
      return;
    }
    try {
      final socket = await _owner._connector(_owner.url, {
        'X-Api-Key': key,
        'X-Api-Resource-Id': _owner.resourceId,
        'X-Api-Request-Id': const Uuid().v4(),
        'X-Api-Connect-Id': const Uuid().v4(),
      }).timeout(_owner.connectTimeout);
      if (_closed) {
        // 连接还没建好这句就被取消了：关掉，关的时候出错也不要变成未处理的异步错误
        unawaited(socket.close().catchError((Object _) {}));
        return;
      }
      _socket = socket;
      socket.listen(_onData, onError: (Object error) {
        _fail(const AsrException('语音识别连接中断，请再说一次'));
      }, onDone: _onDone, cancelOnError: true);
      socket.add(DoubaoAsrProtocol.frame(DoubaoAsrProtocol.fullClientRequest,
          utf8.encode(jsonEncode(_owner.requestPayload)),
          json: true));
      _flush();
    } on TimeoutException {
      _fail(const AsrException('语音识别连接超时，请检查网络'));
    } on WebSocketException catch (error) {
      // 握手被拒（没开通、密钥不对）时，dart:io 只给出“没有升级成 WebSocket”
      debugPrint('[DoubaoAsr] handshake failed: $error');
      _fail(const AsrException('豆包语音识别连不上：请确认已开通流式语音识别、密钥是豆包语音的'));
    } on SocketException {
      _fail(const AsrException('语音识别连接失败，请检查网络'));
    } on HandshakeException {
      _fail(const AsrException('语音识别连接失败，请检查网络'));
    } catch (error) {
      // 例如握手途中连接被断开（HttpException）：不能漏成未处理的异步错误
      debugPrint('[DoubaoAsr] connect failed: $error');
      _fail(const AsrException('语音识别连接失败，请再说一次'));
    }
  }

  @override
  void addAudio(Uint8List pcm) {
    if (_closed || _finishing) return;
    _pending.add(pcm);
    if (_pending.length >= _packetBytes) _flush();
  }

  /// 把攒着的音频按 200 毫秒一包发出去（刚连上时可能积了半秒多）；
  /// [last] 为 true 时连同不满一包的尾巴作为最后一包发出。
  void _flush({bool last = false}) {
    final socket = _socket;
    if (socket == null || _closed) return;
    if (!last && _pending.length < _packetBytes) return;
    final data = _pending.takeBytes();
    var offset = 0;
    try {
      while (data.length - offset >= _packetBytes &&
          (!last || data.length - offset > _packetBytes)) {
        socket.add(DoubaoAsrProtocol.frame(DoubaoAsrProtocol.audioOnlyRequest,
            Uint8List.sublistView(data, offset, offset + _packetBytes)));
        offset += _packetBytes;
      }
      final rest = Uint8List.sublistView(data, offset);
      if (last) {
        socket.add(DoubaoAsrProtocol.frame(
            DoubaoAsrProtocol.audioOnlyRequest, rest,
            last: true));
      } else if (rest.isNotEmpty) {
        _pending.add(rest);
      }
    } catch (error) {
      _fail(const AsrException('语音识别连接中断，请再说一次'));
    }
  }

  void _onData(dynamic data) {
    if (data is! List<int>) return;
    final DoubaoAsrMessage message;
    try {
      message = DoubaoAsrProtocol.parse(data);
    } catch (error) {
      debugPrint('[DoubaoAsr] bad frame: $error');
      return;
    }
    if (message.isError) {
      debugPrint('[DoubaoAsr] server error ${message.errorCode} ${message.errorMessage}');
      _fail(AsrException('语音识别服务返回错误（${message.errorCode}）'));
      return;
    }
    final text = message.text;
    if (text != _text) {
      _text = text;
      if (!_final.isCompleted) _onPartial?.call(text);
    }
    final definite = message.definiteCount;
    if (definite > _definite) {
      _definite = definite;
      if (!_finishing) _onEndpoint?.call();
    }
    if (message.last) _complete(_text);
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
      // 还没连上时，连上之后 _connect 会先 _flush；这里等连接好了再发最后一包
      _sendLastWhenReady();
    }
    return _final.future.timeout(_owner.finalTimeout, onTimeout: () {
      _close();
      if (_text.isNotEmpty) return AsrService.cleanTranscript(_text);
      throw const AsrException('语音识别超时，请再说一次');
    });
  }

  Future<void> _sendLastWhenReady() async {
    final deadline = DateTime.now().add(_owner.connectTimeout);
    while (_socket == null && !_closed && !_final.isCompleted) {
      if (DateTime.now().isAfter(deadline)) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    if (!_closed && !_final.isCompleted) _flush(last: true);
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
    if (!_final.isCompleted) {
      _final.complete('');
    }
    _close();
  }
}
