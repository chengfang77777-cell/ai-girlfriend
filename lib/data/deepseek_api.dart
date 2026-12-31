import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpClient;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:flutter/foundation.dart';
import '../core/constants.dart';
import '../domain/companion/companion_tools.dart';
import '../models/character.dart';
import '../models/message.dart';
import 'llm_provider.dart';

/// 这一轮请求的特别要求（游戏、看剧陪伴用：要快、要准，不要被旧话带偏）。
class ReplyTuning {
  const ReplyTuning({
    this.imageNote,
    this.historyLimit,
    this.historyWindow,
    this.temperature,
    this.maxTokens,
  });

  /// 每张图分别是什么，和你的话写在一起
  final String? imageNote;

  /// 最多带几条以前的聊天，以及多久以前的就不带了
  final int? historyLimit;
  final Duration? historyWindow;

  final double? temperature;
  final int? maxTokens;

  List<Message> trim(List<Message> history, DateTime now) {
    final window = historyWindow;
    final recent = window == null
        ? history
        : [
            for (final m in history)
              if (now.difference(m.timestamp) <= window) m
          ];
    final limit = historyLimit;
    return limit == null || recent.length <= limit
        ? recent
        : recent.sublist(recent.length - limit);
  }
}

/// OpenAI 兼容 Chat API 封装（默认 DeepSeek，可通过 [provider] 切换到小米 MiMo）
///
/// 架构设计要点：
/// 1. 连接池管理：复用HTTP客户端减少连接开销
/// 2. 请求超时控制：防止无限等待
/// 3. 滑动窗口上下文：自动管理历史消息数量
/// 4. 错误重试机制：指数退避策略
/// 5. JSON Mode：结构化响应解析
///
/// 提示词构建（system prompt、上下文窗口）与回复后处理（情绪/动作修正、
/// 括号清理、JSON 解析）对**所有供应商完全一致**，仅 baseUrl / 模型名 /
/// 认证头 / 生成长度参数名按 [provider] 差异化。
class DeepSeekApi {
  final String apiKey;

  /// 当前使用的模型供应商（默认 DeepSeek）
  final LlmProvider provider;

  final http.Client _client;
  final int _maxRetries;
  final Duration _baseTimeout;

  // 请求计数器用于监控
  int _requestCount = 0;
  int _errorCount = 0;
  DateTime _lastResetTime = DateTime.now();

  /// 每次请求成功后回报 Token 用量（prompt、completion），用于设置页的用量统计。
  void Function(int promptTokens, int completionTokens)? onUsage;

  DeepSeekApi({
    required this.apiKey,
    this.provider = LlmProvider.deepseek,
    http.Client? client,
    int maxRetries = 3,
    Duration? baseTimeout,
    this.onUsage,
  })  : _client = client ??
            IOClient(HttpClient()..idleTimeout = _connectionIdle),
        _maxRetries = maxRetries,
        _baseTimeout =
            baseTimeout ?? Duration(seconds: AppConstants.apiTimeout);

  /// 空闲的连接留这么久：默认只留 15 秒，聊天的间隔往往更长，每句话都要重新握手。
  static const _connectionIdle = Duration(seconds: 75);
  DateTime? _lastRequestAt;

