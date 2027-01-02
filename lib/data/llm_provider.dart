import '../core/constants.dart';
import 'free_quota.dart';
import 'storage_service.dart';

/// 百炼账号开着“仅使用免费额度”、这个模型的免费额度又用完时的提示。
const qwenFreeTierMessage =
    '密钥没问题，但这个模型的免费额度用完了：换一个还有免费额度的，或到百炼控制台补全付款信息、关掉「免费额度用完即停」';

/// 火山方舟账户欠费时的提示（服务端用 403 + AccountOverdueError 表示，密钥本身没错）。
const arkOverdueMessage = '密钥没问题，但火山引擎的账户欠费了：到火山引擎控制台充值后就能用';

/// 被拒绝、但不是密钥错的几种情况。
const accountProblemMessages = [qwenFreeTierMessage, arkOverdueMessage];

/// 百炼说的是不是“免费额度用完了”。同一件事它有两种写法：
/// 错误码 `AllocationQuota.FreeTierOnly`，或者（2027-01-02 实测，兼容接口）
/// 错误码 `insufficient_quota` + 说明 `Free quota exhausted…"use free tier only"…`。
/// 错误码和说明都要传进来；光凭 `insufficient_quota` 分不清是不是欠费，所以不认它。
bool isFreeTierExhausted(String text) {
  final lower = text.toLowerCase();
  return lower.contains('freetieronly') ||
      lower.contains('free quota exhausted') ||
      lower.contains('free tier only');
}

/// 服务端返回 401 / 403 时该怎么说：先看是不是账户的问题，都不是才说密钥不对。
String authFailureMessage(String body) => isFreeTierExhausted(body)
    ? qwenFreeTierMessage
    : body.contains('AccountOverdue')
        ? arkOverdueMessage
        : 'API认证失败，请检查API Key';

/// 对话 / 识图模型的接入配置。
///
/// 这些模型都兼容 OpenAI Chat Completions 协议，差异仅在于：
/// 1. baseUrl
/// 2. 模型名
/// 3. 认证头（MiMo 用 `api-key`，其余用 `Authorization: Bearer`）
/// 4. 生成长度参数名（MiMo 用 `max_completion_tokens`，其余用 `max_tokens`）
///
/// 提示词构建与回复后处理逻辑由 [DeepSeekApi] 统一实现，
/// 切换模型不会改变任何 prompt 内容，保证行为一致。
///
/// 模型名、地址、能否看图均按各家官方文档核对并实测（2026-11-12，见 log.md 第 22 条）。
class LlmProvider {
  /// 存储/标识用的 id
  final String id;

  /// 设置页展示名
  final String name;

  /// 说明文案
  final String description;

  /// 密钥归属的平台（同一家平台的模型共用一把密钥）：
  /// deepseek / ark（火山方舟）/ dashscope（阿里云百炼）/ mimo
  final String vendor;

  /// 接口根地址（已包含版本号，如 https://api.deepseek.com/v1）
  final String baseUrl;

  /// 模型名
  final String model;

  /// true → 使用 `api-key` 请求头；false → 使用 `Authorization: Bearer`
  final bool useApiKeyHeader;

  /// true → 使用 `max_completion_tokens`；false → 使用 `max_tokens`
  final bool useMaxCompletionTokens;

  /// true → 模型可以接收图片（OpenAI 兼容的 `image_url` 内容块），可以当识图模型用。
  final bool supportsVision;

  /// true → 可以当语言模型（日常聊天）用。
  final bool supportsChat;

  /// true → 请求体里带 `thinking: {type: disabled}`。
  /// 这些模型默认开启深度思考，会拖慢日常闲聊并忽略 temperature，
  /// 陪聊和看屏幕都需要显式关闭（各家官方文档「深度思考」）。
  final bool disableThinking;

  /// true → 关思考用百炼的写法 `enable_thinking: false`；
  /// false → 用 `thinking: {type: disabled}`（DeepSeek、火山方舟、MiMo）。
  final bool useEnableThinking;

  /// 只接受这一个 temperature 的模型（Kimi 关思考时，给别的值直接报 400）；null = 随便给。
  final double? fixedTemperature;

