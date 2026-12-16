import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../core/backgrounds.dart';
import '../../data/api_keys.dart';
import '../../data/autostart.dart';
import '../../data/backup_service.dart';
import '../../data/deepseek_api.dart';
import '../../data/doubao_tts.dart';
import '../../data/llm_provider.dart';
import '../../data/preset_characters.dart';
import '../../data/qwen_tts.dart' show QwenTts;
import '../../data/speech_engine.dart';
import '../../data/speech_recognizer.dart';
import '../../data/usage_meter.dart';
import '../../data/voice_profiles.dart';
import '../../domain/chat_provider.dart';
import '../../domain/character_provider.dart';
import '../../domain/voice_provider.dart';
import '../../domain/background_provider.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/companion_settings.dart';
import '../../domain/companion/game_state/official_gsi_adapters.dart';
import '../../domain/companion/world_context.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../widgets/model_key_card.dart';
import '../widgets/smooth_route.dart';
import '../widgets/user_profile_card.dart';
import 'memory_page.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  /// 豆包语音的音色槽位 ID
  late TextEditingController _doubaoSlotsController;

  /// 正在生成音色
  bool _voiceBusy = false;
  int _previewIndex = 0;

  // 桌面陪伴
  late TextEditingController _blockedAppsController;
  late TextEditingController _gameAppsController;
  late TextEditingController _cityController;
  bool _autostart = false;
  Timer? _autostartTimer;

  static const Map<String, String> _ttsVoices = {
    '冰糖': '冰糖 (温柔沉稳)',
    '茉莉': '茉莉 (甜美元气)',
  };

  @override
  void initState() {
    super.initState();
    _doubaoSlotsController = TextEditingController(
        text: ref.read(doubaoTtsProvider).slots.join(', '));
    final companion = ref.read(companionControllerProvider);
    _blockedAppsController =
        TextEditingController(text: companion.settings.blockedApps.join(', '));
    _gameAppsController =
        TextEditingController(text: companion.settings.gameApps.join(', '));
    _cityController = TextEditingController(
        text: WorldContext.configuredCity(ref.read(storageServiceProvider)));
    _autostart = Autostart.cached ?? false;
    if (companion.started) {
      // Defer registry lookup until after the 200ms route animation finishes.
      _autostartTimer = Timer(const Duration(milliseconds: 250), () {
        Autostart.isEnabled().then((enabled) {
          if (mounted) setState(() => _autostart = enabled);
        });
      });
    }
  }

  @override
  void dispose() {
    _autostartTimer?.cancel();
    _doubaoSlotsController.dispose();
    _blockedAppsController.dispose();
    _gameAppsController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  /// 测试语言 / 识图模型的连接：发一句最短的话，报告用了多久。
  Future<String> _testChatModel(LlmProvider provider, String key) async {
    final api = DeepSeekApi(apiKey: key, provider: provider, maxRetries: 1);
    final watch = Stopwatch()..start();
    try {
      final reply = await api.completeText(
        messages: [
          {'role': 'user', 'content': '只回答两个字：你好'},
        ],
        maxTokens: 20,
      );
      final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      return reply.isEmpty
          ? '连上了，但模型没有回话（用时 $seconds 秒）'
          : '连接正常，用时 $seconds 秒';
    } catch (error) {
      final text = '$error';
      if (text.contains('401') || text.contains('认证失败')) {
        return '密钥不对：${provider.vendorName}拒绝了这把密钥';
      }
      return '连接失败：${text.length > 120 ? text.substring(0, 120) : text}';
    } finally {
      api.dispose();
    }
  }

  Future<void> _saveDoubaoSlots() async {
    final slots = DoubaoTts.parseSlots(_doubaoSlotsController.text);
    await ref.read(doubaoTtsProvider).saveSlots(slots);
    _doubaoSlotsController.text = slots.join(', ');
    if (!mounted) return;
    setState(() {});
    _notice(slots.isEmpty ? '没有填音色槽位：会用豆包现成的音色' : '已保存 ${slots.length} 个音色槽位');
  }

  /// 语言模型、识图模型、语音模型、语音输入四张卡片。
  List<Widget> _buildModelCards() {
    final storage = ref.read(storageServiceProvider);
    final chat = ref.watch(llmProviderProvider);
    final vision = ref.watch(visionProviderProvider);
    final ttsEngine = ref.watch(ttsEngineIdProvider);
    final noteStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5);

    final chatCustom = CustomLlmConfig.load(storage, forVision: false)
        .toProvider(forVision: false);
    final visionCustom = CustomLlmConfig.load(storage, forVision: true)
        .toProvider(forVision: true);

    return [
      ModelKeyCard(
        icon: Icons.smart_toy_outlined,
        title: '语言模型',
        subtitle: '负责和你聊天。角色的性格与互动方式不随模型改变。',
        role: ModelRole.chat,
        options: [
          ...LlmProvider.chatModels.map(ModelOption.of),
          ModelOption.of(chatCustom),
        ],
        selectedId: chat.id,
        onSelected: (id) async {
          final next = LlmProvider.fromId(id, storage: storage);
          await storage.setSetting(AppConstants.llmProviderKey, next.id);
          // 同步更新 Riverpod 状态，避免 Provider 缓存导致切换无效
          ref.read(llmProviderProvider.notifier).state = next;
        },
        onTest: (option, key) =>
            _testChatModel(LlmProvider.fromId(option.id, storage: storage), key),
        child: chat.id == LlmProvider.customChatId
            ? _CustomEndpointEditor(
                forVision: false,
                storage: storage,
                onSaved: () {
                  ref.read(customLlmVersionProvider.notifier).state++;
                  _notice('已保存自定义语言模型端点');
                },
              )
            : null,
      ),
      const SizedBox(height: 8),
      ModelKeyCard(
        icon: Icons.visibility_outlined,
        title: '识图模型',
        subtitle: '只在「工作陪伴」「游戏陪伴」时用：截图发给它，由它写成文字记录给语言模型看。'
            '和语言模型选同一个时，聊天时她会直接看截图。',
        role: ModelRole.vision,
        options: [
          ...LlmProvider.visionModels.map(ModelOption.of),
          ModelOption.of(visionCustom),
        ],
        selectedId: vision.id,
        onSelected: (id) async {
          final next = LlmProvider.visionFromId(id, storage: storage);
          if (next == null) return;
          await storage.setSetting(AppConstants.visionModelKey, next.id);
          ref.read(visionProviderProvider.notifier).state = next;
        },
        onTest: (option, key) =>
            _testChatModel(LlmProvider.visionFromId(option.id, storage: storage)!, key),
        child: vision.id == LlmProvider.customVisionId
            ? _CustomEndpointEditor(
                forVision: true,
                storage: storage,
                onSaved: () {
                  ref.read(customLlmVersionProvider.notifier).state++;
                  _notice('已保存自定义识图模型端点');
                },
              )
            : null,
      ),
      const SizedBox(height: 8),
      ModelKeyCard(
        icon: Icons.graphic_eq_rounded,
        title: '语音模型',
        subtitle: '负责把她的话念出来。换模型后，下面「声音」里可以试听。',
        role: ModelRole.tts,
        options: [
          for (final id in TtsEngines.all)
            ModelOption(
              id: id,
              name: TtsEngines.names[id]!,
              description: TtsEngines.descriptions[id]!,
              vendor: TtsEngines.vendors[id]!,
            ),
        ],
        selectedId: ttsEngine,
        onSelected: (id) async {
          await storage.setSetting(AppConstants.ttsEngineKey, id);
          ref.read(ttsEngineIdProvider.notifier).state = id;
        },
        onKeySaved: () {
          if (mounted) setState(() {});
        },
        child: ttsEngine != TtsEngines.doubao
            ? null
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                    '「音色设计」要占用豆包语音控制台「音色库 - 我的音色」里的槽位，每个角色占一个。'
                    '填了槽位，她第一次说话时会按人设设计专属音色；没填或不够用时，用豆包现成的音色。'
                    '密钥要用豆包语音控制台「API 管理」里的，火山方舟的密钥在这里不能用。',
                    style: noteStyle),
              ]),
      ),
      const SizedBox(height: 8),
      ModelKeyCard(
        icon: Icons.keyboard_voice_outlined,
        title: '语音输入',
        subtitle: '按键说话、开放麦时，把你说的话转成文字。',
        role: ModelRole.asr,
        options: [
          for (final id in AsrEngines.all)
            ModelOption(
              id: id,
              name: AsrEngines.names[id]!,
              description: AsrEngines.descriptions[id]!,
              vendor: AsrEngines.vendors[id]!,
            ),
        ],
        selectedId: storage.getSetting<String>(AppConstants.asrEngineKey) ??
            (ApiKeys(storage).has(AsrEngines.vendors[AsrEngines.doubao]!)
                ? AsrEngines.doubao
                : AsrEngines.mimo),
        // 下一句话就按新的选择识别，不用重启
        onSelected: (id) async {
          await storage.setSetting(AppConstants.asrEngineKey, id);
          if (mounted) setState(() {});
        },
        onKeySaved: () {
          if (mounted) setState(() {});
        },
      ),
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
    if (!notifier.streamingAvailable) {
      _notice('播放器还没准备好：回到主页等她出现后再来试听');
      return;
    }
    final lines = VoiceProfiles.forCharacter(character).lines;
    final line = lines[_previewIndex++ % lines.length];
    await notifier.speak(line, character: character);
    // 第一次试听可能刚生成了音色，刷新一下卡片上的说明
    if (mounted) setState(() {});
  }

  Future<void> _regenerateVoice(Character character) async {
    setState(() => _voiceBusy = true);
    try {
      final engine = ref.read(speechEngineProvider);
      if (engine == null) return;
      await engine.regenerateVoice(character);
      if (!mounted) return;
      _notice('新音色好了，听听看');
      _previewIndex = 0;
      await _previewVoice(character);
    } on SpeechException catch (error) {
      _notice(error.message);
    } catch (_) {
      _notice('音色生成失败，请重试');
    } finally {
      if (mounted) setState(() => _voiceBusy = false);
    }
  }

  /// 当前角色的专属音色（千问语音、豆包语音）。用 MiMo 语音时不显示。
  Widget _buildVoiceCard() {
    final character = ref.watch(currentCharacterProvider);
    final engine = ref.watch(speechEngineProvider);
    ref.watch(apiKeysVersionProvider);
    if (engine == null) return const SizedBox.shrink();
    final hasKey = engine.available;
    // 豆包没有空槽位时 cachedVoice 是现成音色，不算“已经生成了专属音色”
    final ready = character != null &&
        (engine is DoubaoTts
            ? engine.designedVoice(character) != null
            : engine.cachedVoice(character) != null);
    final noSlots = engine is DoubaoTts && engine.slots.isEmpty;
    final note = !hasKey
        ? '在上面的「语音模型」里填好密钥后，每个角色会按人设生成专属音色。没填时暂时用 MiMo 语音。'
        : character == null
            ? '先在主页选一个角色。'
            : noSlots
                ? '还没有填音色槽位，现在用的是豆包现成的音色。在上面填好槽位后，会按人设为她设计专属音色。'
                : engine is QwenTts && engine.isRefining(character)
                    ? '已经先用上第一次生成的音色，后台正在按同一段描述再生成两次（多生成两次效果更好），好了会自动换上。'
                    : ready
                        ? '已经按人设为她生成了专属音色。同一段描述每次生成的声音都不太一样，不满意可以重新生成，多试几次。'
                        : '第一次让她说话时会按人设自动生成专属音色，也可以现在就生成。';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.record_voice_over_outlined),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    character == null ? '她的声音' : '${CharacterNames.nameOf(character)}的声音',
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
              style: const TextStyle(
                  color: AppTheme.textSecondary, fontSize: 13, height: 1.6)),
          if (hasKey && character != null) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 12, runSpacing: 8, children: [
              FilledButton.tonalIcon(
                  onPressed:
                      _voiceBusy ? null : () => _previewVoice(character),
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: const Text('试听一句')),
              if (!noSlots)
                OutlinedButton.icon(
                  onPressed:
                      _voiceBusy ? null : () => _regenerateVoice(character),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(ready ? '重新生成音色' : '生成音色')),
            ]),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final autoPlayVoice = ref.watch(autoPlayVoiceProvider);
    final storage = ref.read(storageServiceProvider);
    final currentVoice = storage.getSetting<String>(AppConstants.ttsVoiceKey) ??
        AppConstants.defaultVoice;
    final currentProvider = ref.watch(llmProviderProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
        centerTitle: false,
      ),
      body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: Builder(builder: (context) {
                final ttsEngine = ref.watch(ttsEngineIdProvider);
                final companionStarted =
                    ref.watch(companionControllerProvider).started;
                final sections = <Widget Function()>[
                  () => Text('让陪伴更合心意',
                      style: Theme.of(context).textTheme.headlineMedium),
                  () => const Padding(
                        padding: EdgeInsets.only(top: 8, bottom: 28),
                        child: Text('调整对话、声音和空间，保留你喜欢的相处方式。',
                            style: TextStyle(color: AppTheme.textSecondary)),
                      ),
                  () => _sectionHeading('关于你', '告诉她你是谁，她才叫得出你的名字、记得你的日子'),
                  () => const UserProfileCard(),
                  () => Padding(
                        padding: const EdgeInsets.only(top: 8, bottom: 16),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _cityController,
                                    decoration: const InputDecoration(
                                      labelText: '所在城市（用于天气话题，可留空）',
                                      hintText: '例如：北京 / 上海',
                                      isDense: true,
                                      prefixIcon: Icon(
                                          Icons.wb_sunny_outlined,
                                          size: 18),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: () async {
                                    final city = _cityController.text.trim();
                                    await storage.setSetting(
                                        WorldContext.citySettingKey, city);
                                    if (city.isEmpty) {
                                      _notice('已清空城市设置，不请求天气');
                                      return;
                                    }
                                    final summary =
                                        await WorldContext.refreshWeather(
                                            storage);
                                    if (!mounted) return;
                                    _notice(summary != null
                                        ? '已更新：$summary'
                                        : '已保存城市，天气将在网络可用时更新');
                                  },
                                  child: const Text('保存城市'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  () => _sectionHeading('模型与密钥',
                      '语言、识图、语音各选各的模型、各填各的密钥，可以随意搭配；换模型时会带出之前填过的密钥'),
                  () => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: _buildModelCards(),
                        ),
                      ),
                  () => _sectionHeading('声音', '选择她的声音与朗读方式'),
                  () => Card(
                        child: SwitchListTile(
                          title: const Text('自动朗读'),
                          subtitle: const Text('AI 回复后自动朗读'),
                          secondary: const Icon(Icons.volume_up),
                          value: autoPlayVoice,
                          onChanged: (value) {
                            ref.read(autoPlayVoiceProvider.notifier).state =
                                value;
                            storage.setSetting(AppConstants.autoPlayKey, value);
                          },
                        ),
                      ),
                  () => Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _buildVoiceCard(),
                      ),
                  if (ttsEngine == TtsEngines.mimo)
                    () => Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Card(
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
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24),
                                  child: Text(
                                    '预设角色有专属音色，此设置仅对未配置音色的自定义角色生效',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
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
                                        storage.setSetting(
                                            AppConstants.ttsVoiceKey, value);
                                        setState(() {});
                                      }
                                    },
                                    activeColor: colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                  () => const SizedBox(height: 16),
                  if (companionStarted) ...[
                    () =>
                        _sectionHeading('桌面陪伴', '让她看得到屏幕、听得到你，并在合适的时候先开口'),
                    () => Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: _buildCompanionCards(),
                          ),
                        ),
                  ],
                  () => _sectionHeading('陪伴空间', '选择与你此刻心情相配的背景'),
                  () => Padding(
                        padding: const EdgeInsets.only(bottom: 28),
                        child: _buildBackgroundCard(),
                      ),
                  () => _sectionHeading('应用与数据', '应用信息与聊天记录'),
                  () => Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(Icons.info_outline,
                                      color: colorScheme.primary),
                                  const SizedBox(width: 8),
                                  Text(
                                    '关于',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                              _buildInfoRow('应用名称', 'AI 女友', colorScheme),
                              const Divider(),
                              _buildInfoRow('版本', '1.0.0', colorScheme),
                              const Divider(),
                              _buildInfoRow(
                                  'AI 模型',
                                  '${currentProvider.name} ${currentProvider.model}',
                                  colorScheme),
                              const Divider(),
                              _buildInfoRow('SDK', 'Flutter 3.2+', colorScheme),
                            ],
                          ),
                        ),
                      ),
                  () => Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: _buildBackupCard(),
                      ),
                  () => Padding(
                        padding: const EdgeInsets.only(top: 16, bottom: 32),
                        child: Card(
                          child: ListTile(
                            leading: Icon(Icons.delete_sweep,
                                color: colorScheme.error),
                            title: Text(
                              '清除所有聊天记录',
                              style: TextStyle(
                                color: colorScheme.error,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: const Text('删除全部角色的对话记录，此操作不可恢复'),
                            onTap: _showClearAllConfirmation,
                          ),
                        ),
                      ),
                ];
                return ListView.builder(
                  padding: const EdgeInsets.all(24),
                  cacheExtent: 600,
                  itemCount: sections.length,
                  itemBuilder: (context, index) => sections[index](),
                );
              }))),
    );
  }

  /// 桌面陪伴的全部开关（仅 Windows 桌面版显示）。
  List<Widget> _buildCompanionCards() {
    final companion = ref.watch(companionControllerProvider);
    final settings = companion.settings;
    final provider = ref.watch(llmProviderProvider);
    final vision = ref.watch(visionProviderProvider);
    final visionReady = ref.watch(visionApiProvider) != null;
    final character = ref.watch(currentCharacterProvider);
    final storage = ref.read(storageServiceProvider);
    final usage = UsageMeter(storage).today();
    final colorScheme = Theme.of(context).colorScheme;
    final noteStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant);
    void update(CompanionSettings next) => companion.updateSettings(next);
    final seen = companion.journal.render(DateTime.now(), max: 5);

    return [
      Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.visibility_outlined),
            title: const Text('看屏幕'),
            subtitle: Text('只有在主页点了「工作陪伴」或「游戏陪伴」之后，才会把缩小后的截图发给识图模型'
                '（现在是 ${vision.name}）；普通聊天不看屏幕，退出陪伴就停止。截图只用于当次请求，本机不保存。'
                '${visionReady ? '' : '\n识图模型还没有填密钥：要用这两种陪伴，请先在上面的「识图模型」里填好。'}'),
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
          ),
          _shotIntervalTile(
            icon: Icons.work_outline_rounded,
            label: '工作陪伴',
            seconds: settings.workShotSeconds,
            vision: vision,
            onChanged: (value) =>
                update(settings.copyWith(workShotSeconds: value)),
          ),
          _shotIntervalTile(
            icon: Icons.sports_esports_outlined,
            label: '游戏陪伴',
            seconds: settings.gameShotSeconds,
            vision: vision,
            onChanged: (value) =>
                update(settings.copyWith(gameShotSeconds: value)),
          ),
          _shotIntervalTile(
            icon: Icons.live_tv_outlined,
            label: '看剧陪伴',
            seconds: settings.watchShotSeconds,
            vision: vision,
            onChanged: (value) =>
                update(settings.copyWith(watchShotSeconds: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.bolt_rounded),
            title: const Text('陪玩 / 看剧极速单跳直看（2~3 帧因果连看）'),
            subtitle: const Text(
                '对话模型本身支持看图时，直接附带本地最近 2~3 帧画面一次开口，砍掉二次转述延迟且省去后台定时识图费'),
            value: settings.directGameVision,
            onChanged: (value) =>
                update(settings.copyWith(directGameVision: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.article_outlined),
            title: const Text('工作模式原生读原文 + 本地离线 OCR'),
            subtitle: const Text(
                '直接读取编辑器/网页/剪贴板清晰原文并用本机离线 OCR 兜底（<150ms、免模糊猜字、自动脱敏密码与密钥）；仅看图设计软件才发原图'),
            value: settings.workNativeText,
            onChanged: (value) =>
                update(settings.copyWith(workNativeText: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.radar_rounded),
            title: const Text('游戏实时状态感知（Apex HUD / LOL / CS2 / Dota 2）'),
            subtitle: Text(
                '100% 反作弊安全只读：Apex 用纯外置 DXGI 局部血量/护甲/英文 HUD 解析（适配 1920×1200 及 16:9），碎甲/残血/击杀/决赛圈即时提醒；LOL/CS2/Dota2 走官方只读本地接口\n当前状态：${companion.gameState.previewLabel}'),
            value: settings.gameStateSense,
            onChanged: (value) =>
                update(settings.copyWith(gameStateSense: value)),
          ),
          if (settings.gameStateSense)
            Padding(
              padding: const EdgeInsets.fromLTRB(56, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('复制 CS2 官方 GSI 配置'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(
                          text: ValveGsiServer.cs2ConfigContent()));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text(
                            '已复制 CS2 GSI 配置，保存为 game/csgo/cfg/gamestate_integration_aigirlfriend.cfg 即可'),
                        behavior: SnackBarBehavior.floating,
                      ));
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('复制 Dota 2 官方 GSI 配置'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(
                          text: ValveGsiServer.dota2ConfigContent()));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                        content: Text(
                            '已复制 Dota 2 GSI 配置，保存为 game/dota/cfg/gamestate_integration/gamestate_integration_aigirlfriend.cfg 即可'),
                        behavior: SnackBarBehavior.floating,
                      ));
                    },
                  ),
                ],
              ),
            ),
          SwitchListTile(
            secondary: const Icon(Icons.chat_bubble_outline_rounded),
            title: const Text('主动搭话'),
            subtitle: const Text('你不说话时她会挑时机先开口；开会、陪学专注时不打扰，游戏与看剧模式会主动陪聊'),
            value: settings.proactive,
            onChanged: (value) => update(settings.copyWith(proactive: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.waving_hand_outlined),
            title: const Text('打开应用时她先打招呼'),
            subtitle: const Text('按隔了多久、现在几点、上次聊到哪说一句；刚关掉又打开时不重复打招呼'),
            value: settings.proactive && settings.greetOnOpen,
            onChanged: settings.proactive
                ? (value) => update(settings.copyWith(greetOnOpen: value))
                : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.wb_twilight_rounded),
            title: const Text('早安、饭点、晚安'),
            subtitle: const Text('早上、午饭、晚饭、睡前各说一句，一天一次'),
            value: settings.proactive && settings.dailyMoments,
            onChanged: settings.proactive
                ? (value) => update(settings.copyWith(dailyMoments: value))
                : null,
          ),
          ListTile(
            leading: const Icon(Icons.speed_rounded),
            title: const Text('话多程度'),
            subtitle: const Text('被你晾着不理时，她会自己把间隔拉长'),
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
                      final level = value.first;
                      final (minSec, maxSec) =
                          CompanionSettings.presetRangeForTalkativeness(level);
                      update(settings.copyWith(
                        talkativeness: level,
                        proactiveMinSeconds: minSec,
                        proactiveMaxSeconds: maxSec,
                      ));
                    }
                  : null,
            ),
          ),
          _proactiveIntervalTile(
            settings: settings,
            character: character,
            onChanged: (minSec, maxSec) => update(settings.copyWith(
              proactiveMinSeconds: minSec,
              proactiveMaxSeconds: maxSec,
            )),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.sports_esports_outlined),
            title: const Text('打游戏或全屏时藏起来'),
            subtitle: const Text(
                '全屏应用在前台、或开着游戏陪伴时，她不出现在屏幕上，只保留声音；关掉后她一直留在屏幕上'),
            value: settings.hideInFullscreen,
            onChanged: (value) =>
                update(settings.copyWith(hideInFullscreen: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.picture_in_picture_alt_outlined),
            title: const Text('桌宠小窗'),
            subtitle: const Text('缩成右下角一个置顶的小窗口，可以拖动；托盘图标也能切换'),
            value: settings.petMode,
            onChanged: (value) => update(settings.copyWith(petMode: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.auto_stories_outlined),
            title: const Text('长期记忆'),
            subtitle: const Text('聊得多了以后，她会把旧对话整理成摘要记住，只存在本机'),
            value: settings.memory,
            onChanged: (value) => update(settings.copyWith(memory: value)),
          ),
          ListTile(
            leading: const Icon(Icons.menu_book_outlined),
            title: const Text('她记得的事'),
            subtitle: const Text('看看她记住了什么：可以改、可以删，也可以手动加一条；你说过要发生的事也在这里'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context)
                .push(smoothPageRoute<void>(const MemoryPage())),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.more_horiz_rounded),
            title: const Text('想得久时先应一声'),
            subtitle: const Text('回复来得慢时她先“嗯……”一声再接着说（要开着自动朗读、用千问或豆包语音）'),
            value: settings.thinkingSound,
            onChanged: (value) =>
                update(settings.copyWith(thinkingSound: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.touch_app_outlined),
            title: const Text('摸头、戳脸时她会回话'),
            subtitle: const Text('点一下她的头顶或脸：她先有表情和小动作，再按自己的性格回一句（会记进聊天记录）；关掉后只有表情和动作'),
            value: settings.touchReplies,
            onChanged: (value) =>
                update(settings.copyWith(touchReplies: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.record_voice_over_outlined),
            title: const Text('游戏陪伴时喊她名字才回'),
            subtitle: const Text('打游戏时你多半也在跟队友说话：开放麦听到的话要喊了她的名字、或者正接着她刚说的话才发给她；按键说话不受影响'),
            value: settings.gameNeedsName,
            onChanged: (value) =>
                update(settings.copyWith(gameNeedsName: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.favorite_border_rounded),
            title: const Text('她有自己的心情'),
            subtitle: const Text('被你凶了会不高兴一阵、慢慢消气，开心时也会挂在脸上；聊得越多越亲近'),
            value: settings.moods,
            onChanged: (value) => update(settings.copyWith(moods: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.schedule_rounded),
            title: const Text('她有自己的作息'),
            subtitle: const Text('几点在上课、上班、吃饭、睡觉都有一张表，她说起自己在做什么时和时间对得上'),
            value: settings.dailyLife,
            onChanged: (value) => update(settings.copyWith(dailyLife: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.pause_circle_outline_rounded),
            title: const Text('暂停陪伴'),
            subtitle: const Text('暂时不看屏幕、不主动说话；你找她聊天不受影响，重启后自动恢复'),
            value: settings.paused,
            onChanged: (value) => update(settings.copyWith(paused: value)),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.keyboard_voice_outlined),
            title: const Text('按键说话'),
            subtitle: const Text('按住说话、松开发送，在游戏里也能用；配合原生 Silero VAD 降噪，使用上方所选语音识别引擎'),
            trailing: DropdownButton<int>(
              value: CompanionSettings.pushToTalkKeys
                      .containsKey(settings.pushToTalkKey)
                  ? settings.pushToTalkKey
                  : 0,
              items: [
                for (final entry in CompanionSettings.pushToTalkKeys.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) {
                if (value != null) {
                  update(settings.copyWith(pushToTalkKey: value));
                }
              },
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.hearing_outlined),
            title: const Text('开放麦'),
            subtitle: const Text('不用按键，听到你说话就自动识别；周围吵或者外放游戏声时建议关掉'),
            value: settings.openMic,
            onChanged: (value) => update(settings.copyWith(openMic: value)),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.headphones_outlined),
            title: const Text('我戴着耳机'),
            subtitle: const Text(
                '打开后她说话时也继续听：你连续说满两秒才会打断她，随口应一声不会；外放时请关闭，否则她会听见自己'),
            value: settings.headphones,
            onChanged: (value) => update(settings.copyWith(headphones: value)),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('应用名单',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            const SizedBox(height: 4),
            Text('填进程名，用逗号隔开，例如 wechat.exe。可以在任务管理器的“详细信息”里看到进程名。',
                style: noteStyle),
            const SizedBox(height: 16),
            TextField(
              controller: _blockedAppsController,
              decoration: const InputDecoration(
                  labelText: '不看的应用',
                  helperText: '这些应用在前台时不截图，也不记录窗口标题'),
              onSubmitted: (_) => _saveAppLists(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _gameAppsController,
              decoration: const InputDecoration(
                  labelText: '游戏',
                  helperText: '全屏游戏会自动识别；窗口化运行的游戏填在这里，她也会藏起来'),
              onSubmitted: (_) => _saveAppLists(),
            ),
            const SizedBox(height: 12),
            Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                    onPressed: _saveAppLists, child: const Text('保存名单'))),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.remove_red_eye_outlined),
            title: const Text('她最近看到的'),
            subtitle: Text(seen.isEmpty ? '还没有记录' : seen),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('今天的模型用量'),
            subtitle: Builder(builder: (_) {
              final yuan = usage.estimatedYuanFor(provider.id);
              final costNote = yuan == null
                  ? '（自定义/本地端点）'
                  : '，按${provider.vendorName}标价约 ¥${yuan.toStringAsFixed(3)}（未计缓存折扣）';
              return Text('${usage.requests} 次请求，'
                  '输入 ${usage.promptTokens} / 输出 ${usage.completionTokens} Token$costNote');
            }),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.power_settings_new_rounded),
            title: const Text('开机自动启动'),
            value: _autostart,
            onChanged: (value) async {
              final actual = await Autostart.setEnabled(value);
              if (mounted) setState(() => _autostart = actual);
            },
          ),
          ListTile(
            leading: Icon(Icons.psychology_alt_outlined,
                color: colorScheme.error),
            title: Text('清除她对当前角色的长期记忆',
                style: TextStyle(color: colorScheme.error)),
            subtitle: const Text('只清除整理出的摘要、事实和日记，不删除聊天记录'),
            onTap: _clearMemory,
          ),
        ]),
      ),
    ];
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
    final cost = perHour == null
        ? ''
        : perHour == 0
            ? '；${vision.name} 免费'
            : '；画面一直在变时约 ¥${perHour.toStringAsFixed(perHour < 1 ? 2 : 1)}/小时';
    return ListTile(
      leading: Icon(icon),
      title: Text('$label：每 $seconds 秒看一次屏幕'),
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

  /// 一行主动搭话间隔双端拖动条（秒）：控制最小到最大随机开口区间。
  Widget _proactiveIntervalTile({
    required CompanionSettings settings,
    required Character? character,
    required void Function(int minSeconds, int maxSeconds) onChanged,
  }) {
    const minBound = CompanionSettings.minProactiveSeconds;
    const maxBound = CompanionSettings.uiMaxProactiveSeconds;
    final rawStart = settings.proactiveMinSeconds.clamp(minBound, maxBound);
    final rawEnd = settings.proactiveMaxSeconds.clamp(rawStart, maxBound);
    final values = RangeValues(rawStart.toDouble(), rawEnd.toDouble());

    final characterHint = character == null
        ? '聊天、游戏、看剧模式下均会在这个区间内找时机主动开口（工作模式保持安静）'
        : () {
            final (effMin, effMax) = PresetCharacters.effectiveProactiveRange(
              character.id,
              settings.proactiveMinSeconds,
              settings.proactiveMaxSeconds,
            );
            final displayName = CharacterNames.nameOf(character);
            final trait = PresetCharacters.chattinessLabelOf(character.id);
            return '聊天、游戏、看剧模式下在区间内随机主动开口；当前角色「$displayName」$trait，实际约 $effMin ~ $effMax 秒';
          }();

    return ListTile(
      leading: const Icon(Icons.timer_outlined),
      title: Text(
          '主动开口间隔：${settings.proactiveMinSeconds} ~ ${settings.proactiveMaxSeconds} 秒'),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RangeSlider(
            values: values,
            min: minBound.toDouble(),
            max: maxBound.toDouble(),
            divisions: (maxBound - minBound) ~/ 5,
            labels: RangeLabels('$rawStart 秒', '$rawEnd 秒'),
            onChanged: settings.proactive
                ? (next) {
                    final nextMin =
                        next.start.round().clamp(minBound, maxBound);
                    final nextMax =
                        next.end.round().clamp(nextMin, maxBound);
                    if (nextMin != settings.proactiveMinSeconds ||
                        nextMax != settings.proactiveMaxSeconds) {
                      onChanged(nextMin, nextMax);
                    }
                  }
                : null,
          ),
          Text(characterHint),
        ],
      ),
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('清除长期记忆'),
        content: Text('确定让"${character.name}"忘掉整理出来的长期记忆吗？聊天记录不受影响。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('清除')),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(companionControllerProvider).memory.clear(character.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已清除"${character.name}"的长期记忆')));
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
            style:
                const TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
      ]),
    );
  }

  Widget _buildBackgroundCard() {
    final current = ref.watch(currentBackgroundProvider);
    final motion = ref.watch(backgroundMotionProvider);
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('聊天背景',
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
        const SizedBox(height: 16),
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
              BackgroundMotion.gentle => '移动鼠标感受柔光，轻点泛起微光。陪学专注时会放缓动态。',
              BackgroundMotion.still => '保留背景层次，让画面安静下来。',
              BackgroundMotion.system => '使用系统的减少动画偏好。',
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
                                            ? const CircleAvatar(
                                                radius: 10,
                                                backgroundColor:
                                                    AppTheme.primaryColor,
                                                child: Icon(Icons.check,
                                                    color: Colors.white,
                                                    size: 14))
                                            : const SizedBox.shrink(),
                                      ))),
                              Container(
                                  width: double.infinity,
                                  color: Colors.white.withOpacity(0.92),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 9),
                                  child: Text(bg.name,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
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
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text('清除所有聊天记录'),
        content: const Text(
          '将删除全部角色的对话记录，此操作不可恢复。确定继续吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('确定清除'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref.read(chatNotifierProvider.notifier).clearAllChats();
    ref.read(messageRefreshProvider.notifier).state++;
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已清除所有角色的聊天记录')),
    );
  }

  bool _backupIncludeKeys = false;

  Future<void> _exportBackup() async {
    final bridge = ref.read(desktopBridgeProvider);
    final now = DateTime.now();
    final dateTag =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final path = await bridge.saveFile(
      title: '导出应用数据备份',
      defaultName: 'ai_girlfriend_backup_$dateTag.json',
      filter: 'JSON 备份 (*.json)|*.json|所有文件 (*.*)|*.*',
    );
    if (path == null || path.isEmpty) return;
    try {
      final jsonStr = BackupService(ref.read(storageServiceProvider))
          .exportJson(includeApiKeys: _backupIncludeKeys);
      await File(path).writeAsString(jsonStr, flush: true);
      if (!mounted) return;
      _notice('数据备份已导出到：$path');
    } catch (e) {
      _notice('导出失败：$e');
    }
  }

  Future<void> _importBackup() async {
    final bridge = ref.read(desktopBridgeProvider);
    final path = await bridge.pickFile(
      title: '选择备份文件导入',
      filter: 'JSON 备份 (*.json)|*.json|所有文件 (*.*)|*.*',
    );
    if (path == null || path.isEmpty) return;
    try {
      final raw = await File(path).readAsString();
      final res = await BackupService(ref.read(storageServiceProvider))
          .importJson(raw, overwrite: false);
      ref.read(characterNotifierProvider.notifier).refresh();
      ref.read(messageRefreshProvider.notifier).state++;
      ref.read(apiKeysVersionProvider.notifier).state++;
      ref.read(customLlmVersionProvider.notifier).state++;
      loadBackgroundChoice(ref);
      if (!mounted) return;
      _notice('已导入 ${res.characters} 个自定义角色、${res.messages} 条消息、${res.settings} 项设置');
    } catch (e) {
      _notice('导入失败：$e');
    }
  }

  Widget _buildBackupCard() {
    final bridge = ref.watch(desktopBridgeProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.backup_outlined,
                  color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 8),
              const Text('数据备份与迁移',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            ]),
            const SizedBox(height: 6),
            Text(
              '导出角色设定、聊天记录、长期记忆、日记、心情亲密度及陪伴设置，换设备时可一键恢复。',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('导出时包含 API Key'),
              subtitle: const Text('默认关闭，避免在备份文件中保存明文密钥'),
              value: _backupIncludeKeys,
              onChanged: (v) => setState(() => _backupIncludeKeys = v),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: bridge.isSupported ? _exportBackup : null,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: const Text('导出 JSON 备份'),
                ),
                OutlinedButton.icon(
                  onPressed: bridge.isSupported ? _importBackup : null,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('导入合并备份'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: colorScheme.onSurface.withOpacity(0.7),
            ),
          ),
          const SizedBox(width: 20),
          Flexible(
              child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w500),
          )),
        ],
      ),
    );
  }
}