  /// 你开始打字、开始说话时调用：先把连接建好，等会儿那句话少等一次握手。
  /// 只取一次模型列表，不产生用量；失败不要紧。
  Future<void> warmUp() async {
    final last = _lastRequestAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 60)) {
      return;
    }
    _lastRequestAt = DateTime.now();
    try {
      final response = await _client.send(
          http.Request('GET', Uri.parse('${provider.baseUrl}/models'))
            ..headers.addAll(_buildHeaders()));
      await response.stream.drain<void>();
    } catch (error) {
      debugPrint('Model warm-up failed: $error');
    }
  }

  /// 当前供应商能不能看图
  bool get supportsVision => provider.supportsVision;

  /// 主动开口时模型收到的“用户轮”占位：真实用户此刻并没有说话。
  static const proactiveUserTurn = '（我现在没有说话。请按上面的要求，决定要不要主动跟我说一句。）';

  /// 她连续说了两句（上一句是她主动开口）时，补在两句之间的占位，保持轮次交替。
  static const silentUserTurn = '（我在忙，没有说话）';

  /// 两条消息隔了这么久以上，就告诉她隔了多久（聊天记录本身不带时间）。
  static const quietGap = Duration(minutes: 30);

  /// “约 4 小时”这类说法。
  static String gapText(Duration gap) {
    if (gap.inDays >= 1) return '约${gap.inDays}天';
    if (gap.inHours >= 1) return '约${gap.inHours}小时';
    return '约${gap.inMinutes}分钟';
  }

  /// 插在历史消息之间、隔了很久的地方。
  static String gapNote(Duration gap) => '（这之间隔了${gapText(gap)}）';

  /// 发送消息到AI，返回结构化回复
  ///
  /// [imageJpeg] / [images] 不为空且供应商支持看图时，会把截图和用户的话一起发给模型。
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
  }) async {
    _validateInput(character, userMessage);
    _resetCounterIfNeeded();
    _lastRequestAt = DateTime.now();

    final url = Uri.parse(_buildApiUrl());
    final messages = _buildMessages(
        character,
        tuning?.trim(history, DateTime.now()) ?? history,
        userMessage,
        additionalSystemPrompt,
        imageJpeg: imageJpeg,
        images: images,
        imageNote: tuning?.imageNote);
    final requestBody = _buildRequestBody(messages,
        maxTokens: tuning?.maxTokens, temperature: tuning?.temperature);

    Map<String, String> result;
    int attempt = 0;

    final lately = [
      for (final m in history.reversed.where((m) => m.role == 'assistant').take(3))
        m.content,
    ];

    // 流式：一边收一边把 reply 里的字交出去（用来边写边读）。只试一次；
    // 还没交出任何字就失败时，退回下面普通的整段请求。
    if (onReplyDelta != null) {
      var emitted = false;
      // 最近用称呼开过头：开头那几个字先扣住，看清是不是又一样
      final calls = {
        for (final line in lately)
          if (_openingCall.firstMatch(line)?.group(1) case final call?) call,
      };
      StringBuffer? opening = calls.isEmpty ? null : StringBuffer();
      void release() {
        final held = opening;
        opening = null;
        if (held == null || held.isEmpty) return;
        final text = dropRepeatedCall(held.toString(), lately);
        if (text.isEmpty) return;
        emitted = true;
        onReplyDelta(text);
      }

      try {
        result = await _executeStreamRequest(
            url,
            requestBody,
            (delta) {
              final held = opening;
              if (held == null) {
                emitted = true;
                onReplyDelta(delta);
                return;
              }
              held.write(delta);
              final text = held.toString();
              // 还可能是同一个称呼就接着等，不可能了马上放出去
              final maybe = calls.any((call) =>
                  '$call，'.startsWith(text) || '$call,'.startsWith(text));
              if (!maybe) release();
            },
            // 表情按最终会用的结果交出去（只取决于模型给的值和你这句话），
            // 免得说到一半又被事后修正换一次脸
            onMeta == null
                ? null
                : (emotion, action) => onMeta(
                    _correctEmotionWithContext(
                        emotion ?? 'neutral', userMessage),
                    _sanitizeAction(action)),
            cancelToken: cancelToken);
        release();
        _requireWords(result);
        _requestCount++;
        return _postProcess(result, userMessage, lately);
      } on CancelledException {
        rethrow;
      } on ApiRequestException {
        // 密钥不对、请求被拒绝：换成整段请求再试也一样，直接报出去
        _errorCount++;
        rethrow;
      } catch (error) {
        if (cancelToken?.isCancelled ?? false) throw const CancelledException();
        _errorCount++;
        debugPrint('Streaming request failed: $error');
        if (emitted) rethrow;
      }
    }

    while (attempt < _maxRetries) {
      if (cancelToken?.isCancelled ?? false) throw const CancelledException();
      attempt++;
      try {
        result = await _executeRequest(url, requestBody, attempt);
        _requireWords(result);
        _requestCount++;
        return _postProcess(result, userMessage, lately);
      } on ApiRequestException {
        _errorCount++;
        rethrow;
      } on TimeoutException {
        _errorCount++;
        debugPrint('Request timeout (attempt $attempt/$_maxRetries)');
        if (attempt >= _maxRetries) rethrow;
        await Future.delayed(Duration(seconds: attempt * 2)); // 指数退避
      } on http.ClientException catch (e) {
        _errorCount++;
        debugPrint('HTTP client error: $e (attempt $attempt/$_maxRetries)');
        if (attempt >= _maxRetries) rethrow;
        await Future.delayed(Duration(seconds: attempt * 3));
      } catch (e) {
        _errorCount++;
        debugPrint('Unexpected error: $e (attempt $attempt/$_maxRetries)');
        if (attempt >= _maxRetries) rethrow;
        await Future.delayed(Duration(seconds: attempt * 2));
      }
    }

    throw Exception('All API attempts failed after $_maxRetries retries');
  }

  /// 回来的是空话：当作没回上来（会重试），别留一个空气泡。
  static void _requireWords(Map<String, String> result) {
    if ((result['reply'] ?? '').trim().isEmpty) {
      throw const FormatException('回复是空的');
    }
  }

  Map<String, String> _postProcess(
      Map<String, String> result, String userMessage, List<String> lately) {
    // 后处理：限制括号动作描写数量，避免长篇大论式的动作戏
    result['reply'] = _limitBracketActions(
        dropRepeatedCall(result['reply'] ?? '', lately));
    // 根据用户消息修正emotion（用户说难过时AI不应该开心）
    result['emotion'] = _correctEmotionWithContext(
        result['emotion'] ?? 'neutral', userMessage);
    // 当AI没有显式给出具体动作时，根据语义推断身体动作
    result['action'] = _resolveAction(
        result['action'] ?? 'talk', result['reply'] ?? '', userMessage);
    return result;
  }

  /// 服务端是否接受 stream_options（要它在流的最后带上用量）。
  /// 第一次被拒绝（400）后记下来，之后不再带。
  bool _streamUsageAccepted = true;

  /// 流式请求：边收边解析 JSON 里的 reply 字段，把新出现的字交给 [onDelta]；
  /// emotion / action 一旦能读到就交给 [onMeta]（只交一次）。
  Future<Map<String, String>> _executeStreamRequest(
    Uri url,
    Map<String, dynamic> requestBody,
    void Function(String delta) onDelta,
    void Function(String? emotion, String? action)? onMeta, {
    CancelToken? cancelToken,
  }) async {
    for (;;) {
      if (cancelToken?.isCancelled ?? false) throw const CancelledException();
      final withUsage = _streamUsageAccepted;
      final request = http.Request('POST', url)
        ..headers.addAll(_buildHeaders())
        ..body = jsonEncode({
          ...requestBody,
          'stream': true,
          if (withUsage) 'stream_options': {'include_usage': true},
        });
      final response = await _client.send(request).timeout(_baseTimeout);
      if (cancelToken?.isCancelled ?? false) {
        // 不要了：把连接断开，别让它在后台接着写
        unawaited(response.stream.listen(null).cancel());
        throw const CancelledException();
      }
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        if (response.statusCode == 400 && withUsage) {
          _streamUsageAccepted = false;
          continue;
        }
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw ApiRequestException(
              authFailureMessage(body),
              statusCode: response.statusCode);
        }
        throw http.ClientException(
            'Stream failed: ${response.statusCode} $body', url);
      }
      final parser = StreamedReplyParser();
      var metaSent = false;
      int? promptTokens, completionTokens;
      final lines = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(_baseTimeout);
      await for (final line in lines) {
        if (cancelToken?.isCancelled ?? false) throw const CancelledException();
        if (!line.startsWith('data:')) continue;
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;
        final Map<String, dynamic> chunk;
        try {
          chunk = jsonDecode(payload) as Map<String, dynamic>;
        } catch (_) {
          continue;
        }
        final usage = chunk['usage'];
        if (usage is Map) {
          promptTokens = (usage['prompt_tokens'] as num?)?.toInt();
          completionTokens = (usage['completion_tokens'] as num?)?.toInt();
        }
        final choices = chunk['choices'];
        if (choices is! List || choices.isEmpty) continue;
        final delta = (choices.first as Map?)?['delta'];
        final piece = delta is Map ? delta['content'] : null;
        if (piece is! String || piece.isEmpty) continue;
        final text = parser.feed(piece);
        if (!metaSent && parser.replyStarted) {
          metaSent = true;
          onMeta?.call(parser.emotion, parser.action);
        }
        if (text.isNotEmpty) onDelta(text);
      }
      if (promptTokens != null || completionTokens != null) {
        onUsage?.call(promptTokens ?? 0, completionTokens ?? 0);
      }
      return _parseResponse(jsonEncode({
        'choices': [
          {
            'message': {'content': parser.content}
          }
        ]
      }));
    }
  }

  /// 让她决定要不要主动开口。
  ///
  /// [situation] 是“此刻的情况”（时间、屏幕日志、记忆），[reason] 是触发原因，
  /// [recentLines] 是她最近主动说过的话（避免重复）。只请求一次、不重试：
  /// 错过一次搭话没有代价，重试反而可能在不合适的时候开口。
  ///
  /// 返回的 map 比 [sendMessage] 多一个 `speak`（'true' / 'false'）。
  ///
  /// [insist]：这次该开口（打开应用的招呼、早安晚安、记挂的事），不给“没什么可说就不说”这条退路。
  /// [touch]：起因是我碰了她一下（摸头、戳脸），要她对这个动作做出反应。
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
  }) async {
    _resetCounterIfNeeded();
    final trouble = touch ? null : recentTrouble(history, DateTime.now());
    final rules = [
      '必须完全贴合你自己的人设性格、称呼和口癖说话，展现你独特的魅力与活人感，绝不要像通用客服那样平淡客套。',
      if (touch) ...[
        '只说一句，20字以内。',
        '按你的性格对这个动作做出反应：害羞、撒娇、嗔怪、开心都可以，别讲道理，也别问我在干嘛。',
      ] else ...[
        '只说一句，25字以内，像随口一提，不要长篇大论。',
        if (seesScreen) ...[
          '可以接着屏幕上我正在做的事说，也可以只是关心我一句；不要复述窗口标题。',
          '不要问“你在干嘛”“在忙什么”这种你已经看得到答案的话。',
        ] else
          '可以接着我们最近聊的说（隔了很久的就别接了），也可以只是关心我一句。'
              '你现在看不到我的屏幕，别提屏幕上的事。',
      ],
      if (!touch)
        '先看我们最近几句在聊什么、我是什么心情，接着那个说；别突然换成不相干的话题，也别每次都提节日、天气。',
      if (trouble != null)
        '我刚跟你说过「$trouble」，这件事还没过去：这时候开口就关心这件事，或者安静地陪一句；'
            '不聊节日、吃喝玩乐这些轻松的，不开玩笑，emotion 不用 happy。'
            '你要是还没有主动再问过我一次，这次就问，speak 填 true；已经问过了就别反复追问。',
      if (!touch) '直接说话，别用名字或称呼开头。',
      if (insist)
        '这次要开口，speak 填 true。'
      else
        '如果现在没什么值得说的，或者我明显在专心做事不该被打扰，就不说话。',
      if (recentLines.isNotEmpty) '不要重复你最近主动说过的这些话：${recentLines.join(' / ')}',
    ];
    final prompt = StringBuffer()
      ..writeln(situation.trim())
      ..writeln()
      ..writeln(touch ? '=== 我刚刚跟你互动了一下 ===' : '=== 现在是你主动开口的时机 ===')
      ..writeln(touch
          ? '我没有说话。$reason'
          : '我没有跟你说话，是你自己想找我说句话。起因：$reason')
      ..writeln('要求：');
    for (var i = 0; i < rules.length; i++) {
      prompt.writeln('${i + 1}. ${rules[i]}');
    }
    prompt
      ..writeln('回复必须是合法 JSON，比平时多一个 speak 字段：')
      ..writeln(
          '{"speak": true, "reply": "要说的话", "emotion": "neutral", "action": "talk"}')
      ..writeln(
          '决定不说话时：{"speak": false, "reply": "", "emotion": "neutral", "action": "talk"}');

    // 主动开口不需要太长的上下文，少带历史能更快、更省
    final recent =
        history.length > 12 ? history.sublist(history.length - 12) : history;
    final messages = _buildMessages(
        character,
        tuning?.trim(recent, DateTime.now()) ?? recent,
        proactiveUserTurn,
        prompt.toString(),
        imageJpeg: imageJpeg,
        images: images,
        imageNote: tuning?.imageNote);
    final body = _buildRequestBody(messages,
        maxTokens: tuning?.maxTokens ?? 400, temperature: tuning?.temperature);
    final raw = await _postRaw(Uri.parse(_buildApiUrl()), body, 1);
    _requestCount++;
    final result = _parseResponse(raw);
    final speak = _parseSpeak(raw);
    final reply = dropRepeatedCall(
        _limitBracketActions(result['reply'] ?? ''), recentLines);
    return {
      'speak': speak && reply.trim().isNotEmpty ? 'true' : 'false',
      'reply': reply,
      'emotion': _correctEmotionWithContext(
          result['emotion'] ?? 'neutral', trouble ?? ''),
      'action': _resolveAction(result['action'] ?? 'talk', reply, ''),
    };
  }

  /// 用一句话描述截图里用户正在做的事，写进屏幕日志。不支持看图时返回 null。
  ///
  /// [detailed] 为 true 时看得细一些（两三句话，带上关键的文字和数字）：
  /// 语言模型自己看不到截图、要靠这段文字回答“这局怎么样”“这个报错是什么”时用。
  Future<String?> describeScreen(Uint8List jpeg,
      {String hint = '', bool detailed = false}) async {
    if (!provider.supportsVision) return null;
    final ask = detailed
        ? '用两三句话、总共不超过120字的中文说明我正在做什么，'
            '按「当前画面 + 关键数字/文字（血量护甲、剩余小队、击杀伤害、报错行号或对话标题）+ 刚发生的动作」客观写出；'
            '看不清的不要猜。'
        : '用一句不超过50字的中文客观记录当前核心状态（应用/游戏、具体界面事件、明确可见的血量/比分/报错关键词），看不清的不要猜。';
    final text = await completeText(
      messages: [
        {
          'role': 'system',
          'content': '你负责替一个陪伴角色观察用户的电脑屏幕，只做客观记录。',
        },
        {
          'role': 'user',
          'content': [
            _imagePart(jpeg),
            {
              'type': 'text',
              'text': '这是我电脑屏幕的截图${hint.trim().isEmpty ? '' : '，前台窗口是：$hint'}。'
                  '$ask'
                  '不要评价，不要抄录账号、密码、聊天原文等隐私内容，'
                  '纯灰的矩形是她自己的窗口，忽略它。'
                  '${detailed ? '只输出这段话。' : '只输出这一句话。'}',
            },
          ],
        },
      ],
      maxTokens: detailed ? 320 : 160,
      temperature: 0.2,
    );
    final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return line.isEmpty ? null : line;
  }

  /// 你问到屏幕上的某块东西时，让识图模型带着你的原话去看（截图是高清的）：
  /// 找到你说的那块地方，针对问题具体回答，文字和数字照原样写出来。
  /// 语言模型自己看不到截图时用；不支持看图时返回 null。
  Future<String?> lookCloser(Uint8List jpeg,
      {required String question, String hint = ''}) async {
    if (!provider.supportsVision) return null;
    final text = await completeText(
      messages: [
        {
          'role': 'system',
          'content': '你替一个陪伴角色看用户的电脑屏幕，帮她回答用户关于屏幕的问题。只陈述看到的事实。',
        },
        {
          'role': 'user',
          'content': [
            _imagePart(jpeg),
            {
              'type': 'text',
              'text': '这是我电脑屏幕的高清截图${hint.trim().isEmpty ? '' : '，前台窗口是：$hint'}。'
                  '我问的是：「${question.trim()}」\n'
                  '先找到我说的那块地方（我提到的位置、窗口、按钮、文字、行号；没说位置就找和问题最相关的部分），'
                  '再针对我的问题具体回答：那里显示的是什么，上面的文字、数字、报错照原样写出来（太长就写关键部分），'
                  '能看出来的结论也写上。看不清或找不到就直说，不要猜。'
                  '不要抄录密码、验证码、银行卡号这类敏感信息。纯灰的矩形是她自己的窗口，忽略它。'
                  '用不超过300字的中文回答，只输出回答本身。',
            },
          ],
        },
      ],
      maxTokens: 700,
      temperature: 0.2,
    );
    final answer = text.trim();
    return answer.isEmpty ? null : answer;
  }

  /// 照着一张图抄出内容（课表截图），要求对方只写 JSON。不支持看图时抛 [StateError]。
  Future<String> readImage(Uint8List image,
      {required String system, required String ask}) {
    if (!provider.supportsVision) throw StateError('这个模型看不了图');
    return completeText(messages: [
      {'role': 'system', 'content': system},
      {
        'role': 'user',
        'content': [
          _imagePart(image),
          {'type': 'text', 'text': ask},
        ],
      },
    ], maxTokens: 4000, temperature: 0);
  }

  /// 不带角色设定的一次性补全（看图记日志、整理记忆等后台任务用）。
  /// [json] 为 true 时开启 JSON 模式。只请求一次。
  Future<String> completeText({
    required List<Map<String, dynamic>> messages,
    int maxTokens = 600,
    double temperature = 0.3,
    bool json = false,
  }) async {
    _resetCounterIfNeeded();
    final body = <String, dynamic>{
      'model': provider.model,
      'messages': messages,
      'temperature': provider.fixedTemperature ?? temperature,
      if (json) 'response_format': {'type': 'json_object'},
    };
    body[provider.useMaxCompletionTokens
        ? 'max_completion_tokens'
        : 'max_tokens'] = maxTokens;
    body.addAll(provider.thinkingOffBody);
    final raw = await _postRaw(Uri.parse(_buildApiUrl()), body, 1);
    _requestCount++;
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final choices = data['choices'];
    if (choices is! List || choices.isEmpty) return '';
    return (choices[0]['message']?['content'] as String?)?.trim() ?? '';
  }

  /// OpenAI 兼容的图片内容块（Base64 Data URL，MiMo 图片理解文档 2026-11-10 核对）。
  /// 高清截图超过模型默认的像素上限时带上 [LlmProvider.fineImageDetail]，
  /// 否则模型会先把它缩小，小字又看不清了。
  Map<String, dynamic> _imagePart(Uint8List jpeg) {
    final fine = provider.fineImageDetail;
    final size = fine == null ? null : jpegSize(jpeg);
    return {
      'type': 'image_url',
      'image_url': {
        'url': 'data:image/jpeg;base64,${base64Encode(jpeg)}',
        if (fine != null &&
            size != null &&
            size.width * size.height > fine.abovePixels)
          'detail': fine.mode,
      },
    };
  }

  /// 从 JPEG 的帧头（SOF）读出宽高；读不出来返回 null。
  static ({int width, int height})? jpegSize(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0xFF || bytes[1] != 0xD8) return null;
    var i = 2;
    while (i + 9 < bytes.length) {
      if (bytes[i] != 0xFF) return null;
      final marker = bytes[i + 1];
      if (marker == 0xFF) {
        i++; // 填充字节
        continue;
      }
      final isFrame = marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isFrame) {
        return (
          height: (bytes[i + 5] << 8) | bytes[i + 6],
          width: (bytes[i + 7] << 8) | bytes[i + 8],
        );
      }
      i += 2 + ((bytes[i + 2] << 8) | bytes[i + 3]);
    }
    return null;
  }

  /// 从主动开口的回复里读出 speak；读不出来时按“要说”处理，由 reply 是否为空兜底。
  bool _parseSpeak(String responseBody) {
    try {
      final data = jsonDecode(responseBody) as Map<String, dynamic>;
      var content = data['choices'][0]['message']['content'] as String;
      content = content
          .replaceAll(RegExp(r'```json\s*'), '')
          .replaceAll(RegExp(r'```'), '')
          .trim();
      final parsed = jsonDecode(content);
      if (parsed is! Map) return true;
      final speak = parsed['speak'];
      if (speak is bool) return speak;
      if (speak is String) return speak.trim().toLowerCase() != 'false';
      return true;
    } catch (_) {
      return true;
    }
  }

  /// 限制回复中的括号动作描写：
  /// 1. 只保留第一处括号（后面的全部删掉）
  /// 2. 保留的那处若超过10个字（长篇动作/心理描写），也直接删掉
  String _limitBracketActions(String reply) {
    final bracketReg = RegExp(r'[（(][^）)]*[）)]');
    var count = 0;
    final result = reply.replaceAllMapped(bracketReg, (m) {
      count++;
      if (count > 1) return ''; // 只留第一处
      final inner = m.group(0)!;
      // 括号内容过长（去掉括号本身后超过10字）视为长篇描写，删除
      return (inner.length - 2) > 10 ? '' : inner;
    });
    // 清理删除括号后可能出现的多余空格
    return result.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  /// 构建API URL（OpenAI 兼容路径，按供应商替换根地址）
  String _buildApiUrl() {
    return '${provider.baseUrl}/chat/completions';
  }

  /// 构建消息列表
  List<Map<String, dynamic>> _buildMessages(
    Character character,
    List<Message> history,
    String userMessage,
    String? additionalSystemPrompt, {
    Uint8List? imageJpeg,
    List<Uint8List>? images,
    String? imageNote,
  }) {
    final messages = <Map<String, dynamic>>[];

    // System Prompt - 角色设定
    messages.add({
      'role': 'system',
      'content': character.buildSystemPrompt(),
    });

    final modeContext = additionalSystemPrompt?.trim();

    // 滑动窗口：只保留最近的对话。超出上限时一次裁掉 10 条（保留 20~29 条），
    // 这样连续十来轮里“角色设定 + 历史”这段开头都不变，模型服务端的前缀缓存
    // 能命中，首字更快、也更省钱（逐条滑动的话每一轮开头都变，缓存全失效）。
    final recentHistory = recentWindow(history);

    // 添加历史消息
    Message? previous;
    for (final msg in recentHistory) {
      // 她主动开口后会出现连续两条 assistant；补一条用户占位保持轮次交替，
      // 也让模型知道那句话是她自己先开的口。
      if (msg.role != 'user' &&
          messages.isNotEmpty &&
          messages.last['role'] == 'assistant') {
        messages.add({'role': 'user', 'content': silentUserTurn});
      }
      // 隔了很久的地方标出来，免得她把几小时前的话当成刚才（只取决于历史本身，不影响前缀缓存）
      final gap = previous == null
          ? Duration.zero
          : msg.timestamp.difference(previous.timestamp);
      if (gap >= quietGap) {
        messages.add({'role': 'system', 'content': gapNote(gap)});
      }
      previous = msg;
      messages.add({
        'role': msg.role == 'user' ? 'user' : 'assistant',
        // Plain assistant history teaches the model to omit the emotion/action
        // envelope on later turns, even when the system prompt asks for JSON.
        'content': msg.role == 'user'
            ? msg.content
            : jsonEncode({
                'reply': msg.content,
                'emotion': _correctEmotion(msg.content, msg.emotion),
                'action': _sanitizeAction(msg.action),
                // 记录里看不到她带过 tool，她就学会了只答应、不去做
                if (CompanionToolParser.parseJsonString(msg.toolJson)
                    case final call?)
                  'tool': call.toJson(),
              }),
      });
    }

    // “此刻的情况”（时间、屏幕记录、记忆）每一轮都会变：放在历史后面、这句话前面，
    // 不打断前面可以缓存的部分，也离这句话最近
    if (modeContext != null && modeContext.isNotEmpty) {
      messages.add({'role': 'system', 'content': modeContext});
    }

    // 当前用户消息；带截图时改用内容块数组（仅支持看图的供应商），支持连续多帧按时间顺序输入
    final frameList = <Uint8List>[
      if (provider.supportsVision) ...[
        if (images != null && images.isNotEmpty)
          ...images.where((frame) => frame.isNotEmpty)
        else if (imageJpeg != null && imageJpeg.isNotEmpty)
          imageJpeg,
      ],
    ];
    final userText = frameList.isNotEmpty && imageNote != null
        ? '（$imageNote）\n$userMessage'
        : frameList.length > 1
        ? '（附带按时间从早到晚的最近 ${frameList.length} 帧屏幕画面，最后一张是此刻最新画面，请结合前后变化判断刚刚发生了什么）\n$userMessage'
        : userMessage;
    messages.add({
      'role': 'user',
      'content': frameList.isNotEmpty
          ? [
              for (final frame in frameList) _imagePart(frame),
              {'type': 'text', 'text': userText},
            ]
          : userMessage,
    });

    return messages;
  }

  /// 发给模型的历史消息：不超过 [AppConstants.contextWindowSize] 条；超出时
  /// 按 10 条一档往前裁（见 [_buildMessages] 里的说明）。
  static List<Message> recentWindow(List<Message> history) {
    const max = AppConstants.contextWindowSize;
    if (history.length <= max) return history;
    const step = 10;
    final keep = max - step + (history.length - (max - step)) % step;
    return history.sublist(history.length - keep);
  }

  /// 构建请求体（提示词内容对两家供应商完全一致）
  Map<String, dynamic> _buildRequestBody(List<Map<String, dynamic>> messages,
      {int? maxTokens, double? temperature}) {
    final body = <String, dynamic>{
      'model': provider.model,
      'messages': messages,
      'temperature': provider.fixedTemperature ??
          temperature ??
          AppConstants.temperature,
      'response_format': {'type': 'json_object'},
    };
    // DeepSeek 使用 max_tokens；MiMo 官方示例使用 max_completion_tokens
    body[provider.useMaxCompletionTokens
        ? 'max_completion_tokens'
        : 'max_tokens'] = maxTokens ?? AppConstants.maxTokens;
    // MiMo v2.6 默认开启深度思考：闲聊不需要，且会拖慢首句、吃掉输出额度
    body.addAll(provider.thinkingOffBody);
    return body;
  }

  /// 执行HTTP请求
  Future<Map<String, String>> _executeRequest(
    Uri url,
    Map<String, dynamic> requestBody,
    int attempt,
  ) async {
    return _parseResponse(await _postRaw(url, requestBody, attempt));
  }

  /// 发出请求并返回原始响应体；非 200 时按状态码抛出异常。
  Future<String> _postRaw(
    Uri url,
    Map<String, dynamic> requestBody,
    int attempt,
  ) async {
    // 带截图时最后一条是内容块数组，只打印文字部分，别把整张图的 Base64 刷进日志
    final lastContent = requestBody['messages'].last['content'];
    final preview = lastContent is List
        ? lastContent
            .where((part) => part is Map && part['type'] == 'text')
            .map((part) => part['text'])
            .join(' ')
        : lastContent;
    debugPrint('AI Request (attempt $attempt): "$preview"');

    final response = await _client
        .post(
          url,
          headers: _buildHeaders(),
          body: jsonEncode(requestBody),
        )
        .timeout(_baseTimeout * (attempt == 1 ? 1 : 1.5)); // 重试时增加超时

    if (response.statusCode == 200) {
      // JSON 按规范就是 UTF-8；不依赖响应头里有没有写 charset，避免中文变乱码
      final text = utf8.decode(response.bodyBytes, allowMalformed: true);
      _reportUsage(text);
      return text;
    } else if (response.statusCode == 429) {
      // 速率限制，等待后重试
      await Future.delayed(Duration(seconds: attempt * 5));
      throw http.ClientException('Rate limited', url);
    } else if (response.statusCode == 401 || response.statusCode == 403) {
      throw ApiRequestException(
          authFailureMessage(response.body),
          statusCode: response.statusCode);
    } else if (response.statusCode >= 500 || response.statusCode == 408) {
      throw http.ClientException('Server error: ${response.statusCode}', url);
    } else {
      // 其余 4xx（参数不对、模型名不存在、余额不足）：再发一遍结果也一样
      throw ApiRequestException(
          'API请求失败(${response.statusCode}): ${response.body}',
          statusCode: response.statusCode);
    }
  }

  void _reportUsage(String responseBody) {
    final report = onUsage;
    if (report == null) return;
    try {
      final usage = (jsonDecode(responseBody) as Map<String, dynamic>)['usage'];
      if (usage is Map) {
        report((usage['prompt_tokens'] as num?)?.toInt() ?? 0,
            (usage['completion_tokens'] as num?)?.toInt() ?? 0);
      }
    } catch (_) {
      // 用量统计失败不影响对话
    }
  }

  /// 构建请求头
  Map<String, String> _buildHeaders() {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'User-Agent': 'AI-Girlfriend/1.0',
    };
    if (apiKey.trim().isNotEmpty) {
      // DeepSeek：Authorization: Bearer；MiMo：api-key；本地 Ollama 等允许空 Key 不发鉴权头
      if (provider.useApiKeyHeader) {
        headers['api-key'] = apiKey;
      } else {
        headers['Authorization'] = 'Bearer $apiKey';
      }
    }
    return headers;
  }

  /// 你这句话明显在说自己难过、累、烦。按整词匹配、前面带否定的不算：
  /// 单个字会撞上“麻烦你”“积累”“笑哭”“不好意思”，把她正常的笑脸改成苦脸。
  static final _userLow = RegExp(r'(?<![不没别]|没有|不是|不算|不会)'
      r'(难过|伤心|难受|委屈|失望|崩溃|想哭|哭了|心累|好累|累死|太累|累坏|累瘫'
      r'|好烦|烦死|心烦|很烦|烦躁|糟透|太糟|不开心|不高兴|撑不住|受不了)');

  /// 你在说一件沉重的事：家里人生病、想家、挨骂、分手、考砸……
  static final _userTrouble = RegExp(r'(?<![不没别]|没有|不是|不算|不会)'
      r'(想家|想我?爸|想我?妈|住院|生病|病了|做手术|去世|过世|分手|失恋|挂科|考砸|没考好'
      r'|被[^，。！？]{0,6}骂|骂了我|被裁|丢了工作|撑不下去|熬不下去)');

  /// 多久以内说过的沉重的事，她主动开口时还要放在心上。
  static const troubleMemory = Duration(hours: 6);

  /// 你最近说过、还没过去的一件沉重的事（原话）；没有时返回 null。
  /// 说完它之后又明说没事了、好多了，就算过去了。
  static String? recentTrouble(List<Message> history, DateTime now) {
    for (final message in history.reversed.take(30)) {
      if (now.difference(message.timestamp) > troubleMemory) return null;
      if (message.role != 'user') continue;
      if (_troubleOver.hasMatch(message.content)) return null;
      if (_userTrouble.hasMatch(message.content) ||
          _userLow.hasMatch(message.content)) {
        final text = message.content.trim().replaceAll(RegExp(r'\s+'), ' ');
        return text.length > 60 ? '${text.substring(0, 60)}…' : text;
      }
    }
    return null;
  }

  static final _troubleOver =
      RegExp(r'没事了|好多了|不难过了|不想家了|出院了|解决了|没那么难受|缓过来');

  static final _openingCall =
      RegExp(r'^\s*([^，,。！？!?…\s]{1,8})[，,]\s*(?=\S)');

  /// 她刚用称呼开过头，这一句又用同一个开头时去掉它：连着几句都是“名字，……”听着像点名。
  static String dropRepeatedCall(String reply, Iterable<String> recentLines) {
    final match = _openingCall.firstMatch(reply);
    if (match == null) return reply;
    final call = match.group(1)!;
    final repeated = recentLines.any((line) =>
        RegExp('^\\s*${RegExp.escape(call)}[，,]').hasMatch(line));
    return repeated ? reply.substring(match.end) : reply;
  }

  /// 你在冲她发火、说伤人的话。“滚”只认单独成句或“给我滚”这类，不认“滚动”“摇滚”。
  static final _userHostile = RegExp(r'给我滚|滚开|滚蛋|滚远|滚吧|滚啊|滚出去'
      r'|(^|[，,。！!？?…\s])滚([，,。！!？?…\s]|$)'
      r'|闭嘴|讨厌你|烦死你|恨你|你走开|给我走开|不理你|不想理你|你有病|你烦不烦');

  /// 你这句话是不是在冲她发火、说伤人的话（心情那边也按这个算，两边对得上）。
  static bool isHostile(String text) => _userHostile.hasMatch(text);

  /// 根据你这句话修正模型给的 emotion，只管两种明显对不上的情况：
  /// 你在说难过 / 累 / 烦，她不该是笑脸（收成平静，说什么由她的话决定）；
  /// 你在冲她发火，她不该笑着或害羞。
  /// 只取决于模型给的值和你这句话，所以流式回复刚开头时就能定下来，不会说到一半换脸。
  String _correctEmotionWithContext(String emotion, String userMsg) {
    final value = _correctEmotion('', emotion);
    if (value == 'happy' && _userLow.hasMatch(userMsg)) return 'neutral';
    if ((value == 'happy' || value == 'thankful') &&
        _userTrouble.hasMatch(userMsg)) {
      return 'neutral';
    }
    if ((value == 'happy' || value == 'shy') &&
        _userHostile.hasMatch(userMsg)) {
      return 'angry';
    }
    return value;
  }

  /// 分析回复文本，修正emotion字段
  /// 当AI返回neutral但文本明显有情绪时，自动修正
  String _correctEmotion(String reply, String emotion) {
    // Respect the model's explicit neutral judgement. Individual words such as
    // 爱好、没有笑 or 不开心 do not imply a smiling facial expression.
    const allowed = {
      'happy',
      'shy',
      'angry',
      'sad',
      'surprised',
      'neutral',
      'refuse',
      'thankful'
    };
    final value = emotion.trim().toLowerCase();
    return allowed.contains(value) ? value : 'neutral';
  }

  /// 将AI返回的动作名收敛到受控词表，未知值一律回退为 'talk'（仅说话、不触发身体动作）
  String _sanitizeAction(String? action) {
    final a = (action ?? 'talk').trim().toLowerCase();
    return allowedActions.contains(a) || roomActions.contains(a) ? a : 'talk';
  }

  /// 能触发的身体动作：talk（只说话）、happy / sad（带情绪的待机动作文件），其余都是
  /// assets/web/js/gesture-library.js 里的真人动作捕捉片段（M）。代码现算的动作（比心、嘘、叉腰……）
  /// 2026-11-16 按用户要求删掉了，模型再给这些名字就当作 talk。
  static const allowedActions = {
    'talk',
    'happy',
    'sad',
    // 真人动作（Mixamo 转来的，和原有的动作文件）
    'nod', 'agree', 'think', 'shrug', 'laugh', 'blow_kiss', 'cheer', 'point', 'bow',
    'surprised', 'salute', 'explain', 'wave_bye', 'greeting', 'thankful', 'angry',
    'yawn', 'clap', 'clapping', 'refuse', 'shake_head',
  };

  /// 在自己房间里才做得出来的（见 room_sense.dart：她真的在房间里时才列给模型看，页面做不了就当没有）
  static const roomActions = {
    'pet_cat', 'look_out', 'stretch_arms', 'write_down', 'read_book', 'swirl_wine', 'water_plants',
    'play_shuttle', 'play_phone', 'wind_magic', 'knead_dough', 'stir_bowl',
  };

  /// 解析最终使用的 action：
  /// 若AI已给出具体动作（非 talk）则尊重AI；否则根据回复/用户语义推断。
  String _resolveAction(String raw, String reply, String userMsg) {
    final a = _sanitizeAction(raw);
    if (a != 'talk') return a;
    return _inferAction(reply, userMsg);
  }

  /// 判断用户是否在向 AI 道谢（而非感谢其他人/事物）。
  /// "谢谢/感谢"后紧跟"你/您" → 对 AI 道谢；
  /// "谢谢/感谢"在句尾或后跟语气词/标点 → 对 AI 道谢；
  /// 后面跟了其他人称、名字或事物（"谢谢小明""感谢大家"）→ 不是对 AI 道谢。
  bool _isThanksToAI(String text) {
    final toYou = RegExp(r'(谢谢|感谢)(你|您)');
    final atEnd = RegExp(r'(谢谢|感谢)(?=[啦呀哦啊呢哈吧嘛～~！!。.?？\s]|$)');
    return toYou.hasMatch(text) || atEnd.hasMatch(text);
  }

  /// 动作语义推断：模型漏给 action（给的是 talk）时，按你的话和她的话里意思很明确的
  /// 说法补一个，让动作和语义对得上；宁可不动也别动错。
  ///
  /// 一律按整词、短语匹配。原来用单个字判断（“牛”“困”“甜”“哭”“唉”“不要”）会撞上
  /// “牛奶”“困难”“甜点”“笑哭”“不要太累”，她一边关心你一边鼓掌、摇头。
  String _inferAction(String reply, String userMsg) {
    // 1) 你明确要的反应
    // 只有你在向她道谢时才触发（“谢谢你/谢谢啦/谢谢”），
    // 感谢其他人或事物（“谢谢小明”“感谢大家”）不触发。
    if (_isThanksToAI(userMsg) ||
        userMsg.contains('道谢') ||
        userMsg.contains('对我好一点') ||
        userMsg.contains('谢谢我')) {
      return 'thankful';
    }
    for (final (pattern, action) in _userActionHints) {
      if (pattern.hasMatch(userMsg)) return action;
    }

    // 2) 她自己话里的意思
    for (final (pattern, action) in _replyActionHints) {
      if (pattern.hasMatch(reply)) return action;
    }

    // 3) 你冲她发火、说伤人的话，她是真生气（与 emotion=angry 一致）
    if (_userHostile.hasMatch(userMsg)) return 'angry';

    // 4) 其余真人动作：只在意思很明确时补
    for (final (pattern, action) in _gestureHints) {
      if (pattern.hasMatch(userMsg)) return action;
    }
    for (final (pattern, action) in _replyGestureHints) {
      if (pattern.hasMatch(reply)) return action;
    }

    return 'talk';
  }

  /// 你让她做的反应（鼓掌、打招呼）
  static final _userActionHints = <(RegExp, String)>[
    (RegExp(r'鼓(个|一下)?掌|为我骄傲|夸夸我|夸我一下|给我点赞'), 'clap'),
    (RegExp(r'打(个|一下)?招呼|问(个)?好|招(招|个|一下)?手'), 'greeting'),
  ];

  /// 她自己话里对得上的动作。排在前面的先算。
  static final _replyActionHints = <(RegExp, String)>[
    (RegExp(r'谢谢(?![他她它]|大家)|太感谢|多亏(了)?你|你真好|好感动'), 'thankful'),
    (
      RegExp(r'太棒了|真棒|好棒|太厉害|好厉害|真厉害|为你鼓掌|给你鼓掌|为你骄傲|给你点赞'
          r'|太牛了|真牛|好牛'),
      'clap'
    ),
    (
      RegExp(r'(^|[，,。！!？?…\s])(不行|不可以|不要啦|别嘛|算了吧)|我才不|才不要'),
      'refuse'
    ),
    (RegExp(r'好久不见|好久没见|回来啦|早上好|晚上好|^你好呀|早安'), 'greeting'),
    (
      RegExp(r'气死我了|烦死了|讨厌死了|真是够了|你给我(等着|站住|闭嘴|过来)|闭嘴'),
      'angry'
    ),
    // 开心：笑声、撒娇、表达喜欢 → happy（播完保持 happy idle 循环）
    (
      RegExp(r'哈哈|嘻嘻|嘿嘿|好耶|太好了|(?<!不)(好|真|很|太)开心|喜欢你|爱你|想你了'),
      'happy'
    ),
    // 难过：委屈、低落、心疼 → sad（播完保持 sad idle 循环）
    (
      RegExp(r'呜呜|(好|很|真|有点)(难过|伤心|委屈|失落)|心疼你|眼泪|想哭'),
      'sad'
    ),
    // 打哈欠：困了、想睡
    (RegExp(r'哈欠|好困|犯困|困了|困死|想睡|瞌睡'), 'yawn'),
  ];

  /// 你明确让她做的动作（“点点头”“鞠个躬”……）
  static final _gestureHints = <(RegExp, String)>[
    (RegExp(r'点(个|一下)?头|点点头'), 'nod'),
    (RegExp(r'鞠(个|一个)?躬'), 'bow'),
    (RegExp(r'敬(个|一个)?礼'), 'salute'),
    (RegExp(r'挥(挥|个|一下)?手|再见|拜拜'), 'wave_bye'),
    (RegExp(r'加(个)?油'), 'cheer'),
    (RegExp(r'飞(个|一个)?吻|亲(我)?(一个|一下)'), 'blow_kiss'),
  ];

  /// 她自己说的话里意思很明确的（关键词放在句子里一看就对得上的才收）
  static final _replyGestureHints = <(RegExp, String)>[
    (RegExp(r'让我想想|我想想|想一想|嗯……我想'), 'think'),
    (RegExp(r'加油(?!站)'), 'cheer'),
    (RegExp(r'晚安|拜拜|再见|回头见'), 'wave_bye'),
    (RegExp(r'(^|[，,。！!？?…\s])收到|遵命|明白了长官'), 'salute'),
    (RegExp(r'吓我一跳|吓死我了|真的假的|什么？'), 'surprised'),
    (RegExp(r'我也不知道|谁知道呢|没办法'), 'shrug'),
    (RegExp(r'对对对|没错没错|就是就是'), 'agree'),
    (RegExp(r'么么|啵|亲一个'), 'blow_kiss'),
  ];

  Map<String, String> _parseResponse(String responseBody) {
    final data = jsonDecode(responseBody) as Map<String, dynamic>;

    // 验证响应结构
    if (!data.containsKey('choices') || (data['choices'] as List).isEmpty) {
      throw Exception('API返回了空响应');
    }

    var content = data['choices'][0]['message']['content'] as String;

    // Strip markdown code blocks (```json ... ```)
    content = content
        .replaceAll(RegExp(r'```json\s*'), '')
        .replaceAll(RegExp(r'```\s*$'), '')
        .replaceAll(RegExp(r'^```\s*'), '')
        .trim();

    // Try to extract JSON from the response
    try {
      final parsed = jsonDecode(content) as Map<String, dynamic>;
      // 格式对、却没有要说的话：不能把整段格式当成她的话
      final reply = parsed['reply'] is String ? parsed['reply'] as String : '';
      final emotion =
          _correctEmotion(reply, (parsed['emotion'] as String?) ?? 'neutral');
      final toolCall = CompanionToolParser.parse(parsed['tool']);
      return {
        'reply': reply,
        'emotion': emotion,
        'action': _sanitizeAction(parsed['action'] as String?),
        if (toolCall != null) 'tool': jsonEncode(toolCall.toJson()),
      };
    } catch (_) {
      // Try to find a JSON object anywhere in the text
      final jsonMatch = RegExp(r'\{[^{}]*"reply"[^{}]*\}').firstMatch(content);
      if (jsonMatch != null) {
        try {
          final parsed =
              jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
          final reply = (parsed['reply'] as String?) ?? content;
          final emotion = _correctEmotion(
              reply, (parsed['emotion'] as String?) ?? 'neutral');
          return {
            'reply': reply,
            'emotion': emotion,
            'action': _sanitizeAction(parsed['action'] as String?),
          };
        } catch (_) {}
      }
      // 写到一半断了、或者话里带了没转义的引号：把 reply 里的话捞出来，
      // 不能把花括号、字段名显示给你看、念给你听
      final salvaged = salvageReply(content);
      if (salvaged != null) return salvaged;
      // Fallback: raw text
      return {
        'reply': content,
        'emotion': _correctEmotion(content, 'neutral'),
        'action': 'talk'
      };
    }
  }

  static final _replyField = RegExp(r'"reply"\s*:\s*"');

  /// 从坏掉的 JSON 里取出她的话；根本不像那种格式（模型直接说了句话）时返回 null。
  Map<String, String>? salvageReply(String content) {
    final start = _replyField.firstMatch(content);
    if (start == null) {
      // 只写了表情动作就断了：没有话可说，当作这次没回上来，外面会重试
      if (RegExp(r'^\s*\{\s*"(emotion|action|speak|reply)"').hasMatch(content)) {
        throw const FormatException('回复没有写完');
      }
      return null;
    }
    final rest = content.substring(start.end);
    // 话的结尾：后面紧跟着下一个字段，或者整段收尾的那个引号；都没有就是断在半路
    final end = RegExp(r'"\s*(,\s*"(emotion|action|tool|speak)"\s*:|\}\s*$)')
        .firstMatch(rest);
    final body = end == null ? rest : rest.substring(0, end.start);
    final reply = body
        .replaceAll(RegExp(r'\\u[0-9a-fA-F]{0,3}$|\\$'), '')
        .replaceAllMapped(RegExp(r'\\(u([0-9a-fA-F]{4})|.)', dotAll: true), (m) {
          final code = m.group(2);
          if (code != null) return String.fromCharCode(int.parse(code, radix: 16));
          return switch (m.group(1)) {
            'n' => '\n',
            't' => ' ',
            'r' => '',
            final other => other!,
          };
        })
        .trim();
    if (reply.isEmpty) throw const FormatException('回复没有写完');
    String? field(String name) =>
        RegExp('"$name"\\s*:\\s*"([A-Za-z_]+)"').firstMatch(content)?.group(1);
    return {
      'reply': reply,
      'emotion': _correctEmotion(reply, field('emotion') ?? 'neutral'),
      'action': _sanitizeAction(field('action')),
    };
  }

  /// 验证输入参数
  void _validateInput(Character character, String userMessage) {
    if (character.id.isEmpty) {
      throw ArgumentError('角色ID不能为空');
    }
    if (userMessage.trim().isEmpty) {
      throw ArgumentError('消息内容不能为空');
    }
    if (userMessage.length > AppConstants.maxMessageLength) {
      throw ArgumentError('消息长度超过限制(${AppConstants.maxMessageLength}字符)');
    }
  }

  /// 重置计数器（每小时重置）
  void _resetCounterIfNeeded() {
    final now = DateTime.now();
    if (now.difference(_lastResetTime).inHours >= 1) {
      _requestCount = 0;
      _errorCount = 0;
      _lastResetTime = now;
    }
  }

  /// 获取API请求统计
  Map<String, int> getStats() {
    return {
      'totalRequests': _requestCount,
      'totalErrors': _errorCount,
      'errorRate': _requestCount > 0 ? (_errorCount * 100 ~/ _requestCount) : 0,
    };
  }

  /// 释放资源
  void dispose() {
    _client.close();
  }
}