  /// 关掉深度思考要加进请求体的参数；不用关时是空的。
  Map<String, dynamic> get thinkingOffBody => !disableThinking
      ? const {}
      : useEnableThinking
          ? const {'enable_thinking': false}
          : const {
              'thinking': {'type': 'disabled'}
            };

  /// 看一张 1280×720 截图、写一句记录大约花多少钱（元，按官方标价估算）；
  /// 没核过价的为 null。
  final double? yuanPerScreenshot;

  /// 供应商会把总像素超过这个数的图片等比缩小（按官方文档）；问到屏幕细节时
  /// 截的高清图不必比它大，再大只是多花上传时间。null = 文档里没写，按
  /// [fallbackImagePixels]。
  final int? maxImagePixels;

  /// 高清截图要额外带上的 `detail` 取值，以及图片超过多少像素才带：
  /// 低于这个像素数时带上反而会被放大，白白多花 token。
  final ({String mode, int abovePixels})? fineImageDetail;

  /// 文档里查不到上限的模型，高清截图按 2560×1600 封顶。
  static const fallbackImagePixels = 2560 * 1600;

  /// 问到屏幕细节时截图的总像素上限。
  int get fineCapturePixels => maxImagePixels ?? fallbackImagePixels;

  const LlmProvider({
    required this.id,
    required this.name,
    required this.description,
    required this.vendor,
    required this.baseUrl,
    required this.model,
    required this.useApiKeyHeader,
    required this.useMaxCompletionTokens,
    this.supportsVision = false,
    this.supportsChat = true,
    this.disableThinking = false,
    this.useEnableThinking = false,
    this.fixedTemperature,
    this.yuanPerScreenshot,
    this.maxImagePixels,
    this.fineImageDetail,
  });

  /// 平台的中文名（密钥输入框的标签用）
  String get vendorName => vendorNames[vendor] ?? vendor;

  static const Map<String, String> vendorNames = {
    'deepseek': 'DeepSeek',
    'ark': '火山方舟',
    'mimo': '小米 MiMo',
    'dashscope': '阿里云百炼',
    'doubao_speech': '豆包语音',
    'custom_chat': '自定义端点',
    'custom_vision': '自定义识图端点',
  };

  static const String customChatId = 'custom_chat';
  static const String customVisionId = 'custom_vision';

  /// 是否允许空 API Key（用于 Ollama / LM Studio 等本地地址，或显式无鉴权本地服务）。
  bool get allowsEmptyKey {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 'localhost' ||
        host == '127.0.0.1' ||
        host == '::1' ||
        host.endsWith('.local');
  }

  /// DeepSeek V4.1 Flash（默认语言模型）。
  /// 官方现在的模型名是 `deepseek-flash`（旧名 `deepseek-chat` 也会被路由到它），
  /// 原生支持图像理解，默认开思考。
  static const deepseek = LlmProvider(
    id: 'deepseek',
    name: 'DeepSeek V4.1 Flash',
    description: '回话最快（首字约 1 秒），也能看图；按量收费',
    vendor: 'deepseek',
    baseUrl: '${AppConstants.deepseekBaseUrl}/v1',
    model: AppConstants.deepseekModel,
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    yuanPerScreenshot: 0.0012,
    // 官方《图像理解》（2026-11-13 核对）：大图会缩到总像素约 1300×1300
    maxImagePixels: 1300 * 1300,
  );

  /// 小米 MiMo
  /// 模型名依据官方文档（mimo.mi.com/docs/zh-CN/quick-start/summary/model，
  /// 2026-10-19 更新）：V2.5 系列已于 2026-10-21 下线，当前文本模型为 v2.6 系列。
  /// 默认使用 mimo-v2.6-flash（便宜、快、能看图），需要更强推理时可改为 mimo-v2.6-pro。
  static const mimo = LlmProvider(
    id: 'mimo',
    name: '小米 MiMo v2.6 Flash',
    description: '能看图；偶尔连接慢；按量收费',
    vendor: 'mimo',
    baseUrl: '${AppConstants.mimoBaseUrl}/v1',
    model: AppConstants.mimoChatModel,
    useApiKeyHeader: true,
    useMaxCompletionTokens: true,
    supportsVision: true,
    disableThinking: true,
  );

  static const _arkBase = 'https://ark.cn-beijing.volces.com/api/v3';

