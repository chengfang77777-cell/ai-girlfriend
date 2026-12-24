import 'dart:async';

import '../data/deepseek_api.dart';

/// 你话音刚落、还没确定说完的时候，她就先开始想的那条回复。
///
/// 写出来的字先攒着，不显示也不念。等确认你说的就是这句，用 [attach] 接上：攒着的字一次交出去，
/// 后面的照常边写边出。你又接着往下说了，就 [cancel] 扔掉重来。
class AheadReply {
  AheadReply(this.text);

  /// 当时听到的那句话
  final String text;
  final CancelToken token = CancelToken();

  final _buffer = StringBuffer();
  final _result = Completer<Map<String, String>>();
  ({String? emotion, String? action})? _meta;
  void Function(String delta)? _onDelta;
  void Function(String? emotion, String? action)? _onMeta;

  /// 开始想。[ask] 拿到的两个回调和令牌要原样传给模型客户端。
  void start(
      Future<Map<String, String>> Function(
              void Function(String delta) onDelta,
              void Function(String? emotion, String? action) onMeta,
              CancelToken token)
          ask) {
    ask((delta) {
      final forward = _onDelta;
      forward == null ? _buffer.write(delta) : forward(delta);
    }, (emotion, action) {
      _meta = (emotion: emotion, action: action);
      _onMeta?.call(emotion, action);
    }, token)
        .then(_result.complete, onError: _result.completeError);
    // 扔掉的那些没人等结果，出错不要变成未处理的异步错误
    _result.future.ignore();
  }

  /// 标点、空格、大小写不同算同一句：识别的最终结果常常只是补了个句号。
  bool matches(String other) => _plain(other) == _plain(text);

  static String _plain(String text) => text
      .replaceAll(RegExp(r'[\s，。！？、,.!?~～…·；;：:“”"‘’\-—]+'), '')
      .toLowerCase();

  /// 就是这句：把攒着的交出来，后面的接着给。
  Future<Map<String, String>> attach({
    void Function(String delta)? onDelta,
    void Function(String? emotion, String? action)? onMeta,
  }) {
    final meta = _meta;
    if (meta != null) onMeta?.call(meta.emotion, meta.action);
    final written = _buffer.toString();
    _buffer.clear();
    if (written.isNotEmpty) onDelta?.call(written);
    _onMeta = onMeta;
    _onDelta = onDelta ?? (_) {};
    return _result.future;
  }

  void cancel() => token.cancel();
}
