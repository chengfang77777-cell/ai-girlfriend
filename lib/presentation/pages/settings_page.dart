import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../core/backgrounds.dart';
import '../../core/rooms.dart';
import '../../data/api_keys.dart';
import '../../data/autostart.dart';
import '../../data/backup_service.dart';
import '../../data/doubao_tts.dart';
import '../../data/doubao_tts3.dart' show DoubaoTts3;
import '../../data/free_quota.dart';
import '../../data/llm_provider.dart';
import '../../data/preset_characters.dart';
import '../../data/qwen4_tts.dart' show Qwen4Tts;
import '../../data/qwen_realtime_tts.dart' show QwenRealtimeTts;
import '../../data/speech_engine.dart';
import '../../data/speech_recognizer.dart';
import '../../data/tts_service.dart' show TtsException;
import '../../data/usage_meter.dart';
import '../../data/voice_profiles.dart';
import '../../domain/chat_provider.dart';
import '../../domain/character_provider.dart';
import '../../domain/voice_provider.dart';
import '../../domain/appearance.dart';
import '../../domain/background_provider.dart';
import '../../domain/data_safety.dart';
import '../../domain/model_check.dart';
import '../../domain/speech_check.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/companion_settings.dart';
import '../../domain/companion/world_context.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/cs2_config_tile.dart';
import '../widgets/custom_endpoint_editor.dart';
import '../widgets/data_safety_card.dart';
import '../widgets/data_transfer_card.dart';
import '../widgets/mic_tile.dart';
import '../widgets/model_key_card.dart';
import '../widgets/page_route.dart';
import '../widgets/press_scale.dart';
import '../widgets/user_profile_card.dart';
import 'memory_page.dart';
import 'timetable_page.dart';

/// 设置的几大类，左侧导航按这个顺序排：和她有关的在前，模型、数据在后。
enum SettingsSection {
  you('你和她', '个人资料、记忆、性格与作息', Icons.favorite_border_rounded),
  voice('声音', '音色、朗读与语音输入', Icons.graphic_eq_rounded),
  companion('陪伴', '屏幕读取、主动搭话与桌面显示', Icons.auto_awesome_outlined),
  look('外观', '主题与聊天背景', Icons.palette_outlined),
  models('模型', '语言、识图、语音模型与密钥', Icons.hub_outlined),
  data('数据', '备份、恢复和清除', Icons.shield_outlined);

  const SettingsSection(this.title, this.subtitle, this.icon);
  final String title;
  final String subtitle;
  final IconData icon;
}