  /// 火山方舟 Doubao-Seed-2.2-turbo（2026-12-23 实测：首字约 2 秒，看图约 3 秒）。
  static const arkTurbo22 = LlmProvider(
    id: 'ark_turbo22',
    name: 'Doubao-Seed-2.2-turbo',
    description: '豆包新一代，首字约 2 秒，也能看图；免费额度用完会扣费',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'doubao-seed-2-2-turbo-261215',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    // 方舟《图片理解》默认 detail=high：单图 2257920 像素
    maxImagePixels: 2257920,
  );

  /// 火山方舟 Doubao-Seed-2.1-turbo。
  static const arkTurbo = LlmProvider(
    id: 'ark_turbo',
    name: 'Doubao-Seed-2.1-turbo',
    description: '豆包上一代，聊天和看图都行；免费额度用完会扣费',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'doubao-seed-2-1-turbo-260628',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    maxImagePixels: 2257920,
  );

  /// 火山方舟 Doubao-Seed-2.1-lite：实测看屏幕最细、最稳、便宜。
  static const arkLite = LlmProvider(
    id: 'ark_lite',
    name: 'Doubao-Seed-2.1-lite',
    description: '实测看得最细、最稳，约 3 秒一张；免费额度用完会扣费',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'doubao-seed-2-1-lite-260915',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    yuanPerScreenshot: 0.0012,
    // 方舟《图片理解》（2026-11-13 核对）：doubao-seed-2.0 及以后默认 high 只看
    // 2257920 像素，detail=xhigh 最多 9031680 像素
    maxImagePixels: 9031680,
    fineImageDetail: (mode: 'xhigh', abovePixels: 2257920),
  );

  /// 火山方舟上的 DeepSeek V4.1 Flash：和 [bailianDeepseek] 是同一个模型，用方舟的免费额度。
  static const arkDeepseek = LlmProvider(
    id: 'ark_deepseek',
    name: 'DeepSeek V4.1 Flash（方舟）',
    description: '和 DeepSeek 官方同一个模型，也能看图；免费额度用完会扣费',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'deepseek-v4-1-flash-261214',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    maxImagePixels: 1300 * 1300,
  );

  /// 同一个模型的经济版：便宜、出字慢一点，免费额度单独算。
  static const arkDeepseekEconomy = LlmProvider(
    id: 'ark_deepseek_eco',
    name: 'DeepSeek V4.1 Flash 经济版（方舟）',
    description: '和标准版同一个模型，出字慢一点；免费额度用完会扣费',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'deepseek-v4-1-flash-economy-261214',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    maxImagePixels: 1300 * 1300,
  );

  /// 火山方舟上的 Kimi K3.2 Flash（2026-12-21 上线）。
  static const arkKimi = LlmProvider(
    id: 'ark_kimi',
    name: 'Kimi K3.2 Flash（方舟）',
    description: 'Kimi 的快速版，适合闲聊；免费额度用完会扣费',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'kimi-k3-2-flash-261221',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    fixedTemperature: 0.6,
  );

  static const _bailianBase =
      'https://dashscope.aliyuncs.com/compatible-mode/v1';

  /// 阿里云百炼 Qwen4-Max：千问现在最强的模型。
  static const qwenMax = LlmProvider(
    id: 'qwen_max',
    name: '千问 Qwen4-Max',
    description: '千问最强的模型，首字约 2～3 秒；免费额度用完自动停',
    vendor: 'dashscope',
    baseUrl: _bailianBase,
    model: 'qwen4-max',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    useEnableThinking: true,
  );

  /// 阿里云百炼上的 DeepSeek V4.1 Flash：和 [deepseek] 是同一个模型，用百炼的免费额度。
  /// 必须用带日期的快照：不带日期的 `deepseek-v4.1-flash` 额度已过期，一用就扣费。
  static const bailianDeepseek = LlmProvider(
    id: 'bailian_deepseek',
    name: 'DeepSeek V4.1 Flash（百炼）',
    description: '和 DeepSeek 官方同一个模型，首字约 1～2 秒，能看图；免费额度用完自动停',
    vendor: 'dashscope',
    baseUrl: _bailianBase,
    model: 'deepseek-v4.1-flash-1214',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    useEnableThinking: true,
    maxImagePixels: 1300 * 1300,
  );

