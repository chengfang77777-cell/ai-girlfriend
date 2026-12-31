import 'dart:async';
import 'dart:typed_data';

import '../models/character.dart';
import '../models/message.dart';
import 'deepseek_api.dart';
import 'llm_provider.dart';

/// “自动（免费优先）”用的客户端：这个模型的免费额度用完时，当场换下一个模型
/// 把这次请求做完，你不会看到报错。
///
/// 看图（describeScreen / lookCloser）内部走 [completeText]，所以也会跟着换。
class AutoLlmApi extends DeepSeekApi {
  AutoLlmApi({
    required super.apiKey,
    required super.provider,
    super.client,
    super.maxRetries,
    super.onUsage,
    required this.next,
    this.backup,
    this.onBackupUsed,
    this.patience = const Duration(milliseconds: 1200),
  });

  /// 记下这个模型不能用了，返回换上的下一个；没有可换的返回 null。
  final DeepSeekApi? Function(ApiRequestException error) next;

  /// 主力卡住时顶上的另一个免费模型；没有就是 null。
  final DeepSeekApi? Function()? backup;

  /// 这句话是备用模型回的（写日志用），参数是它的 id。
  final void Function(String id)? onBackupUsed;

  /// 主力这么久还没写出第一个字，就让备用的也开始想，谁先写出来用谁。
  /// 快的时候 1.2 秒左右就有字，慢的时候 2～4 秒，还遇到过一次一百秒；两个都是免费额度。
  final Duration patience;

  int _running = 0;
  bool _disposeWanted = false;

  /// 换个模型就能好的错误：免费额度用完、账户欠费、模型下线。
  /// 密钥不对不算：那要提示用户去改。
  static bool switchable(ApiRequestException error) =>
      accountProblemMessages.contains(error.message) ||
      error.statusCode == 404;

  Future<T> _run<T>(Future<T> Function() mine,
      Future<T> Function(DeepSeekApi other) elsewhere) async {
    _running++;
    try {
      return await mine();
    } on ApiRequestException catch (error) {
      if (!switchable(error)) rethrow;
      final other = next(error);
      if (other == null) rethrow;
      return await elsewhere(other);
    } finally {
      _running--;
      if (_disposeWanted && _running == 0) super.dispose();
    }
  }

  /// 备用的也先把连接建好：不然轮到它上场时还得先握手，白等半秒。
  @override
  Future<void> warmUp() async {
    final other = backup?.call();
    await Future.wait([super.warmUp(), if (other != null) other.warmUp()]);
  }

  @override
  Future<Map<String, String>> sendMessage({
    required Character character,
    required List<Message> history,
    required String userMessage,
    String? additionalSystemPrompt,
    Uint8List? imageJpeg,
    List<Uint8List>? images,
    void Function(String delta)? onReplyDelta,
    void Function(String? emotion, String? action)? onMeta,
    CancelToken? cancelToken,
    ReplyTuning? tuning,
  }) {
    Future<Map<String, String>> ask(
            Future<Map<String, String>> Function({
              required Character character,
              required List<Message> history,
              required String userMessage,
              String? additionalSystemPrompt,
              Uint8List? imageJpeg,
              List<Uint8List>? images,
              void Function(String delta)? onReplyDelta,
              void Function(String? emotion, String? action)? onMeta,
              CancelToken? cancelToken,
              ReplyTuning? tuning,
            }) send,
            void Function(String delta)? onDelta,
            void Function(String? emotion, String? action)? onMeta,
            CancelToken? token) =>
        send(
          character: character,
          history: history,
          userMessage: userMessage,
          additionalSystemPrompt: additionalSystemPrompt,
          imageJpeg: imageJpeg,
          images: images,
          onReplyDelta: onDelta,
          onMeta: onMeta,
          cancelToken: token,
          tuning: tuning,
        );
    Future<Map<String, String>> main(
            void Function(String delta)? onDelta,
            void Function(String? emotion, String? action)? onMeta,
            CancelToken? token) =>
        _run(() => ask(super.sendMessage, onDelta, onMeta, token),
            (other) => ask(other.sendMessage, onDelta, onMeta, token));
    final other = onReplyDelta == null ? null : backup?.call();
    if (other == null ||
        ((imageJpeg != null || (images?.isNotEmpty ?? false)) &&
            !other.supportsVision)) {
      return main(onReplyDelta, onMeta, cancelToken);
    }
    return _firstToSpeak([
      main,
      (onDelta, onMeta, token) => ask(other.sendMessage, onDelta, onMeta, token),
    ], other.provider.id, onReplyDelta!, onMeta, cancelToken);
  }

