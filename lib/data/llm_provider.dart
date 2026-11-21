import '../core/constants.dart';
import 'storage_service.dart';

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
  /// deepseek / ark（火山方舟）/ zhipu（智谱）/ mimo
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
    this.yuanPerScreenshot,
    this.maxImagePixels,
    this.fineImageDetail,
  });

  /// 平台的中文名（密钥输入框的标签用）
  String get vendorName => vendorNames[vendor] ?? vendor;

  static const Map<String, String> vendorNames = {
    'deepseek': 'DeepSeek',
    'ark': '火山方舟',
    'zhipu': '智谱',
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
    description: '回话最快（首字约 1 秒），也能看图',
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
    description: '能看图；偶尔连接慢',
    vendor: 'mimo',
    baseUrl: '${AppConstants.mimoBaseUrl}/v1',
    model: AppConstants.mimoChatModel,
    useApiKeyHeader: true,
    useMaxCompletionTokens: true,
    supportsVision: true,
    disableThinking: true,
  );

  static const _arkBase = 'https://ark.cn-beijing.volces.com/api/v3';

  /// 火山方舟 Doubao-Seed-Evolving：识图和文本都能用。
  static const arkEvolving = LlmProvider(
    id: 'ark_evolving',
    name: 'Doubao-Seed-Evolving',
    description: '豆包最新的多模态模型，聊天和看图都行，价格最高',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'doubao-seed-evolving',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    disableThinking: true,
    yuanPerScreenshot: 0.0093,
    // 方舟《图片理解》默认 detail=high：单图 2257920 像素
    maxImagePixels: 2257920,
  );

  /// 火山方舟 Doubao-Seed-2.1-lite：实测看屏幕最细、最稳、便宜。
  static const arkLite = LlmProvider(
    id: 'ark_lite',
    name: 'Doubao-Seed-2.1-lite',
    description: '实测看得最细、最稳，约 3 秒一张，便宜（推荐）',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'doubao-seed-2-1-lite-260915',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    supportsChat: false,
    disableThinking: true,
    yuanPerScreenshot: 0.0012,
    // 方舟《图片理解》（2026-11-13 核对）：doubao-seed-2.0 及以后默认 high 只看
    // 2257920 像素，detail=xhigh 最多 9031680 像素
    maxImagePixels: 9031680,
    fineImageDetail: (mode: 'xhigh', abovePixels: 2257920),
  );

  /// 火山方舟 Doubao-Seed-2.1-turbo
  static const arkTurbo = LlmProvider(
    id: 'ark_turbo',
    name: 'Doubao-Seed-2.1-turbo',
    description: '和 2.1-lite 一样细，但更慢（约 4.6 秒一张）、更贵',
    vendor: 'ark',
    baseUrl: _arkBase,
    model: 'doubao-seed-2-1-turbo-260628',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    supportsChat: false,
    disableThinking: true,
    yuanPerScreenshot: 0.0047,
    // 方舟《图片理解》（2026-11-13 核对）：doubao-seed-2.0 及以后默认 high 只看
    // 2257920 像素，detail=xhigh 最多 9031680 像素
    maxImagePixels: 9031680,
    fineImageDetail: (mode: 'xhigh', abovePixels: 2257920),
  );

  /// 智谱 GLM-4.6V-Flash（免费）
  static const glmFlash = LlmProvider(
    id: 'glm_46v_flash',
    name: 'GLM-4.6V-Flash',
    description: '免费；细节最少，忙时会被限流、偶尔要等十几秒',
    vendor: 'zhipu',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    model: 'glm-4.6v-flash',
    useApiKeyHeader: false,
    useMaxCompletionTokens: false,
    supportsVision: true,
    supportsChat: false,
    disableThinking: true,
    yuanPerScreenshot: 0,
  );

  /// 可选的语言模型（设置页按此顺序展示）
  static const List<LlmProvider> chatModels = [deepseek, arkEvolving, mimo];

  /// 可选的识图模型（设置页按此顺序展示）
  static const List<LlmProvider> visionModels = [
    arkLite,
    deepseek,
    arkTurbo,
    arkEvolving,
    glmFlash,
    mimo,
  ];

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

  /// 用户还没选过识图模型时的默认值：按实测的推荐顺序（[visionModels] 的顺序），
  /// 挑第一个已经有密钥的；都没有密钥时给推荐的那个（界面上会提示去填密钥）。
  static LlmProvider defaultVision(bool Function(String vendor) hasKey) {
    for (final provider in visionModels) {
      if (hasKey(provider.vendor)) return provider;
    }
    return arkLite;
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