  /// 百炼上 V4.1 Flash 的上一个快照（10 月 17 日版），免费额度单独算。
  static const bailianDeepseek1017 = LlmProvider(
    id: 'bailian_deepseek_1017',
    name: 'DeepSeek V4.1 Flash 10 月版（百炼）',
    description: '和现在的 V4.1 Flash 差一个小版本，能看图；免费额度用完自动停',
    vendor: 'dashscope',
    baseUrl: _bailianBase,
    model: 'deepseek-v4.1-flash-1017',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    useEnableThinking: true,
    maxImagePixels: 1300 * 1300,
  );

  /// 百炼上的 Kimi K3.1 Pro。
  static const bailianKimi = LlmProvider(
    id: 'bailian_kimi',
    name: 'Kimi K3.1 Pro（百炼）',
    description: '大模型，能看图；免费额度用完自动停',
    vendor: 'dashscope',
    baseUrl: _bailianBase,
    model: 'kimi-k3.1-pro',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    useEnableThinking: true,
    fixedTemperature: 0.6,
  );

  /// 阿里云百炼 Qwen4-35B：小而快，看图也准（2026-12-23 实测）。
  static const qwen35b = LlmProvider(
    id: 'qwen4_35b',
    name: '千问 Qwen4-35B',
    description: '首字约 1.2 秒，看图约 1.8 秒；免费额度用完自动停',
    vendor: 'dashscope',
    baseUrl: _bailianBase,
    model: 'qwen4-35b-a3b',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    useEnableThinking: true,
  );

  /// 设置里选「自动（免费优先）」时存的值。
  static const String autoId = 'auto';

  /// 可选的语言模型：接入的全部列出来（设置页按此顺序展示，同一家的放一起）
  static const List<LlmProvider> chatModels = [
    bailianDeepseek,
    bailianDeepseek1017,
    bailianKimi,
    qwen35b,
    qwenMax,
    arkDeepseek,
    arkDeepseekEconomy,
    arkKimi,
    arkTurbo22,
    arkTurbo,
    arkLite,
    mimo,
    deepseek,
  ];

  /// 可选的识图模型：这些全都能看图
  static const List<LlmProvider> visionModels = chatModels;

  /// 「自动」聊天时依次用的免费模型。百炼的额度到期早、用完自己会停，排在前面
  /// （先用最早到期的）；火山方舟的能放得久，留在后面。
  static const List<LlmProvider> autoChat = [
    bailianDeepseek1017,
    bailianDeepseek,
    bailianKimi,
    qwen35b,
    qwenMax,
    arkDeepseek,
    arkDeepseekEconomy,
    arkKimi,
    arkTurbo22,
    arkTurbo,
  ];

  /// 「自动」看图时依次用的免费模型：先用最早到期的，再用方舟上看图最快的；
  /// 百炼的主力留给聊天。
  static const List<LlmProvider> autoVision = [
    bailianDeepseek1017,
    arkDeepseekEconomy,
    arkDeepseek,
    arkLite,
    bailianDeepseek,
    bailianKimi,
    arkKimi,
    qwen35b,
    arkTurbo,
    arkTurbo22,
    qwenMax,
  ];

  /// 免费的都用完之后才用的。
  static const List<LlmProvider> autoPaid = [mimo, deepseek];

  /// 「自动」现在该用哪个；一把密钥都没有时返回 DeepSeek（界面会提示去填）。
  static LlmProvider autoPick(
    List<LlmProvider> free, {
    required bool Function(String vendor) hasKey,
    required bool Function(String id) isFree,
  }) {
    final byId = {
      for (final provider in [...free, ...autoPaid]) provider.id: provider
    };
    final id = FreeQuota.pick(
      free: [for (final provider in free) provider.id],
      paid: [for (final provider in autoPaid) provider.id],
      hasKey: (id) => hasKey(byId[id]!.vendor),
      isFree: isFree,
    );
    return byId[id] ?? deepseek;
  }

  /// 可选的语言模型（保留旧名字，等同于 [chatModels]）
  static const List<LlmProvider> all = chatModels;

  /// 按 id 解析语言模型，未知值回退到 DeepSeek。
  /// 若 [id] 为 [customChatId] 且提供了 [storage]，则从本地配置读取自定义 OpenAI 兼容端点。
  static LlmProvider fromId(String? id, {StorageService? storage}) {
    if (id == customChatId) {
      final cfg = storage == null
          ? CustomLlmConfig.defaultChat()
          : CustomLlmConfig.load(storage, forVision: false);
      return cfg.toProvider(forVision: false);
    }
    for (final provider in chatModels) {
      if (provider.id == id) return provider;
    }
    return deepseek;
  }