  /// [asks] 是主力和备用。主力先走，卡住（或出错）了备用才开始；谁先写出字就用谁的，
  /// 另一个马上停掉。
  Future<Map<String, String>> _firstToSpeak(
      List<
              Future<Map<String, String>> Function(
                  void Function(String delta)? onDelta,
                  void Function(String? emotion, String? action)? onMeta,
                  CancelToken? token)>
          asks,
      String backupId,
      void Function(String delta) onReplyDelta,
      void Function(String? emotion, String? action)? onMeta,
      CancelToken? cancelToken) {
    final result = Completer<Map<String, String>>();
    final tokens = [CancelToken(), CancelToken()];
    final started = [false, false];
    var running = 0;
    int? winner;
    Object? failure;
    Timer? timer;

    void win(int index) {
      if (winner != null) return;
      winner = index;
      timer?.cancel();
      tokens[1 - index].cancel();
      if (index == 1) onBackupUsed?.call(backupId);
    }

    void launch(int index) {
      if (started[index] || winner != null || result.isCompleted) return;
      started[index] = true;
      running++;
      asks[index]((delta) {
        win(index);
        if (winner == index) onReplyDelta(delta);
      }, (emotion, action) {
        win(index);
        if (winner == index) onMeta?.call(emotion, action);
      }, tokens[index])
          .then((reply) {
        win(index);
        if (winner == index && !result.isCompleted) result.complete(reply);
      }, onError: (Object error) {
        running--;
        if (result.isCompleted) return;
        if (winner == index) return result.completeError(error);
        if (winner != null) return;
        failure ??= error;
        // 密钥不对这类错误换一个也一样，直接告诉用户
        if (index == 0 && error is! ApiRequestException) launch(1);
        if (running == 0) result.completeError(failure!);
      });
    }

    cancelToken?.addListener(() {
      timer?.cancel();
      for (final token in tokens) {
        token.cancel();
      }
      if (!result.isCompleted) {
        result.completeError(const CancelledException());
      }
    });
    timer = Timer(patience, () => launch(1));
    launch(0);
    return result.future.whenComplete(() => timer?.cancel());
  }

  @override
  Future<Map<String, String>> proactiveMessage({
    required Character character,
    required List<Message> history,
    required String situation,
    required String reason,
    List<String> recentLines = const [],
    Uint8List? imageJpeg,
    List<Uint8List>? images,
    bool seesScreen = true,
    bool insist = false,
    bool touch = false,
    ReplyTuning? tuning,
  }) {
    Future<Map<String, String>> ask(
            Future<Map<String, String>> Function({
              required Character character,
              required List<Message> history,
              required String situation,
              required String reason,
              List<String> recentLines,
              Uint8List? imageJpeg,
              List<Uint8List>? images,
              bool seesScreen,
              bool insist,
              bool touch,
              ReplyTuning? tuning,
            }) send) =>
        send(
          character: character,
          history: history,
          situation: situation,
          reason: reason,
          recentLines: recentLines,
          imageJpeg: imageJpeg,
          images: images,
          seesScreen: seesScreen,
          insist: insist,
          touch: touch,
          tuning: tuning,
        );
    return _run(() => ask(super.proactiveMessage),
        (other) => ask(other.proactiveMessage));
  }

  @override
  Future<String> completeText({
    required List<Map<String, dynamic>> messages,
    int maxTokens = 600,
    double temperature = 0.3,
    bool json = false,
  }) =>
      _run(
          () => super.completeText(
              messages: messages,
              maxTokens: maxTokens,
              temperature: temperature,
              json: json),
          (other) => other.completeText(
              messages: messages,
              maxTokens: maxTokens,
              temperature: temperature,
              json: json));

  /// 换模型时旧的这个会被释放；还有没做完的请求就等做完再关，免得把它们掐断。
  @override
  void dispose() {
    if (_running > 0) {
      _disposeWanted = true;
    } else {
      super.dispose();
    }
  }
}