/// 用户主动中止当前正在流式输出的回复时抛出。
class CancelledException implements Exception {
  const CancelledException();
  @override
  String toString() => 'CancelledException: 已停止生成';
}

/// 轻量流式请求取消令牌：在聊天输入栏点击“停止生成”时触发。
class CancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final fn in List<void Function()>.of(_listeners)) {
      try {
        fn();
      } catch (_) {}
    }
    _listeners.clear();
  }
}

/// 重试也没用的请求错误：密钥不对、没有权限、请求本身被拒绝（4xx）。
/// 直接告诉用户，不再重试——原来密钥填错要连发 4 次请求、等 6 秒多才提示。
class ApiRequestException implements Exception {
  const ApiRequestException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  // 和原来抛出的 Exception 文字形式一致，界面上按文字判断的地方不用改
  @override
  String toString() => 'Exception: $message';
}

/// 从流式返回的 JSON 文本里，增量取出 `reply` 字段已经写出来的部分。
///
/// 模型按 `{"emotion": "...", "action": "...", "reply": "..."}` 的顺序输出，
/// 所以读到 reply 时 emotion / action 通常已经有了。
class StreamedReplyParser {
  final StringBuffer _content = StringBuffer();
  int _emitted = 0;

  /// 目前收到的全部原始内容。
  String get content => _content.toString();