  /// 按 id 解析识图模型；没存过或认不出时返回 null（由调用方决定默认值）。
  static LlmProvider? visionFromId(String? id, {StorageService? storage}) {
    if (id == customVisionId) {
      final cfg = storage == null
          ? CustomLlmConfig.defaultVision()
          : CustomLlmConfig.load(storage, forVision: true);
      return cfg.toProvider(forVision: true);
    }
    for (final provider in visionModels) {
      if (provider.id == id) return provider;
    }
    return null;
  }

}

/// 自定义 OpenAI 兼容端点配置（支持 Ollama / LM Studio / OpenRouter / Gemini / 中转服务）。
class CustomLlmConfig {
  const CustomLlmConfig({
    required this.name,
    required this.baseUrl,
    required this.model,
    this.supportsVision = false,
    this.disableThinking = false,
  });

  final String name;
  final String baseUrl;
  final String model;
  final bool supportsVision;
  final bool disableThinking;

  static const chatKey = 'custom_chat_llm_v1';
  static const visionKey = 'custom_vision_llm_v1';

  factory CustomLlmConfig.defaultChat() => const CustomLlmConfig(
        name: '自定义（OpenAI / Ollama）',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5:7b',
        supportsVision: false,
        disableThinking: false,
      );

  factory CustomLlmConfig.defaultVision() => const CustomLlmConfig(
        name: '自定义识图（OpenAI / Ollama）',
        baseUrl: 'http://127.0.0.1:11434/v1',
        model: 'qwen2.5vl:7b',
        supportsVision: true,
        disableThinking: false,
      );

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed.endsWith('/chat/completions')) {
      trimmed = trimmed.substring(0, trimmed.length - '/chat/completions'.length);
    }
    return trimmed;
  }

  factory CustomLlmConfig.load(StorageService storage,
      {required bool forVision}) {
    final fallback =
        forVision ? CustomLlmConfig.defaultVision() : CustomLlmConfig.defaultChat();
    final raw =
        storage.getSetting<dynamic>(forVision ? visionKey : chatKey);
    if (raw is! Map) return fallback;
    String str(String k, String def) =>
        raw[k] is String && (raw[k] as String).trim().isNotEmpty
            ? (raw[k] as String).trim()
            : def;
    return CustomLlmConfig(
      name: str('name', fallback.name),
      baseUrl: normalizeBaseUrl(str('baseUrl', fallback.baseUrl)),
      model: str('model', fallback.model),
      supportsVision:
          forVision ? true : (raw['supportsVision'] == true),
      disableThinking: raw['disableThinking'] == true,
    );
  }

  Future<void> save(StorageService storage, {required bool forVision}) =>
      storage.setSetting(forVision ? visionKey : chatKey, {
        'name': name.trim().isEmpty
            ? (forVision ? '自定义识图端点' : '自定义对话端点')
            : name.trim(),
        'baseUrl': normalizeBaseUrl(baseUrl),
        'model': model.trim(),
        'supportsVision': forVision ? true : supportsVision,
        'disableThinking': disableThinking,
      });

  LlmProvider toProvider({required bool forVision}) => LlmProvider(
        id: forVision ? LlmProvider.customVisionId : LlmProvider.customChatId,
        name: name.trim().isEmpty
            ? (forVision ? '自定义识图（OpenAI / Ollama）' : '自定义（OpenAI / Ollama）')
            : name.trim(),
        description: 'OpenAI 兼容接口（${normalizeBaseUrl(baseUrl)} · $model）'
            '${baseUrl.contains('127.0.0.1') || baseUrl.contains('localhost') ? '；本地端点可不填密钥' : ''}',
        vendor: forVision ? 'custom_vision' : 'custom_chat',
        baseUrl: normalizeBaseUrl(baseUrl),
        model: model.trim(),
        useApiKeyHeader: false,
        useMaxCompletionTokens: false,
        supportsVision: forVision ? true : supportsVision,
        supportsChat: !forVision,
        disableThinking: disableThinking,
      );
}