/// 能搜到的一项设置。[id] 对应页面上包着它的 [_SettingsPageState._item]。
typedef _Entry = ({
  String id,
  SettingsSection section,
  String title,
  String keywords,
  bool advanced
});

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.initial});

  /// 打开时直接到哪一类；不给就是第一类
  final SettingsSection? initial;

  /// 搜索里登记过的所有设置项（测试用来逐项核对）
  @visibleForTesting
  static Map<String, String> get searchable =>
      {for (final e in _SettingsPageState._entries) e.id: e.title};

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// 豆包语音的音色槽位 ID
  late TextEditingController _doubaoSlotsController;

  late SettingsSection _section = widget.initial ?? SettingsSection.you;
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();

  /// 「更多选项」展开了没有
  bool _advanced = false;

  /// 从搜索点进来的那一项，亮一下再淡掉
  String? _flash;
  final Map<String, GlobalKey> _itemKeys = {};

  /// 可以搜到的设置项。加了新设置要在这里登记一条（test/settings_page_test.dart 会核对）。
  static const List<_Entry> _entries = [
    (
      id: 'profile',
      section: SettingsSection.you,
      title: '名字、生日、纪念日',
      keywords: '称呼 昵称 叫我 关于你',
      advanced: false
    ),
    (
      id: 'city',
      section: SettingsSection.you,
      title: '所在城市',
      keywords: '天气 下雨 下雪 温度 窗外',
      advanced: false
    ),
    (
      id: 'moods',
      section: SettingsSection.you,
      title: '心情系统',
      keywords: '生气 情绪 亲密度',
      advanced: false
    ),
    (
      id: 'dailyLife',
      section: SettingsSection.you,
      title: '作息表',
      keywords: '时间表 上课 睡觉',
      advanced: false
    ),
    (
      id: 'touch',
      section: SettingsSection.you,
      title: '触摸时语音回应',
      keywords: '触摸 互动 点击',
      advanced: false
    ),
    (
      id: 'memory',
      section: SettingsSection.you,
      title: '长期记忆',
      keywords: '记住 摘要 忘记',
      advanced: false
    ),
    (
      id: 'memoryList',
      section: SettingsSection.you,
      title: '记忆管理',
      keywords: '记忆 日记 计划 修改',
      advanced: false
    ),
    (
      id: 'shareProfile',
      section: SettingsSection.you,
      title: '角色间共享基本信息',
      keywords: '共享 共用 角色 喜好 记忆',
      advanced: false
    ),
    (
      id: 'timetable',
      section: SettingsSection.you,
      title: '课表和作业',
      keywords: '上课 课程 提醒 截止 导入 周次',
      advanced: false
    ),
    (
      id: 'clearMemory',
      section: SettingsSection.you,
      title: '清除长期记忆',
      keywords: '忘掉 删除',
      advanced: false
    ),
    (
      id: 'autoPlay',
      section: SettingsSection.voice,
      title: '自动朗读',
      keywords: '念 出声 语音 静音',
      advanced: false
    ),
    (
      id: 'voice',
      section: SettingsSection.voice,
      title: '她的声音',
      keywords: '音色 试听 重新生成 重置 换一个',
      advanced: false
    ),
    (
      id: 'pushToTalk',
      section: SettingsSection.voice,
      title: '按键说话',
      keywords: '麦克风 快捷键 语音输入',
      advanced: false
    ),
    (
      id: 'mic',
      section: SettingsSection.voice,
      title: '麦克风',
      keywords: '录音设备 耳机 测试 音量 没声音 听不到',
      advanced: false
    ),
    (
      id: 'openMic',
      section: SettingsSection.voice,
      title: '开放麦',
      keywords: '麦克风 自动识别 语音输入',
      advanced: false
    ),
    (
      id: 'headphones',
      section: SettingsSection.voice,
      title: '耳机模式',
      keywords: '打断 外放 回声',
      advanced: false
    ),
    (
      id: 'thinkingSound',
      section: SettingsSection.voice,
      title: '等待时先应答',
      keywords: '等待 嗯',
      advanced: false
    ),
    (
      id: 'screen',
      section: SettingsSection.companion,
      title: '看屏幕',
      keywords: '截图 间隔 工作陪伴 游戏陪伴 隐私 费用',
      advanced: false
    ),
    (
      id: 'proactive',
      section: SettingsSection.companion,
      title: '主动搭话',
      keywords: '打招呼 早安 晚安 话多 频率 打扰',
      advanced: false
    ),
    (
      id: 'interval',
      section: SettingsSection.companion,
      title: '主动搭话间隔',
      keywords: '频率 秒 话多',
      advanced: false
    ),
    (
      id: 'pet',
      section: SettingsSection.companion,
      title: '桌宠小窗',
      keywords: '置顶 小窗口 桌面',
      advanced: false
    ),
    (
      id: 'petSize',
      section: SettingsSection.companion,
      title: '桌宠大小',
      keywords: '缩放 尺寸 厘米 小窗',
      advanced: false
    ),
    (
      id: 'hide',
      section: SettingsSection.companion,
      title: '游戏或全屏时隐藏',
      keywords: '隐藏 全屏',
      advanced: false
    ),
    (
      id: 'closeToTray',
      section: SettingsSection.companion,
      title: '关闭时最小化到托盘',
      keywords: '关闭 退出 最小化 任务栏 窗口',
      advanced: false
    ),
    (
      id: 'weatherSound',
      section: SettingsSection.companion,
      title: '天气声',
      keywords: '环境音 下雨 打雷 鸟叫 风声 虫鸣 音量 白噪音',
      advanced: false
    ),
    (
      id: 'autostart',
      section: SettingsSection.companion,
      title: '开机自动启动',
      keywords: '自启动',
      advanced: false
    ),
    (
      id: 'pause',
      section: SettingsSection.companion,
      title: '暂停陪伴',
      keywords: '勿扰 安静',
      advanced: false
    ),
    (
      id: 'gameName',
      section: SettingsSection.companion,
      title: '游戏陪伴需呼叫名字',
      keywords: '队友 开黑',
      advanced: true
    ),
    (
      id: 'directVision',
      section: SettingsSection.companion,
      title: '游戏、看剧时直接识图',
      keywords: '延迟 截图 识图 快',
      advanced: true
    ),
    (
      id: 'gameState',
      section: SettingsSection.companion,
      title: '读取游戏战况',
      keywords: 'Apex CS2 LOL Dota 血量 击杀 GSI',
      advanced: true
    ),
    (
      id: 'cs2',
      section: SettingsSection.companion,
      title: 'CS2 战况接口',
      keywords: 'CS2 GSI 配置 安装 血量 比分',
      advanced: true
    ),
    (
      id: 'workText',
      section: SettingsSection.companion,
      title: '工作陪伴优先读取文字',
      keywords: 'OCR 剪贴板 原文 识别',
      advanced: true
    ),
    (
      id: 'apps',
      section: SettingsSection.companion,
      title: '应用名单',
      keywords: '不看的应用 游戏 进程名 隐私',
      advanced: true
    ),
    (
      id: 'seen',
      section: SettingsSection.companion,
      title: '最近的屏幕记录',
      keywords: '屏幕 记录',
      advanced: true
    ),
    (
      id: 'theme',
      section: SettingsSection.look,
      title: '深色模式',
      keywords: '夜间 浅色 主题 颜色 跟随系统',
      advanced: false
    ),
    (
      id: 'background',
      section: SettingsSection.look,
      title: '聊天背景',
      keywords: '动效 场景 静态 房间 宿舍 3D 光线 白天 夜晚 窗外 天气 下雨 下雪 节日',
      advanced: false
    ),
    (
      id: 'chatModel',
      section: SettingsSection.models,
      title: '语言模型',
      keywords: 'DeepSeek 密钥 API Key 豆包',
      advanced: false
    ),
    (
      id: 'visionModel',
      section: SettingsSection.models,
      title: '识图模型',
      keywords: '看图 密钥 API Key',
      advanced: false
    ),
    (
      id: 'ttsModel',
      section: SettingsSection.models,
      title: '语音模型',
      keywords: '千问 豆包 MiMo 密钥 音色槽位',
      advanced: false
    ),
    (
      id: 'asrModel',
      section: SettingsSection.models,
      title: '语音输入',
      keywords: '识别 豆包 千问 MiMo 密钥 测试连接',
      advanced: false
    ),
    (
      id: 'usage',
      section: SettingsSection.models,
      title: '今天的模型用量',
      keywords: 'Token 费用 花费',
      advanced: false
    ),
    (
      id: 'backup',
      section: SettingsSection.data,
      title: '备份与恢复',
      keywords: '导出 还原 找回 日志',
      advanced: false
    ),
    (
      id: 'transfer',
      section: SettingsSection.data,
      title: '导出和导入',
      keywords: '迁移 换电脑 JSON',
      advanced: false
    ),
    (
      id: 'clearAll',
      section: SettingsSection.data,
      title: '清除所有聊天记录',
      keywords: '删除 清空',
      advanced: false
    ),
    (
      id: 'about',
      section: SettingsSection.data,
      title: '关于',
      keywords: '版本',
      advanced: false
    ),
  ];

  /// 没开桌面陪伴（网页版、测试）时不存在的设置，搜索里也不出现
  static const _companionOnly = {
    'moods', 'dailyLife', 'touch', 'memory', 'memoryList', 'clearMemory', //
    'shareProfile', 'timetable', //
    'pushToTalk', 'mic', 'openMic', 'headphones', 'thinkingSound',
  };

  /// 正在生成音色
  bool _voiceBusy = false;
  int _previewIndex = 0;

  /// 所在城市：聊天气、画她窗外的天
  late final TextEditingController _cityController;

  // 桌面陪伴
  late TextEditingController _blockedAppsController;
  late TextEditingController _gameAppsController;
  bool _autostart = false;

  static const Map<String, String> _ttsVoices = {
    '冰糖': '冰糖 (温柔沉稳)',
    '茉莉': '茉莉 (甜美元气)',
  };

  @override
  void initState() {
    super.initState();
    _doubaoSlotsController = TextEditingController(
        text: ref.read(doubaoTtsProvider).slots.join(', '));
    _cityController = TextEditingController(
        text: WorldContext.configuredCity(ref.read(storageServiceProvider)));
    final companion = ref.read(companionControllerProvider);
    _blockedAppsController =
        TextEditingController(text: companion.settings.blockedApps.join(', '));
    _gameAppsController =
        TextEditingController(text: companion.settings.gameApps.join(', '));
    if (companion.started) {
      Autostart.isEnabled().then((enabled) {
        if (mounted) setState(() => _autostart = enabled);
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    _doubaoSlotsController.dispose();
    _cityController.dispose();
    _blockedAppsController.dispose();
    _gameAppsController.dispose();
    super.dispose();
  }

  Future<String> _testChatModel(LlmProvider provider, String key) async =>
      (await checkChatModel(provider, key)).message;

  /// 「自动」测的是现在挑中的那个。
  Future<String> _testAuto(LlmProvider provider, ModelRole role) async {
    final key =
        ApiKeys(ref.read(storageServiceProvider)).read(role, provider.vendor);
    if (key.isEmpty) return '尚未填写密钥，请先在上方选择模型并填写';
    return '${provider.name}：${await _testChatModel(provider, key)}';
  }

  /// 手动选的模型，说明后面接上免费额度还剩多少：手动选的用完不会自动换，要让人看得见。
  ModelOption _withQuota(ModelOption option, String quotaId) {
    final quota = ref.read(freeQuotaProvider);
    final allowance = FreeQuota.table[quotaId];
    final note = allowance == null
        ? null
        : quota.isFree(quotaId)
            ? '免费额度预计剩余${quota.remainingText(quotaId)}'
                '${allowance.until == null ? '' : '，${allowance.until} 到期'}'
            : allowance.stopsItself
                ? '免费额度已用完或到期'
                : '免费额度即将用完或已到期，继续使用可能产生费用';
    return note == null
        ? option
        : ModelOption(
            id: option.id,
            name: option.name,
            description: '${option.description}\n$note',
            vendor: option.vendor);
  }

  /// 「自动」下面的说明：现在用的是哪个、还剩多少、用完换谁。
  /// [chain] 是按顺序会用到的（没填密钥的不在里面）。
  String _autoNote(String nowId,
      List<({String id, String quotaId, String name})> chain) {
    if (chain.isEmpty) return '尚未填写密钥，请先选择模型并填写，再切换为自动';
    final quota = ref.read(freeQuotaProvider);
    final at = chain.indexWhere((item) => item.id == nowId);
    final now = chain[at < 0 ? 0 : at];
    final free = quota.isFree(now.quotaId);
    final rest = chain.skip(at < 0 ? 1 : at + 1);
    final spare = [
      for (final item in rest)
        if (quota.isFree(item.quotaId)) item.name
    ];
    // 免费的备用有好几个，只写最先换到的，免得一长串
    final later = [
      ...spare.take(2),
      if (spare.length > 2) '另外 ${spare.length - 2} 个免费模型',
      for (final item in rest)
        if (!FreeQuota.table.containsKey(item.quotaId)) '${item.name}（收费）',
    ];
    return '当前使用 ${now.name}'
        '${free ? '，免费额度剩余${quota.remainingText(now.quotaId)}' : '（免费额度已用完，按量计费）'}'
        '${later.isEmpty ? '' : '\n用完后依次切换：${later.join(' → ')}'}';
  }

  Future<void> _saveCity() async {
    final storage = ref.read(storageServiceProvider);
    final city = _cityController.text.trim();
    await storage.setSetting(WorldContext.citySettingKey, city);
    if (city.isEmpty) {
      _notice('已清空城市，停止获取天气');
      return;
    }
    final summary = await WorldContext.refreshWeather(storage);
    ref.invalidate(roomWeatherProvider);
    _notice(summary == null ? '城市已保存，天气将在联网后更新' : '已更新：$summary');
  }

  Future<void> _saveDoubaoSlots() async {
    final slots = DoubaoTts.parseSlots(_doubaoSlotsController.text);
    await ref.read(doubaoTtsProvider).saveSlots(slots);
    _doubaoSlotsController.text = slots.join(', ');
    if (!mounted) return;
    setState(() {});
    _notice(slots.isEmpty ? '未填写音色槽位，将使用豆包预置音色' : '已保存 ${slots.length} 个音色槽位');
  }

  /// 语言模型、识图模型、语音模型、语音输入四张卡片。
  List<Widget> _buildModelCards() {
    final storage = ref.read(storageServiceProvider);
    ref.watch(customLlmVersionProvider);
    ref.watch(freeQuotaVersionProvider);
    final keys = ApiKeys(storage);
    final chat = ref.watch(llmProviderProvider);
    final vision = ref.watch(visionProviderProvider);
    final ttsEngine = ref.watch(ttsEngineIdProvider);
    final chatChoice = ref.watch(chatChoiceProvider);
    final visionChoice = ref.watch(visionChoiceProvider);
    final ttsChoice = ref.watch(ttsChoiceProvider);
    final asrSaved = storage.getSetting<String>(AppConstants.asrEngineKey);
    final asrEngine = AsrEngines.resolve(
        asrSaved, keys.has, ref.watch(freeQuotaProvider).isFree);
    String modelNote(LlmProvider now, List<LlmProvider> free) => _autoNote(now.id, [
          for (final provider in [...free, ...LlmProvider.autoPaid])
            if (keys.has(provider.vendor))
              (id: provider.id, quotaId: provider.id, name: provider.name),
        ]);
    final noteStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5);

    return [
      _item(
          'chatModel',
          ModelKeyCard(
            icon: Icons.smart_toy_outlined,
            title: '语言模型',
            subtitle: '用于生成对话。更换模型不影响角色设定。',
            role: ModelRole.chat,
            options: [
              ModelOption.auto(modelNote(chat, LlmProvider.autoChat)),
              for (final model in LlmProvider.chatModels)
                _withQuota(ModelOption.of(model), model.id),
              ModelOption.of(CustomLlmConfig.load(storage, forVision: false)
                  .toProvider(forVision: false)),
            ],
            selectedId: chatChoice,
            onSelected: (id) async {
              await storage.setSetting(AppConstants.llmProviderKey, id);
              // 同步更新 Riverpod 状态，避免 Provider 缓存导致切换无效
              ref.read(chatChoiceProvider.notifier).state = id;
            },
            onTest: (option, key) => option.isAuto
                ? _testAuto(chat, ModelRole.chat)
                : _testChatModel(
                    LlmProvider.fromId(option.id, storage: storage), key),
            child: chat.id == LlmProvider.customChatId
                ? CustomEndpointEditor(
                    forVision: false,
                    storage: storage,
                    onSaved: () {
                      ref.read(customLlmVersionProvider.notifier).state++;
                      _notice('已保存自定义语言模型端点');
                    },
                  )
                : null,
          )),
      const SizedBox(height: 8),
      _item(
          'visionModel',
          ModelKeyCard(
            icon: Icons.visibility_outlined,
            title: '识图模型',
            subtitle: '仅在工作、游戏、看剧陪伴时使用，将截图转为文字供语言模型参考。'
                '语言模型支持识图时，游戏和看剧陪伴会直接识图，不使用此模型。',
            role: ModelRole.vision,
            options: [
              ModelOption.auto(modelNote(vision, LlmProvider.autoVision)),
              for (final model in LlmProvider.visionModels)
                _withQuota(ModelOption.of(model), model.id),
              ModelOption.of(CustomLlmConfig.load(storage, forVision: true)
                  .toProvider(forVision: true)),
            ],
            selectedId: visionChoice,
            onSelected: (id) async {
              await storage.setSetting(AppConstants.visionModelKey, id);
              ref.read(visionChoiceProvider.notifier).state = id;
            },
            onTest: (option, key) => option.isAuto
                ? _testAuto(vision, ModelRole.vision)
                : _testChatModel(
                    LlmProvider.visionFromId(option.id, storage: storage)!,
                    key),
            child: vision.id == LlmProvider.customVisionId
                ? CustomEndpointEditor(
                    forVision: true,
                    storage: storage,
                    onSaved: () {
                      ref.read(customLlmVersionProvider.notifier).state++;
                      _notice('已保存自定义识图模型端点');
                    },
                  )
                : null,
          )),
      const SizedBox(height: 8),
      _item(
          'ttsModel',
          ModelKeyCard(
            icon: Icons.graphic_eq_rounded,
            title: '语音模型',
            subtitle: '用于朗读回复。更换模型后可在「声音」中试听。',
            role: ModelRole.tts,
            options: [
              ModelOption.auto(_autoNote(ttsEngine, [
                for (final id in [...TtsEngines.autoOrder, TtsEngines.mimo])
                  if (keys.has(TtsEngines.vendors[id]!))
                    (
                      id: id,
                      quotaId: TtsEngines.quotaId(id),
                      name: TtsEngines.names[id]!
                    ),
              ])),
              for (final id in TtsEngines.all)
                _withQuota(
                    ModelOption(
                      id: id,
                      name: TtsEngines.names[id]!,
                      description: TtsEngines.descriptions[id]!,
                      vendor: TtsEngines.vendors[id]!,
                    ),
                    TtsEngines.quotaId(id)),
            ],
            selectedId: ttsChoice,
            onSelected: (id) async {
              await storage.setSetting(AppConstants.ttsEngineKey, id);
              ref.read(ttsChoiceProvider.notifier).state = id;
            },
            onKeySaved: () {
              if (mounted) setState(() {});
            },
            onTest: (option, key) async => option.isAuto
                ? '${TtsEngines.names[ttsEngine]}：${(await checkTts(ttsEngine, keys.read(ModelRole.tts, TtsEngines.vendors[ttsEngine]!), storage)).message}'
                : (await checkTts(option.id, key, storage)).message,
            child: ttsEngine != TtsEngines.doubao
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        TextField(
                          controller: _doubaoSlotsController,
                          decoration: InputDecoration(
                            labelText: '音色槽位 ID（S_ 开头，多个用逗号隔开）',
                            hintText: 'S_xxxxxxx, S_yyyyyyy',
                            suffixIcon: IconButton(
                                icon: const Icon(Icons.save),
                                tooltip: '保存槽位',
                                onPressed: _saveDoubaoSlots),
                          ),
                          onSubmitted: (_) => _saveDoubaoSlots(),
                        ),
                        const SizedBox(height: 8),
                        Text(
                            '音色设计需占用豆包语音控制台「音色库 - 我的音色」中的槽位，每个角色一个。'
                            '填写后，角色首次说话时生成专属音色；未填写或数量不足时使用预置音色。'
                            '密钥需在豆包语音控制台「API 管理」中创建，火山方舟的密钥不适用。',
                            style: noteStyle),
                      ]),
          )),
      const SizedBox(height: 8),
      _item(
          'asrModel',
          ModelKeyCard(
            icon: Icons.keyboard_voice_outlined,
            title: '语音输入',
            subtitle: '用于按键说话和开放麦的语音识别。',
            role: ModelRole.asr,
            options: [
              ModelOption.auto(_autoNote(asrEngine, [
                for (final id in AsrEngines.all)
                  if (keys.has(AsrEngines.vendors[id]!))
                    (
                      id: id,
                      quotaId: AsrEngines.quotaId(id),
                      name: AsrEngines.names[id]!
                    ),
              ])),
              for (final id in AsrEngines.all)
                _withQuota(
                    ModelOption(
                      id: id,
                      name: AsrEngines.names[id]!,
                      description: AsrEngines.descriptions[id]!,
                      vendor: AsrEngines.vendors[id]!,
                    ),
                    AsrEngines.quotaId(id)),
            ],
            selectedId: AsrEngines.all.contains(asrSaved)
                ? asrSaved!
                : LlmProvider.autoId,
            // 下一句话就按新的选择识别，不用重启
            onSelected: (id) async {
              await storage.setSetting(AppConstants.asrEngineKey, id);
              if (mounted) setState(() {});
            },
            onKeySaved: () {
              if (mounted) setState(() {});
            },
            onTest: (option, key) async => option.isAuto
                ? '${AsrEngines.names[asrEngine]}：${(await checkAsr(asrEngine, keys.read(ModelRole.asr, AsrEngines.vendors[asrEngine]!), storage)).message}'
                : (await checkAsr(option.id, key, storage)).message,
          )),
    ];
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 用当前角色的声音念一句她会说的话（每点一次换一句）。
  Future<void> _previewVoice(Character character) async {
    final notifier = ref.read(voiceNotifierProvider.notifier);
    final mimo = ref.read(speechEngineProvider) == null;
    if (mimo ? notifier.lipSyncSender == null : !notifier.streamingAvailable) {
      _notice('播放器尚未就绪，请在主页角色加载完成后再试听');
      return;
    }
    final lines = VoiceProfiles.forCharacter(character).lines;
    final line = lines[_previewIndex++ % lines.length];
    await notifier.speak(line,
        character: character,
        characterId: character.id,
        voiceDescription: character.voiceDescription);
    // 第一次试听可能刚生成了音色，刷新一下卡片上的说明
    if (mounted) setState(() {});
  }

  Future<void> _regenerateVoice(Character character) =>
      _changeVoice(character, () async {
        final engine = ref.read(speechEngineProvider);
        if (engine == null) {
          await ref.read(ttsServiceProvider).regenerateReference(
              VoiceProfiles.forCharacter(character).previewText,
              characterId: character.id,
              voiceDescription: character.voiceDescription ?? '');
        } else {
          await engine.regenerateVoice(character);
        }
      });

  /// 换声音，换好后念一句给用户听。
  Future<void> _changeVoice(
      Character character, Future<void> Function() change) async {
    setState(() => _voiceBusy = true);
    try {
      await change();
      if (!mounted) return;
      _notice('新音色已生成');
      _previewIndex = 0;
      await _previewVoice(character);
    } on SpeechException catch (error) {
      _notice(error.message);
    } on TtsException catch (error) {
      _notice(error.message);
    } catch (_) {
      _notice('音色生成失败，请重试');
    } finally {
      if (mounted) setState(() => _voiceBusy = false);
    }
  }

  /// 当前角色的声音：试听、重新生成（或换一个）。
  Widget _buildVoiceCard() {
    final character = ref.watch(currentCharacterProvider);
    final engine = ref.watch(speechEngineProvider);
    ref.watch(apiKeysVersionProvider);
    // MiMo：有声音描述的角色才有专属音色，没有的用下面“默认音色”里选的
    if (engine == null &&
        (ApiKeys(ref.watch(storageServiceProvider))
                .read(ModelRole.tts, 'mimo')
                .isEmpty ||
            (character?.voiceDescription ?? '').trim().isEmpty)) {
      return const SizedBox.shrink();
    }
    final hasKey = engine?.available ?? true;
    // 豆包没有空槽位时 cachedVoice 是现成音色，不算“已经生成了专属音色”
    final ready = character != null &&
        (engine is DoubaoTts
            ? engine.designedVoice(character) != null
            : engine == null || engine.cachedVoice(character) != null);
    final noSlots = engine is DoubaoTts && engine.slots.isEmpty;
    // 千问实时语音：预设角色备了几个按年龄和身份挑好的声音，点哪个用哪个
    final samples = engine is QwenRealtimeTts && character != null
        ? QwenRealtimeTts.samplesOf(character)
        : 0;
    // 豆包 3.0 只有现成音色，没有“按人设生成”这回事
    final presetOnly = engine is DoubaoTts3;
    // 千问 4.0 用的是实时语音那几段录音，只能轮着换
    final cycles = engine is Qwen4Tts &&
        character != null &&
        QwenRealtimeTts.samplesOf(character) > 0;
    final note = !hasKey
        ? '在「模型 - 语音模型」中填写密钥后，将为每个角色生成专属音色。未填写时使用 MiMo 语音。'
        : character == null
            ? '请先在主页选择角色。'
            : samples > 0
                ? '提供 $samples 个预选音色，点击即可切换并试听。也可以重新生成，约需一分钟，每次结果不同。'
            : cycles
                ? '提供 ${QwenRealtimeTts.samplesOf(character)} 个预选音色，可循环切换。'
            : presetOnly
                ? '豆包 3.0 仅支持预置音色，共 ${DoubaoTts3.presetVoices.length} 个，可循环切换。'
                : noSlots
                ? '尚未填写音色槽位，当前使用豆包预置音色。在「模型 - 语音模型」中填写槽位后可生成专属音色。'
                : engine is QwenRealtimeTts && !ready
                    ? '生成专属音色约需一分钟，期间使用预置音色，完成后自动切换。'
                    : ready
                        ? '已生成专属音色。每次生成的结果不同，可重新生成。'
                        : '首次朗读时自动生成专属音色，也可以立即生成。';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.record_voice_over_outlined),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    character == null
                        ? '她的声音'
                        : '${CharacterNames.nameOf(character)}的声音',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 15))),
            if (_voiceBusy)
              const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 8),
          Text(note,
              style: TextStyle(
                  color: AppTheme.textSecondary, fontSize: 13, height: 1.6)),
          if (hasKey && character != null) ...[
            const SizedBox(height: 14),
            if (samples > 0 && engine is QwenRealtimeTts) ...[
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0;
                    i < samples + (engine.hasDesigned(character) ? 1 : 0);
                    i++)
                  ChoiceChip(
                      key: Key('voice-sample-$i'),
                      label: Text(i < samples ? '声音 ${i + 1}' : '新生成'),
                      selected: engine.choiceOf(character) == i,
                      onSelected: _voiceBusy
                          ? null
                          : (_) => _changeVoice(character,
                              () => engine.choose(character, i))),
              ]),
              const SizedBox(height: 12),
            ],
            Wrap(spacing: 12, runSpacing: 8, children: [
              FilledButton.tonalIcon(
                  onPressed: _voiceBusy ? null : () => _previewVoice(character),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('试听')),
              if (!noSlots)
                OutlinedButton.icon(
                    onPressed:
                        _voiceBusy ? null : () => _regenerateVoice(character),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(presetOnly || cycles
                        ? '换一个音色'
                        : ready || samples > 0
                            ? '重新生成音色'
                            : '生成音色')),
            ]),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置'), centerTitle: false),
      body: LayoutBuilder(builder: (context, constraints) {
        final wide = constraints.maxWidth >= 820;
        final query = _searchController.text.trim();
        final content = AnimatedSwitcher(
          duration: const Duration(milliseconds: 160),
          layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
          child: query.isNotEmpty
              ? _buildResults(query)
              : SingleChildScrollView(
                  key: ValueKey(_section),
                  controller: _scrollController,
                  padding: EdgeInsets.fromLTRB(wide ? 12 : 20, 4, 24, 40),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionHeading(_section.title, _section.subtitle),
                        ..._buildSection(),
                      ]),
                ),
        );
        if (!wide) {
          return Column(children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: _buildSearchField()),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final section in SettingsSection.values)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                          label: Text(section.title),
                          selected: query.isEmpty && section == _section,
                          onSelected: (_) => _open(section)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(child: content),
          ]);
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1040),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 244,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 4, 16, 24),
                  children: [
                    _buildSearchField(),
                    const SizedBox(height: 14),
                    for (final section in SettingsSection.values)
                      _NavItem(
                          section: section,
                          selected: query.isEmpty && section == _section,
                          onTap: () => _open(section)),
                  ],
                ),
              ),
              Expanded(child: content),
            ]),
          ),
        );
      }),
    );
  }

  Widget _buildSearchField() => TextField(
        key: const Key('settings-search'),
        controller: _searchController,
        onChanged: (_) => setState(() {}),
        onSubmitted: (query) {
          final hits = _search(query);
          if (hits.isNotEmpty) _reveal(hits.first);
        },
        decoration: InputDecoration(
          isDense: true,
          hintText: '搜索设置',
          prefixIcon: const Icon(Icons.search_rounded, size: 19),
          suffixIcon: _searchController.text.isEmpty
              ? null
              : IconButton(
                  tooltip: '清空',
                  icon: const Icon(Icons.close_rounded, size: 17),
                  onPressed: () => setState(_searchController.clear)),
        ),
      );

  bool get _started => ref.read(companionControllerProvider).started;

  /// 每个词都要在标题、分类名或关键词里出现；标题里就有的排前面。
  List<_Entry> _search(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((word) => word.isEmpty);
    if (words.isEmpty) return const [];
    bool inAll(String text) => words.every(text.toLowerCase().contains);
    final started = _started;
    final hits = [
      for (final e in _entries)
        if ((started ||
                (e.section != SettingsSection.companion &&
                    !_companionOnly.contains(e.id))) &&
            inAll('${e.title} ${e.section.title} ${e.keywords}'))
          e
    ];
    return [
      ...hits.where((e) => inAll(e.title)),
      ...hits.where((e) => !inAll(e.title)),
    ];
  }

  Widget _buildResults(String query) {
    final hits = _search(query);
    return ListView(
      key: const ValueKey('results'),
      padding: const EdgeInsets.fromLTRB(12, 4, 24, 40),
      children: [
        if (hits.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('没有与“$query”相关的设置',
                style: TextStyle(color: AppTheme.textSecondary)),
          )
        else
          Card(
            child: Column(children: [
              for (final hit in hits)
                ListTile(
                  leading: Icon(hit.section.icon),
                  title: Text(hit.title),
                  subtitle: Text(hit.section.title),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _reveal(hit),
                ),
            ]),
          ),
      ],
    );
  }

  void _open(SettingsSection section) {
    setState(() {
      _section = section;
      _searchController.clear();
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  /// 到某一项所在的分类，滚到它那里并亮一下。
  Future<void> _reveal(_Entry entry) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _section = entry.section;
      _searchController.clear();
      if (entry.advanced) _advanced = true;
      _flash = entry.id;
    });
    await WidgetsBinding.instance.endOfFrame;
    final target = _itemKeys[entry.id]?.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(target,
          alignment: .2,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic);
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted && _flash == entry.id) setState(() => _flash = null);
  }

  /// 给一项设置挂上名字，搜索时才找得到、滚得过去。
  Widget _item(String id, Widget child) => AnimatedContainer(
        key: _itemKeys.putIfAbsent(id, () => GlobalKey(debugLabel: id)),
        duration: const Duration(milliseconds: 300),
        // 画在内容上面：卡片自己有底色，垫在下面会被盖住
        foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: AppTheme.accentPink.withOpacity(_flash == id ? .16 : 0)),
        child: KeyedSubtree(key: ValueKey('setting-$id'), child: child),
      );

  static const _gap = SizedBox(height: 14);

  List<Widget> _buildSection() => switch (_section) {
        SettingsSection.you => _buildYou(),
        SettingsSection.voice => _buildVoice(),
        SettingsSection.companion => _buildCompanion(),
        SettingsSection.look => _buildLook(),
        SettingsSection.models => _buildModels(),
        SettingsSection.data => _buildData(),
      };

  void _update(CompanionSettings next) =>
      ref.read(companionControllerProvider).updateSettings(next);

  List<Widget> _buildYou() {
    final companion = ref.watch(companionControllerProvider);
    final settings = companion.settings;
    return [
      _item('profile', const UserProfileCard()),
      _gap,
      _item(
          'city',
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: TextField(
                controller: _cityController,
                decoration: InputDecoration(
                  labelText: '所在城市（选填）',
                  hintText: '例如：成都',
                  helperText: '用于同步当地天气，仅向天气服务发送城市名',
                  prefixIcon: const Icon(Icons.wb_sunny_outlined, size: 19),
                  suffixIcon: IconButton(
                      tooltip: '保存城市',
                      icon: const Icon(Icons.save),
                      onPressed: _saveCity),
                ),
                onSubmitted: (_) => _saveCity(),
              ),
            ),
          )),
      if (companion.started) ...[
        _gap,
        Card(
            child: Column(children: [
          _item(
              'moods',
              SwitchListTile(
                secondary: const Icon(Icons.favorite_border_rounded),
                title: const Text('心情系统'),
                subtitle: const Text('角色的情绪和亲密度会随对话变化，并影响表情和语气'),
                value: settings.moods,
                onChanged: (value) => _update(settings.copyWith(moods: value)),
              )),
          _item(
              'dailyLife',
              SwitchListTile(
                secondary: const Icon(Icons.schedule_rounded),
                title: const Text('作息表'),
                subtitle: const Text('角色按作息表描述自己正在做的事，与当前时间保持一致'),
                value: settings.dailyLife,
                onChanged: (value) =>
                    _update(settings.copyWith(dailyLife: value)),
              )),
          _item(
              'touch',
              SwitchListTile(
                secondary: const Icon(Icons.touch_app_outlined),
                title: const Text('触摸时语音回应'),
                subtitle: const Text(
                    '点击头顶或脸部时，除表情和动作外再回复一句，并记入聊天记录'),
                value: settings.touchReplies,
                onChanged: (value) =>
                    _update(settings.copyWith(touchReplies: value)),
              )),
        ])),
        _gap,
        Card(
            child: Column(children: [
          _item(
              'memory',
              SwitchListTile(
                secondary: const Icon(Icons.auto_stories_outlined),
                title: const Text('长期记忆'),
                subtitle: const Text('将较早的对话整理为摘要，并可检索历史聊天原文。数据仅保存在本机'),
                value: settings.memory,
                onChanged: (value) => _update(settings.copyWith(memory: value)),
              )),
          _item(
              'memoryList',
              ListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: const Text('记忆管理'),
                subtitle: const Text('查看、编辑、删除或添加记忆与日程'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () =>
                    Navigator.of(context).push(softRoute(const MemoryPage())),
              )),
          _item(
              'shareProfile',
              SwitchListTile(
                secondary: const Icon(Icons.groups_outlined),
                title: const Text('角色间共享基本信息'),
                subtitle: const Text(
                    '基本信息和喜好在所有角色间共享，聊天内容和关系记忆保持独立'),
                value: companion.memory.sharing,
                onChanged: settings.memory
                    ? (value) async {
                        await companion.memory.setSharing(value);
                        if (mounted) setState(() {});
                      }
                    : null,
              )),
          _item(
              'timetable',
              ListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: const Text('课表和作业'),
                subtitle: const Text('导入课表、记录作业，在上课前和截止前提醒，上课时静音'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.of(context)
                    .push(softRoute(const TimetablePage())),
              )),
          _item(
              'clearMemory',
              ListTile(
                leading:
                    Icon(Icons.psychology_alt_outlined, color: AppTheme.angry),
                title: Text('清除当前角色的长期记忆',
                    style: TextStyle(color: AppTheme.angry)),
                subtitle: const Text('清除摘要、记忆和日记，保留聊天记录'),
                onTap: _clearMemory,
              )),
        ])),
      ],
    ];
  }

  List<Widget> _buildVoice() {
    final companion = ref.watch(companionControllerProvider);
    final settings = companion.settings;
    final storage = ref.read(storageServiceProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final currentVoice = storage.getSetting<String>(AppConstants.ttsVoiceKey) ??
        AppConstants.defaultVoice;
    return [
      Card(
          child: Column(children: [
        _item(
            'autoPlay',
            SwitchListTile(
              title: const Text('自动朗读'),
              subtitle: const Text('自动朗读回复内容，关闭后仅显示文字'),
              secondary: const Icon(Icons.volume_up_outlined),
              value: ref.watch(autoPlayVoiceProvider),
              onChanged: (value) {
                ref.read(autoPlayVoiceProvider.notifier).state = value;
                storage.setSetting(AppConstants.autoPlayKey, value);
              },
            )),
        if (companion.started)
          _item(
              'thinkingSound',
              SwitchListTile(
                secondary: const Icon(Icons.more_horiz_rounded),
                title: const Text('等待时先应答'),
                subtitle: const Text('回复较慢时先播放简短的语气词。需开启自动朗读，并使用千问或豆包语音'),
                value: settings.thinkingSound,
                onChanged: (value) =>
                    _update(settings.copyWith(thinkingSound: value)),
              )),
      ])),
      _gap,
      _item('voice', _buildVoiceCard()),
      // 只有 MiMo 语音用得上
      if (ref.watch(ttsEngineIdProvider) == TtsEngines.mimo) ...[
        _gap,
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 24, 24, 8),
                child: Row(
                  children: [
                    Icon(Icons.record_voice_over),
                    SizedBox(width: 8),
                    Text(
                      '默认音色',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(
                  '仅对未配置音色的自定义角色生效',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
              const SizedBox(height: 8),
              ..._ttsVoices.entries.map(
                (entry) => RadioListTile<String>(
                  title: Text(entry.value),
                  value: entry.key,
                  groupValue: currentVoice,
                  onChanged: (value) {
                    if (value != null) {
                      storage.setSetting(AppConstants.ttsVoiceKey, value);
                      setState(() {});
                    }
                  },
                  activeColor: colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ],
      if (companion.started) ...[
        _gap,
        Card(
            child: Column(children: [
          _item(
              'pushToTalk',
              ListTile(
                leading: const Icon(Icons.keyboard_voice_outlined),
                title: const Text('按键说话'),
                subtitle: const Text('按住说话，松开发送，游戏中同样可用。'
                    '左 Ctrl 需单独长按才会触发，不影响 Ctrl+C 等快捷键；游戏中仅右 Ctrl 有效'),
                trailing: DropdownButton<int>(
                  value: CompanionSettings.pushToTalkKeys
                          .containsKey(settings.pushToTalkKey)
                      ? settings.pushToTalkKey
                      : 0,
                  items: [
                    for (final entry
                        in CompanionSettings.pushToTalkKeys.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (value) {
                    if (value != null) {
                      _update(settings.copyWith(pushToTalkKey: value));
                    }
                  },
                ),
              )),
          _item(
              'mic',
              MicTile(
                bridge: companion.bridge,
                voice: companion.voice,
                selected: settings.micDevice,
                onSelected: (id) =>
                    _update(settings.copyWith(micDevice: id)),
              )),
          _item(
              'openMic',
              SwitchListTile(
                secondary: const Icon(Icons.hearing_outlined),
                title: const Text('开放麦'),
                subtitle: const Text('无需按键，检测到说话后自动识别。环境嘈杂或外放声音时建议关闭'),
                value: settings.openMic,
                onChanged: (value) =>
                    _update(settings.copyWith(openMic: value)),
              )),
          _item(
              'headphones',
              SwitchListTile(
                secondary: const Icon(Icons.headphones_outlined),
                title: const Text('耳机模式'),
                subtitle: const Text(
                    '朗读时继续聆听，可随时打断。使用扬声器外放时请关闭，以免误识别朗读声'),
                value: settings.headphones,
                onChanged: (value) =>
                    _update(settings.copyWith(headphones: value)),
              )),
        ])),
      ],
    ];
  }

  List<Widget> _buildLook() => [
        _item(
            'theme',
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  const Icon(Icons.dark_mode_outlined),
                  const SizedBox(width: 16),
                  const Expanded(child: Text('深浅色')),
                  SegmentedButton<ThemeMode>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: ThemeMode.light, label: Text('浅色')),
                      ButtonSegment(value: ThemeMode.dark, label: Text('深色')),
                      ButtonSegment(value: ThemeMode.system, label: Text('自动')),
                    ],
                    selected: {ref.watch(themeModeProvider)},
                    onSelectionChanged: (value) =>
                        saveThemeMode(ref, value.first),
                  ),
                ]),
              ),
            )),
        _gap,
        _item('background', _buildBackgroundCard()),
      ];

  List<Widget> _buildModels() {
    final usage = UsageMeter(ref.read(storageServiceProvider)).today();
    final provider = ref.watch(llmProviderProvider);
    final free = ref.watch(freeQuotaProvider).isFree(provider.id);
    final yuan = free ? null : usage.estimatedYuanFor(provider.id);
    return [
      ..._buildModelCards(),
      _gap,
      _item(
          'usage',
          Card(
            child: ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: const Text('今天的模型用量'),
              subtitle: Text('${usage.requests} 次请求，'
                  '输入 ${usage.promptTokens} / 输出 ${usage.completionTokens} Token'
                  '${free ? '，使用免费额度' : yuan == null ? '' : '，按 ${provider.vendorName} 标价约 ¥${yuan.toStringAsFixed(3)}（未计缓存折扣）'}'),
            ),
          )),
    ];
  }

  List<Widget> _buildData() {
    final provider = ref.watch(llmProviderProvider);
    return [
      _item('backup', const DataSafetyCard()),
      _gap,
      _item('transfer', const DataTransferCard()),
      _gap,
      _item(
          'clearAll',
          Card(
            child: ListTile(
              leading: Icon(Icons.delete_sweep_outlined, color: AppTheme.angry),
              title: Text('清除所有聊天记录', style: TextStyle(color: AppTheme.angry)),
              subtitle: const Text('删除全部角色的对话，清除前自动备份'),
              onTap: _showClearAllConfirmation,
            ),
          )),
      _gap,
      _item(
          'about',
          Card(
            child: ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text(
                  '${AppConstants.appName} ${AppConstants.appVersion}'),
              subtitle: Text('当前语言模型：${provider.name}'),
            ),
          )),
    ];
  }

  /// 桌面陪伴的全部开关（仅 Windows 桌面版有）。
  List<Widget> _buildCompanion() {
    final companion = ref.watch(companionControllerProvider);
    if (!companion.started) {
      return [
        const Card(
            child: ListTile(
                leading: Icon(Icons.desktop_windows_outlined),
                title: Text('仅 Windows 桌面版支持以下功能')))
      ];
    }
    final settings = companion.settings;
    final vision = ref.watch(visionProviderProvider);
    final visionReady = ref.watch(visionApiProvider) != null;
    final noteStyle =
        Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5);
    final seen = companion.journal.render(DateTime.now(), max: 5);

    return [
      Card(
        child: Column(children: [
          _item(
              'screen',
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('看屏幕'),
                subtitle: Text('仅在开启工作、游戏或看剧陪伴后，才会将缩小的截图发送给识图模型'
                    '（当前为 ${vision.name}）。普通聊天不读取屏幕，退出陪伴后立即停止。截图仅用于当次请求，不在本机保存。'
                    '${visionReady ? '' : '\n识图模型尚未填写密钥，请先在「模型 - 识图模型」中填写。'}'),
                trailing: Text(
                    companion.watchingScreen
                        ? '${companion.mode.label}中'
                        : '未开启',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: companion.watchingScreen
                            ? AppTheme.accentRose
                            : AppTheme.textSecondary)),
              )),
          _shotIntervalTile(
            icon: Icons.work_outline_rounded,
            label: '工作陪伴',
            seconds: settings.workShotSeconds,
            vision: vision,
            onChanged: (value) =>
                _update(settings.copyWith(workShotSeconds: value)),
          ),
          _shotIntervalTile(
            icon: Icons.sports_esports_outlined,
            label: '游戏陪伴',
            seconds: settings.gameShotSeconds,
            vision: vision,
            onChanged: (value) =>
                _update(settings.copyWith(gameShotSeconds: value)),
          ),
          _shotIntervalTile(
            icon: Icons.live_tv_outlined,
            label: '看剧陪伴',
            seconds: settings.watchShotSeconds,
            vision: vision,
            onChanged: (value) =>
                _update(settings.copyWith(watchShotSeconds: value)),
          ),
        ]),
      ),
      _gap,
      Card(
        child: Column(children: [
          _item(
              'proactive',
              SwitchListTile(
                secondary: const Icon(Icons.chat_bubble_outline_rounded),
                title: const Text('主动搭话'),
                subtitle: const Text('在合适的时机主动发起对话。开会和专注陪学时不打扰，工作陪伴时降低频率'),
                value: settings.proactive,
                onChanged: (value) =>
                    _update(settings.copyWith(proactive: value)),
              )),
          SwitchListTile(
            secondary: const Icon(Icons.waving_hand_outlined),
            title: const Text('启动时打招呼'),
            subtitle: const Text('根据间隔时长、当前时间和上次话题问候，短时间内重新打开时不重复'),
            value: settings.proactive && settings.greetOnOpen,
            onChanged: settings.proactive
                ? (value) => _update(settings.copyWith(greetOnOpen: value))
                : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.wb_twilight_rounded),
            title: const Text('早晚与用餐问候'),
            subtitle: const Text('早晨、午餐、晚餐和睡前各一次'),
            value: settings.proactive && settings.dailyMoments,
            onChanged: settings.proactive
                ? (value) => _update(settings.copyWith(dailyMoments: value))
                : null,
          ),
          ListTile(
            leading: const Icon(Icons.speed_rounded),
            title: const Text('话多程度'),
            subtitle: const Text('长时间未回应时自动延长间隔'),
            trailing: SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('少')),
                ButtonSegment(value: 1, label: Text('适中')),
                ButtonSegment(value: 2, label: Text('多')),
              ],
              selected: {settings.talkativeness},
              onSelectionChanged: settings.proactive
                  ? (value) {
                      final (low, high) =
                          CompanionSettings.presetRangeForTalkativeness(
                              value.first);
                      _update(settings.copyWith(
                          talkativeness: value.first,
                          proactiveMinSeconds: low,
                          proactiveMaxSeconds: high));
                    }
                  : null,
            ),
          ),
          _item('interval', _proactiveIntervalTile(settings)),
        ]),
      ),
      _gap,
      Card(
        child: Column(children: [
          _item(
              'pet',
              SwitchListTile(
                secondary: const Icon(Icons.picture_in_picture_alt_outlined),
                title: const Text('桌宠小窗'),
                subtitle: const Text('角色显示在桌面最前方，可拖动、用滚轮调整大小，右键打开菜单。位置和大小会自动保存'),
                value: settings.petMode,
                onChanged: (value) =>
                    _update(settings.copyWith(petMode: value)),
              )),
          SwitchListTile(
            secondary: const Icon(Icons.wallpaper_outlined),
            title: const Text('桌宠透明背景'),
            subtitle: const Text('仅显示角色本身，鼠标悬停时显示操作按钮，空白区域不拦截点击'),
            value: settings.petSeeThrough,
            onChanged: settings.petMode
                ? (value) => _update(settings.copyWith(petSeeThrough: value))
                : null,
          ),
          _item('petSize', _petSizeTile(settings, companion)),
          _item(
              'hide',
              SwitchListTile(
                secondary: const Icon(Icons.sports_esports_outlined),
                title: const Text('游戏或全屏时隐藏'),
                subtitle:
                    const Text('前台为全屏应用或开启游戏陪伴时隐藏窗口，仅保留语音'),
                value: settings.hideInFullscreen,
                onChanged: (value) =>
                    _update(settings.copyWith(hideInFullscreen: value)),
              )),
          _item(
              'closeToTray',
              SwitchListTile(
                secondary: const Icon(Icons.cancel_presentation_outlined),
                title: const Text('关闭时最小化到托盘'),
                subtitle: const Text('点击关闭按钮时保留在托盘中运行，关闭此项后直接退出'),
                value: settings.closeToTray,
                onChanged: (value) =>
                    _update(settings.copyWith(closeToTray: value)),
              )),
          _item(
              'weatherSound',
              Column(children: [
                SwitchListTile(
                  secondary: const Icon(Icons.thunderstorm_outlined),
                  title: const Text('天气声'),
                  subtitle: Text('在角色房间中播放与窗外天气对应的环境音，如雨声、雷声、鸟鸣和风声。'
                      '角色说话时自动降低音量；播放白噪音、看剧、游戏或窗口隐藏时停止'
                      '${WorldContext.configuredCity(ref.read(storageServiceProvider)).isEmpty ? '。填写所在城市后可同步真实天气' : ''}'),
                  value: settings.weatherSound,
                  onChanged: (value) =>
                      _update(settings.copyWith(weatherSound: value)),
                ),
                if (settings.weatherSound)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(56, 0, 20, 8),
                    child: Row(children: [
                      Icon(Icons.volume_down_rounded,
                          size: 18, color: AppTheme.textSecondary),
                      Expanded(
                          child: Slider(
                              key: const Key('weather-volume'),
                              value: settings.weatherVolume,
                              onChanged: (value) => _update(
                                  settings.copyWith(weatherVolume: value)))),
                      SizedBox(
                          width: 40,
                          child: Text(
                              '${(settings.weatherVolume * 100).round()}%',
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary))),
                    ]),
                  ),
              ])),
          _item(
              'autostart',
              SwitchListTile(
                secondary: const Icon(Icons.power_settings_new_rounded),
                title: const Text('开机自动启动'),
                value: _autostart,
                onChanged: (value) async {
                  final actual = await Autostart.setEnabled(value);
                  if (mounted) setState(() => _autostart = actual);
                },
              )),
          _item(
              'pause',
              SwitchListTile(
                secondary: const Icon(Icons.pause_circle_outline_rounded),
                title: const Text('暂停陪伴'),
                subtitle: const Text('暂停屏幕读取和主动搭话，不影响正常聊天，重启后自动恢复'),
                value: settings.paused,
                onChanged: (value) => _update(settings.copyWith(paused: value)),
              )),
        ]),
      ),
      _gap,
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
            onPressed: () => setState(() => _advanced = !_advanced),
            icon: Icon(
                _advanced
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 20),
            label: Text(_advanced ? '收起更多选项' : '更多选项')),
      ),
      if (_advanced) ...[
        const SizedBox(height: 6),
        Card(
            child: Column(children: [
          _item(
              'gameName',
              SwitchListTile(
                secondary: const Icon(Icons.record_voice_over_outlined),
                title: const Text('游戏陪伴需呼叫名字'),
                subtitle: const Text(
                    '开放麦仅响应包含角色名字或紧接其发言的内容，避免误收与队友的对话。按键说话不受影响'),
                value: settings.gameNeedsName,
                onChanged: (value) =>
                    _update(settings.copyWith(gameNeedsName: value)),
              )),
          _item(
              'directVision',
              SwitchListTile(
                secondary: const Icon(Icons.bolt_rounded),
                title: const Text('游戏、看剧时直接识图'),
                subtitle: const Text(
                    '语言模型支持识图时直接发送画面，响应更快、更准确'),
                value: settings.directGameVision,
                onChanged: (value) =>
                    _update(settings.copyWith(directGameVision: value)),
              )),
          _item(
              'gameState',
              SwitchListTile(
                secondary: const Icon(Icons.radar_rounded),
                title: const Text('读取游戏战况'),
                subtitle: Text('CS2、Dota 2、英雄联盟使用官方只读接口，Apex 通过截图识别血量和文字，'
                    '均不读取游戏内存。\n当前状态：${companion.gameState.previewLabel}'),
                value: settings.gameStateSense,
                onChanged: (value) =>
                    _update(settings.copyWith(gameStateSense: value)),
              )),
          _item('cs2', const Cs2ConfigTile()),
          _item(
              'workText',
              SwitchListTile(
                secondary: const Icon(Icons.article_outlined),
                title: const Text('工作陪伴优先读取文字'),
                subtitle: const Text(
                    '直接读取窗口文字和剪贴板，准确度高于截图。密码和密钥自动隐藏，图像和设计类软件仍使用截图'),
                value: settings.workNativeText,
                onChanged: (value) =>
                    _update(settings.copyWith(workNativeText: value)),
              )),
          _item(
              'seen',
              ListTile(
                leading: const Icon(Icons.remove_red_eye_outlined),
                title: const Text('最近的屏幕记录'),
                subtitle: Text(seen.isEmpty ? '还没有记录' : seen),
              )),
        ])),
        _gap,
        _item(
            'apps',
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('应用名单',
                          style: TextStyle(
                              fontWeight: FontWeight.w600, fontSize: 15)),
                      const SizedBox(height: 4),
                      Text('填写进程名，以逗号分隔，例如 wechat.exe。进程名可在任务管理器的“详细信息”中查看。',
                          style: noteStyle),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _blockedAppsController,
                        decoration: const InputDecoration(
                            labelText: '不看的应用',
                            helperText: '以下应用在前台时不截图，不记录窗口标题'),
                        onSubmitted: (_) => _saveAppLists(),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _gameAppsController,
                        decoration: const InputDecoration(
                            labelText: '游戏',
                            helperText: '全屏游戏自动识别，窗口化运行的游戏请在此填写'),
                        onSubmitted: (_) => _saveAppLists(),
                      ),
                      const SizedBox(height: 12),
                      Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.tonal(
                              onPressed: _saveAppLists,
                              child: const Text('保存名单'))),
                    ]),
              ),
            )),
      ],
    ];
  }

  /// 主动开口的间隔范围。角色自己的话多话少会在这个基础上再调。
  Widget _petSizeTile(
      CompanionSettings settings, CompanionController companion) {
    const low = CompanionSettings.minPetSizeCm,
        high = CompanionSettings.maxPetSizeCm;
    return ListTile(
      leading: const Icon(Icons.photo_size_select_small_rounded),
      title: Text('桌宠大小：${settings.petSizeCm.toStringAsFixed(1)} 厘米'),
      subtitle: Slider(
        value: settings.petSizeCm.clamp(low, high),
        min: low,
        max: high,
        divisions: ((high - low) * 2).round(),
        onChanged: (value) => companion.resizePet(cm: value),
      ),
    );
  }

  Widget _proactiveIntervalTile(CompanionSettings settings) {
    const low = CompanionSettings.minProactiveSeconds;
    const high = CompanionSettings.uiMaxProactiveSeconds;
    final from = settings.proactiveMinSeconds.clamp(low, high);
    final to = settings.proactiveMaxSeconds.clamp(from, high);
    final character = ref.watch(currentCharacterProvider);
    var note = '聊天、游戏和看剧时的主动搭话间隔';
    if (character != null) {
      final (a, b) = PresetCharacters.effectiveProactiveRange(character.id,
          settings.proactiveMinSeconds, settings.proactiveMaxSeconds);
      note = '$note；${CharacterNames.nameOf(character)}'
          '${PresetCharacters.chattinessLabelOf(character.id)}，实际约 $a～$b 秒';
    }
    return ListTile(
      leading: const Icon(Icons.timer_outlined),
      title: Text('主动搭话间隔：$from～$to 秒'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        RangeSlider(
          values: RangeValues(from.toDouble(), to.toDouble()),
          min: low.toDouble(),
          max: high.toDouble(),
          divisions: (high - low) ~/ 5,
          labels: RangeLabels('$from 秒', '$to 秒'),
          onChanged: settings.proactive
              ? (value) {
                  final a = value.start.round(), b = value.end.round();
                  if (a == from && b == to) return;
                  _update(settings.copyWith(
                      proactiveMinSeconds: a, proactiveMaxSeconds: b));
                }
              : null,
        ),
        Text(note),
      ]),
    );
  }

  /// 截图间隔可选的档位（秒）。
  static const _shotSteps = [
    3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 40, 50, 60, 90, 120, 180, 240, 300 //
  ];

  /// 一行截图间隔滑块：隔几秒截一张图发给识图模型。
  Widget _shotIntervalTile({
    required IconData icon,
    required String label,
    required int seconds,
    required LlmProvider vision,
    required ValueChanged<int> onChanged,
  }) {
    var index = 0;
    for (var i = 0; i < _shotSteps.length; i++) {
      if ((_shotSteps[i] - seconds).abs() <
          (_shotSteps[index] - seconds).abs()) {
        index = i;
      }
    }
    final price = vision.yuanPerScreenshot;
    final perHour = price == null ? null : price * 3600 / seconds;
    final cost = ref.watch(freeQuotaProvider).isFree(vision.id)
        ? '；当前使用免费额度'
        : perHour == null
        ? ''
        : perHour == 0
            ? '；${vision.name} 免费'
            : '；画面持续变化时约 ¥${perHour.toStringAsFixed(perHour < 1 ? 2 : 1)}/小时';
    return ListTile(
      leading: Icon(icon),
      title: Text('$label：每 $seconds 秒读取一次屏幕'),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Slider(
          value: index.toDouble(),
          min: 0,
          max: (_shotSteps.length - 1).toDouble(),
          divisions: _shotSteps.length - 1,
          label: '${_shotSteps[index]} 秒',
          onChanged: (value) {
            final next = _shotSteps[value.round()];
            if (next != seconds) onChanged(next);
          },
        ),
        Text('画面没变化时不上传$cost'),
      ]),
    );
  }

  Future<void> _saveAppLists() async {
    final companion = ref.read(companionControllerProvider);
    final blocked = CompanionSettings.parseApps(_blockedAppsController.text);
    final games = CompanionSettings.parseApps(_gameAppsController.text);
    await companion.updateSettings(
        companion.settings.copyWith(blockedApps: blocked, gameApps: games));
    _blockedAppsController.text = blocked.join(', ');
    _gameAppsController.text = games.join(', ');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('应用名单已保存'), behavior: SnackBarBehavior.floating));
  }

  Future<void> _clearMemory() async {
    final character = ref.read(currentCharacterProvider);
    if (character == null) return;
    final name = CharacterNames.nameOf(character);
    final confirmed = await confirmAction(context,
        title: '清除长期记忆',
        message: '确定清除$name的长期记忆吗？聊天记录不受影响。',
        confirmLabel: '清除',
        danger: true);
    if (!confirmed || !mounted) return;
    // 记忆存在设置里，和聊天记录在同一份备份里
    await backupNow(ProviderScope.containerOf(context, listen: false),
        BackupReason.beforeClear);
    await ref.read(companionControllerProvider).clearMemory(character.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已清除$name的长期记忆')));
  }

  Widget _sectionHeading(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(subtitle,
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
      ]),
    );
  }

  /// 她的 3D 房间：一张预览图，点一下就进去。
  Widget _buildRoomTile(({String id, String name, String model}) room,
      {required bool selected}) {
    return Semantics(
      button: true,
      selected: selected,
      label: room.name,
      child: PressScale(
        pressed: .98,
        child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('room-tile'),
          onTap: () => saveBackgroundChoice(ref, Rooms.backgroundId),
          child: Ink(
            height: 168,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: selected ? AppTheme.primaryColor : AppTheme.border,
                  width: selected ? 2 : 1),
              image: DecorationImage(
                  image: AssetImage('assets/images/room_${room.id}.webp'),
                  fit: BoxFit.cover),
            ),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(14, 22, 14, 10),
                decoration: const BoxDecoration(
                    gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Color(0xB3000000)])),
                child: Row(children: [
                  Expanded(
                      child: Text(room.name,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600))),
                  if (selected)
                    CircleAvatar(
                        radius: 10,
                        backgroundColor: AppTheme.primaryColor,
                        child: Icon(Icons.check,
                            color: AppTheme.textOnPrimary, size: 14)),
                ]),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildBackgroundCard() {
    final current = ref.watch(currentBackgroundProvider);
    final room = Rooms.of(ref.watch(currentCharacterProvider));
    final inRoom = current.id == Rooms.backgroundId;
    final motion = ref.watch(backgroundMotionProvider);
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('聊天背景',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 16),
        if (room != null) ...[
          _buildRoomTile(room, selected: inRoom),
          const SizedBox(height: 16),
          if (inRoom) ...[
            DropdownButtonFormField<RoomLight?>(
              key: const Key('room-light'),
              value: ref.watch(roomLightChoiceProvider),
              isExpanded: true,
              decoration: const InputDecoration(labelText: '房间光线'),
              items: [
                const DropdownMenuItem(value: null, child: Text('跟着时间走')),
                for (final light in RoomLight.values)
                  DropdownMenuItem(
                      value: light, child: Text('固定为${light.label}')),
              ],
              onChanged: (light) => saveRoomLight(ref, light),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RoomWeather?>(
              key: const Key('room-weather'),
              value: ref.watch(roomWeatherChoiceProvider),
              isExpanded: true,
              decoration: const InputDecoration(labelText: '窗外天气'),
              items: [
                const DropdownMenuItem(value: null, child: Text('跟随真实天气')),
                for (final kind in RoomWeather.values)
                  DropdownMenuItem(value: kind, child: Text('固定为${kind.label}')),
              ],
              onChanged: (kind) => saveRoomWeather(ref, kind),
            ),
            const SizedBox(height: 8),
            Text(
                '光线随时间变化，夜间自动开灯。'
                '${WorldContext.configuredCity(ref.read(storageServiceProvider)).isEmpty ? '填写所在城市后，窗外同步真实天气。' : ''}'
                '节日和生日时自动更换布置，房间内的部分物品可以点击互动。桌宠模式不显示房间。',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 16),
          ],
          Text('平面背景',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          const SizedBox(height: 12),
        ],
        DropdownButtonFormField<BackgroundMotion>(
          key: const Key('background-motion'),
          value: motion,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '背景动效'),
          items: const [
            DropdownMenuItem(
                value: BackgroundMotion.gentle, child: Text('舒缓动态')),
            DropdownMenuItem(
                value: BackgroundMotion.still, child: Text('静态背景')),
            DropdownMenuItem(
                value: BackgroundMotion.system, child: Text('跟随系统')),
          ],
          onChanged: (mode) {
            if (mode != null) saveBackgroundMotion(ref, mode);
          },
        ),
        const SizedBox(height: 8),
        Text(
            switch (motion) {
              BackgroundMotion.gentle => '背景随鼠标产生动态效果，专注陪学时减弱。',
              BackgroundMotion.still => '背景保持静止。',
              BackgroundMotion.system => '跟随系统的动画设置。',
            },
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        LayoutBuilder(builder: (context, constraints) {
          final count = (constraints.maxWidth / 150).floor().clamp(1, 6);
          final width = (constraints.maxWidth - (count - 1) * 12) / count;
          return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: PresetBackgrounds.all.map((bg) {
                final selected = current.id == bg.id;
                return SizedBox(
                    width: width,
                    child: Semantics(
                      selected: selected,
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(14),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => saveBackgroundChoice(ref, bg.id),
                          child: Ink(
                            height: 106,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: selected
                                      ? AppTheme.primaryColor
                                      : AppTheme.border,
                                  width: selected ? 2 : 1),
                              gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: bg.gradientColors),
                            ),
                            child: Column(children: [
                              Expanded(
                                  child: Align(
                                      alignment: Alignment.topRight,
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: selected
                                            ? CircleAvatar(
                                                radius: 10,
                                                backgroundColor:
                                                    AppTheme.primaryColor,
                                                child: Icon(Icons.check,
                                                    color: AppTheme.textOnPrimary,
                                                    size: 14))
                                            : const SizedBox.shrink(),
                                      ))),
                              Container(
                                  width: double.infinity,
                                  color: AppTheme.popup,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 9),
                                  child: Text(bg.name,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 12,
                                          color: AppTheme.textPrimary))),
                            ]),
                          ),
                        ),
                      ),
                    ));
              }).toList());
        }),
        const SizedBox(height: 12),
        TextButton.icon(
            onPressed: () => resetBackgroundChoice(ref),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('恢复角色默认背景')),
      ]),
    ));
  }

  /// 清除所有角色的聊天记录（带二次确认）
  Future<void> _showClearAllConfirmation() async {
    final confirmed = await confirmAction(context,
        title: '清除所有聊天记录',
        message: '将删除与所有角色的对话。清除前会自动备份，可从备份中恢复。',
        confirmLabel: '全部清除',
        danger: true);
    if (!confirmed || !mounted) return;
    await backupNow(ProviderScope.containerOf(context, listen: false),
        BackupReason.beforeClear);

    await ref.read(chatNotifierProvider.notifier).clearAllChats();
    ref.read(messageRefreshProvider.notifier).state++;
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清除所有角色的聊天记录')),
    );
  }
}

/// 左侧导航里的一类。
class _NavItem extends StatelessWidget {
  const _NavItem(
      {required this.section, required this.selected, required this.onTap});

  final SettingsSection section;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Material(
            color: !selected
                ? Colors.transparent
                : AppTheme.isDark
                    ? const Color(0x1FFFFFFF)
                    : AppTheme.card,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            animationDuration: const Duration(milliseconds: 180),
            child: InkWell(
              onTap: onTap,
              child: PressScale(
                pressed: .97,
                child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Icon(section.icon,
                      size: 20,
                      color: selected
                          ? AppTheme.accentPink
                          : AppTheme.textSecondary),
                  const SizedBox(width: 12),
                  Text(section.title,
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          color: AppTheme.textPrimary)),
                ]),
              ),
              ),
            ),
          ),
        ),
      );
}