  bool replyStarted = false;
  String? emotion;
  String? action;

  static final _replyKey = RegExp(r'"reply"\s*:\s*"');
  static final _emotionKey = RegExp(r'"emotion"\s*:\s*"([A-Za-z_]+)"');
  static final _actionKey = RegExp(r'"action"\s*:\s*"([A-Za-z_]+)"');

  /// 喂入新收到的一段，返回 reply 里新增的文字（可能为空）。
  String feed(String chunk) {
    _content.write(chunk);
    final text = _content.toString();
    final start = _replyKey.firstMatch(text);
    if (start == null) return '';
    if (!replyStarted) {
      replyStarted = true;
      emotion = _emotionKey.firstMatch(text)?.group(1);
      action = _actionKey.firstMatch(text)?.group(1);
    }
    final decoded = StringBuffer();
    var i = start.end;
    while (i < text.length) {
      final char = text[i];
      if (char == '"') break;
      if (char != r'\') {
        decoded.write(char);
        i++;
        continue;
      }
      if (i + 1 >= text.length) break; // 转义还没收全
      final next = text[i + 1];
      if (next == 'u') {
        if (i + 6 > text.length) break;
        final code = int.tryParse(text.substring(i + 2, i + 6), radix: 16);
        if (code != null) decoded.writeCharCode(code);
        i += 6;
        continue;
      }
      decoded.write(switch (next) {
        'n' => '\n',
        't' => '\t',
        'r' => '',
        _ => next,
      });
      i += 2;
    }
    final all = decoded.toString();
    if (all.length <= _emitted) return '';
    final delta = all.substring(_emitted);
    _emitted = all.length;
    return delta;
  }
}
