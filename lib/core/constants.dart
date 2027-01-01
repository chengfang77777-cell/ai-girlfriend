class AppConstants {
  // App info
  static const String appName = 'AI 女友';
  static const String appVersion = '4.21.2';

  // DeepSeek API configuration
  static const String deepseekBaseUrl = 'https://api.deepseek.com';
  // 官方现在的模型名是 deepseek-flash（DeepSeek-V4.1-Flash，支持图像理解）；
  // 旧名 deepseek-chat 也会被路由到它（2026-11-12 实测）。
  static const String deepseekModel = 'deepseek-flash';
  static const int apiTimeout = 30;

  // MiMo Chat(文本) API configuration
  // 官方文档：https://mimo.mi.com/docs/zh-CN/quick-start/summary/model（2026-10-19 更新）
  // V2 系列（mimo-v2-pro / flash）已于 2026-06-30 下线；
  // V2.5 系列（mimo-v2.5 / mimo-v2.5-pro）已于 2026-10-21 下线，当前为 v2.6 系列。
  // mimo-v2.6-flash 支持全模态理解（可看图），需要更强推理时可改为 mimo-v2.6-pro。
  static const String mimoBaseUrl = 'https://api.xiaomimimo.com';
  static const String mimoChatModel = 'mimo-v2.6-flash';

  // 对话模型供应商选择（值为 LlmProvider.deepseek / LlmProvider.mimo 的 id）
  static const String llmProviderKey = 'llm_provider';

  /// 识图模型选择（值为 LlmProvider.visionModels 里的 id）
  static const String visionModelKey = 'vision_model';

  /// 语音模型选择（qwen / doubao / mimo）
  static const String ttsEngineKey = 'tts_engine';

  /// 语音输入（语音识别）选择（doubao / mimo）
  static const String asrEngineKey = 'asr_engine';

  // Message limits
  static const int contextWindowSize = 30;
  static const int maxMessageLength = 2000;

  // Generation parameters
  static const int maxTokens = 2048;
  static const double temperature = 0.8;

  // Voice configuration - MiMo TTS
  static const String defaultVoice = '冰糖';
  static const String ttsVoiceKey = 'tts_voice';

  // Hive box names
  static const String messagesBox = 'messages';
  static const String charactersBox = 'characters';
  static const String settingsBox = 'settings';

  // SharedPreferences / Hive keys
  static const String currentCharKey = 'current_character_id';
  static const String apiKeyKey = 'deepseek_api_key';
  static const String mimoApiKeyKey = 'mimo_api_key';

  /// 阿里云百炼 API Key（千问语音合成用）
  static const String dashscopeApiKeyKey = 'dashscope_api_key';
  static const String autoPlayKey = 'auto_play_voice';
  static const String backgroundKey = 'background_id';
  static const String backgroundMotionKey = 'background_motion';

  /// 3D 房间的光线：auto（跟着时间走）或 RoomLight 的名字
  static const String roomLightKey = 'room_light';
  static const String roomWeatherKey = 'room_weather';

  /// 有了 3D 房间以后，第一次打开时把以前选的 2D 背景清掉一次，让她先待在自己房间里
  static const String roomIntroducedKey = 'rooms_introduced_7';

  /// 外观：system / light / dark
  static const String themeModeKey = 'theme_mode';

  /// 首次引导走完了
  static const String onboardedKey = 'onboarded_v1';

  // Default values
  static const String defaultGreeting = '你终于来啦～等你好久了呢！今天想聊什么呢？';
}