/// 自定义 OpenAI 兼容端点表单卡片内嵌编辑器（支持 Ollama / LM Studio / OpenRouter 等）。
class _CustomEndpointEditor extends StatefulWidget {
  const _CustomEndpointEditor({
    required this.forVision,
    required this.storage,
    required this.onSaved,
  });

  final bool forVision;
  final dynamic storage;
  final VoidCallback onSaved;

  @override
  State<_CustomEndpointEditor> createState() => _CustomEndpointEditorState();
}

class _CustomEndpointEditorState extends State<_CustomEndpointEditor> {
  late TextEditingController _baseUrlCtrl;
  late TextEditingController _modelCtrl;
  late bool _supportsVision;
  late bool _disableThinking;

  @override
  void initState() {
    super.initState();
    final cfg = CustomLlmConfig.load(widget.storage, forVision: widget.forVision);
    _baseUrlCtrl = TextEditingController(text: cfg.baseUrl);
    _modelCtrl = TextEditingController(text: cfg.model);
    _supportsVision = cfg.supportsVision;
    _disableThinking = cfg.disableThinking;
  }

  @override
  void dispose() {
    _baseUrlCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cfg = CustomLlmConfig(
      name: widget.forVision ? '自定义识图（OpenAI / Ollama）' : '自定义（OpenAI / Ollama）',
      baseUrl: _baseUrlCtrl.text,
      model: _modelCtrl.text,
      supportsVision: widget.forVision ? true : _supportsVision,
      disableThinking: _disableThinking,
    );
    await cfg.save(widget.storage, forVision: widget.forVision);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        TextField(
          controller: _baseUrlCtrl,
          decoration: const InputDecoration(
            labelText: 'Base URL（含 /v1）',
            hintText: '如 http://127.0.0.1:11434/v1 或 https://openrouter.ai/api/v1',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _modelCtrl,
          decoration: const InputDecoration(
            labelText: '模型名 (Model)',
            hintText: '如 qwen2.5:7b / llama3.2 / openai/gpt-4o-mini',
          ),
        ),
        const SizedBox(height: 8),
        if (!widget.forVision)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('此模型支持看图 (Vision)'),
            value: _supportsVision,
            onChanged: (v) => setState(() => _supportsVision = v),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('关闭深度思考 (thinking: disabled)'),
          subtitle: const Text('适配部分默认开启推理的兼容端点'),
          value: _disableThinking,
          onChanged: (v) => setState(() => _disableThinking = v),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.tonal(
            onPressed: _save,
            child: const Text('保存端点配置'),
          ),
        ),
      ],
    );
  }
}
