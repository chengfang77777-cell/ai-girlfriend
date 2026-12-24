import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/custom_vrm_store.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/daily_life.dart';
import '../../core/theme.dart';
import '../../models/character.dart';
import '../widgets/character_portrait.dart';

class CharacterCreatePage extends ConsumerStatefulWidget {
  final Character? editingCharacter;

  const CharacterCreatePage({super.key, this.editingCharacter});

  @override
  ConsumerState<CharacterCreatePage> createState() =>
      _CharacterCreatePageState();
}

class _CharacterCreatePageState extends ConsumerState<CharacterCreatePage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _ageController;
  late TextEditingController _styleController;
  late TextEditingController _voiceDescController;
  // 微信聊天记录模仿相关（保存到角色，主界面对话时持续模仿对方）
  late TextEditingController _otherWechatNameController;
  late TextEditingController _myWechatNameController;
  late TextEditingController _chatLogController;
  final Set<String> _selectedTraits = {};
  bool _isSaving = false;

  /// 恋爱角色只能是成年人
  static const int minAge = 18;

  bool get _isEditing => widget.editingCharacter != null;

  static const List<String> _availableTraits = [
    '温柔',
    '活泼',
    '知性',
    '傲娇',
    '治愈',
    '体贴',
    '可爱',
    '成熟',
    '开朗',
    '包容',
    '幽默',
    '冷静',
    '热情',
    '神秘',
    '优雅',
    '元气',
    '软萌',
    '粘人',
    '腹黑',
    '天真',
  ];

  // 可选的 VRM 建模
  static const List<Map<String, String>> _availableModels = [
    {'name': '温柔学姐', 'file': 'senpai.vrm', 'desc': '温柔知性'},
    {'name': '活泼青梅', 'file': 'genki.vrm', 'desc': '元气活力'},
    {'name': '傲娇同桌', 'file': 'tsundere.vrm', 'desc': '倔强可爱'},
    {'name': '知性御姐', 'file': 'oneesan.vrm', 'desc': '优雅成熟'},
    {'name': '治愈邻家', 'file': 'iyashi.vrm', 'desc': '温暖治愈'},
    {'name': '拉姆', 'file': 'ram.vrm', 'desc': '毒舌傲娇'},
    {'name': '蕾姆', 'file': 'rem.vrm', 'desc': '温柔坚定'},
  ];

  late String _selectedModel;
  List<CustomVrmEntry> _customVrms = const [];
  List<DailySlot>? _customSchedule;
  bool _generatingSchedule = false;

  @override
  void initState() {
    super.initState();
    final char = widget.editingCharacter;
    _nameController = TextEditingController(text: char?.name ?? '');
    _ageController =
        TextEditingController(text: char != null ? '${char.age}' : '');
    _styleController = TextEditingController(text: char?.speakingStyle ?? '');
    _voiceDescController =
        TextEditingController(text: char?.voiceDescription ?? '');
    _otherWechatNameController =
        TextEditingController(text: char?.wechatOtherName ?? '');
    _myWechatNameController =
        TextEditingController(text: char?.wechatMyName ?? '');
    _chatLogController = TextEditingController(text: char?.wechatChatLog ?? '');
    final storage = ref.read(storageServiceProvider);
    _customVrms = CustomVrmStore(storage).list();
    if (char != null) {
      final savedLines = DailyLife.loadCustom(storage, char.id);
      if (savedLines != null) {
        _customSchedule = [
          for (final line in savedLines)
            if (line.split(' ').length >= 3)
              DailySlot(
                start: line.split(' ')[0],
                flag: line.split(' ')[1],
                doing: line.split(' ').sublist(2).join(' '),
              ),
        ];
      }
      _selectedTraits.addAll(char.personalityTags);
      final rawPath = char.avatarModelPath.replaceAll('\\', '/');
      if (rawPath.startsWith('custom/') &&
          _customVrms.any((e) => e.relativePath == rawPath)) {
        _selectedModel = rawPath;
      } else {
        // 从已有角色的 modelPath 提取文件名
        final modelFile = rawPath.split('/').last;
        _selectedModel = _availableModels.any((m) => m['file'] == modelFile)
            ? modelFile
            : _availableModels.first['file']!;
      }
    } else {
      _selectedModel = _availableModels.first['file']!;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _ageController.dispose();
    _styleController.dispose();
    _voiceDescController.dispose();
    _otherWechatNameController.dispose();
    _myWechatNameController.dispose();
    _chatLogController.dispose();
    super.dispose();
  }

  void _toggleTrait(String trait) {
    setState(() {
      if (_selectedTraits.contains(trait)) {
        _selectedTraits.remove(trait);
      } else {
        _selectedTraits.add(trait);
      }
    });
  }

  String _generateId() {
    return 'custom_${DateTime.now().millisecondsSinceEpoch}';
  }

  Future<void> _saveCharacter() async {
    if (_isSaving) return; // 防止重复提交
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      // 按钮在最下面，出错的那一格多半在上面看不见的地方：滚过去
      await Scrollable.ensureVisible(invalid.first.context,
          alignment: .3, duration: const Duration(milliseconds: 260));
      return;
    }

    if (_selectedTraits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请至少选择一个性格标签')),
      );
      return;
    }

    setState(() => _isSaving = true);

    final name = _nameController.text.trim();
    final age = int.tryParse(_ageController.text.trim()) ?? 20;
    final style = _styleController.text.trim();
    final voiceDesc = _voiceDescController.text.trim();
    final otherName = _otherWechatNameController.text.trim();
    final myName = _myWechatNameController.text.trim();
    final chatLog = _chatLogController.text.trim();

    final avatarPath = _selectedModel.startsWith('custom/')
        ? _selectedModel
        : 'assets/models/$_selectedModel';

    final character = Character(
      id: widget.editingCharacter?.id ?? _generateId(),
      name: name,
      age: age,
      personalityTags: _selectedTraits.toList(),
      speakingStyle: style,
      avatarModelPath: avatarPath,
      isPreset: false,
      voiceDescription: voiceDesc.isNotEmpty ? voiceDesc : null,
      wechatOtherName: otherName.isNotEmpty ? otherName : null,
      wechatMyName: myName.isNotEmpty ? myName : null,
      wechatChatLog: chatLog.isNotEmpty ? chatLog : null,
    );

    try {
      if (_isEditing) {
        await ref
            .read(characterNotifierProvider.notifier)
            .updateCharacter(character);
      } else {
        await ref
            .read(characterNotifierProvider.notifier)
            .addCharacter(character);
        // Set the newly created character as current
        ref.read(currentCharacterIdProvider.notifier).state = character.id;
      }
      if (_customSchedule != null && _customSchedule!.isNotEmpty) {
        await DailyLife.saveCustom(
            ref.read(storageServiceProvider), character.id, _customSchedule!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('保存失败，请重试'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_isEditing ? '角色已更新' : '角色创建成功'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    Navigator.of(context).pop();
  }

  Future<void> _importLocalVrm() async {
    final bridge = ref.read(desktopBridgeProvider);
    final picked = await bridge.pickFile(
      title: '选择本地 VRM 3D 模型',
      filter: 'VRM 模型 (*.vrm)|*.vrm|所有文件 (*.*)|*.*',
    );
    if (picked == null || picked.isEmpty) return;
    try {
      final store = CustomVrmStore(ref.read(storageServiceProvider));
      final entry = await store.importFile(picked);
      if (!mounted) return;
      setState(() {
        _customVrms = store.list();
        _selectedModel = entry.relativePath;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入 VRM 模型「${entry.name}」')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    }
  }

  Future<void> _generateSchedule() async {
    final api = ref.read(llmApiProvider);
    if (api == null ||
        (!api.provider.allowsEmptyKey && api.apiKey.trim().isEmpty)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在设置中配置对话模型 API Key')),
      );
      return;
    }
    setState(() => _generatingSchedule = true);
    try {
      final name = _nameController.text.trim().isEmpty
          ? '她'
          : _nameController.text.trim();
      final traits = _selectedTraits.isEmpty
          ? '温柔自然'
          : _selectedTraits.join('、');
      final style = _styleController.text.trim();
      final raw = await api.completeText(
        messages: [
          {
            'role': 'system',
            'content': '你是一个角色日常作息生成器，只输出纯 JSON 对象，不要解释。格式：'
                '{"slots":[{"start":"HH:MM","flag":"z或b或-","doing":"在做什么"}]}'
                '。要求 6 到 8 个时间段覆盖全天，flag 中 z 表示睡觉，b 表示上课/上班，- 表示日常空闲。',
          },
          {
            'role': 'user',
            'content': '角色名：$name；性格：$traits；人设风格：$style。生成贴合人设的日常作息表。',
          },
        ],
        maxTokens: 500,
        temperature: 0.6,
        json: true,
      );
      final parsed = DailyLife.parseScheduleJson(raw);
      if (!mounted) return;
      if (parsed == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('生成格式未通过校验，请重试')),
        );
      } else {
        setState(() => _customSchedule = parsed);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('生成作息失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _generatingSchedule = false);
    }
  }

  Future<void> _removeCustomVrm(CustomVrmEntry entry) async {
    final store = CustomVrmStore(ref.read(storageServiceProvider));
    await store.remove(entry.id);
    if (!mounted) return;
    setState(() {
      _customVrms = store.list();
      if (_selectedModel == entry.relativePath) {
        _selectedModel = _availableModels.first['file']!;
      }
    });
  }

  Widget _formSection(String title, List<Widget> children) {
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 20),
        ...children,
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑角色' : '创建新角色'),
        centerTitle: false,
      ),
      body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Form(
                key: _formKey,
                // 不用懒加载的 ListView：滚出屏幕的输入框会被回收，点“创建”时就不校验了
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(_isEditing ? '继续认识她' : '让想象中的她，来到身边',
                            style: Theme.of(context).textTheme.headlineMedium),
                        const SizedBox(height: 8),
                        Text('从样子和性格开始。',
                            style: TextStyle(color: AppTheme.textSecondary)),
                        const SizedBox(height: 24),
                        Card(
                            child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: CharacterPortrait(
                                  key: ValueKey(_selectedModel),
                                  model: _selectedModel.replaceAll('.vrm', ''),
                                  fallback: _nameController.text,
                                  size: 112,
                                  radius: 22),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(
                                      _nameController.text.isEmpty
                                          ? '你的专属角色'
                                          : _nameController.text,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge),
                                  const SizedBox(height: 4),
                                  Text(
                                      _selectedTraits.isEmpty
                                          ? '每一点设定，都会让她更独特。'
                                          : _selectedTraits.join(' · '),
                                      style: TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontSize: 13)),
                                ])),
                          ]),
                        )),
                        const SizedBox(height: 28),
                        // Model selector
                        Row(children: [
                          Expanded(
                            child: Text(
                              '她的样子',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (ref.read(desktopBridgeProvider).isSupported)
                            TextButton.icon(
                                onPressed: _importLocalVrm,
                                icon: const Icon(Icons.file_upload_outlined,
                                    size: 18),
                                label: const Text('导入自己的模型（.vrm）')),
                        ]),
                        const SizedBox(height: 8),
                        LayoutBuilder(builder: (context, constraints) {
                          final columns =
                              (constraints.maxWidth / 150).floor().clamp(2, 5);
                          final width =
                              (constraints.maxWidth - (columns - 1) * 12) /
                                  columns;
                          return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                ..._availableModels,
                                for (final entry in _customVrms)
                                  {
                                    'file': entry.relativePath,
                                    'name': entry.name,
                                    'desc': '自己导入的',
                                  },
                              ].map((model) {
                                final selected =
                                    _selectedModel == model['file'];
                                final custom = _customVrms
                                    .where((e) =>
                                        e.relativePath == model['file'])
                                    .firstOrNull;
                                final card = SizedBox(
                                    width: width,
                                    child: Semantics(
                                      selected: selected,
                                      child: Material(
                                        color: AppTheme.card,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(18),
                                            side: BorderSide(
                                                width: selected ? 2 : 1,
                                                color: selected
                                                    ? AppTheme.accentPink
                                                    : AppTheme.border)),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () => setState(() =>
                                              _selectedModel = model['file']!),
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                      8, 8, 8, 12),
                                              child: Column(children: [
                                                AspectRatio(
                                                  aspectRatio: 1,
                                                  child: CharacterPortrait(
                                                      model: model['file']!
                                                          .replaceAll(
                                                              '.vrm', ''),
                                                      fallback: model['name']!,
                                                      radius: 12),
                                                ),
                                                const SizedBox(height: 10),
                                                Text(model['name']!,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 13,
                                                        fontWeight:
                                                            FontWeight.w600)),
                                                Text(model['desc']!,
                                                    style: TextStyle(
                                                        fontSize: 12,
                                                        color: AppTheme
                                                            .textSecondary)),
                                              ])),
                                        ),
                                      ),
                                    ));
                                if (custom == null) return card;
                                return Stack(children: [
                                  card,
                                  Positioned(
                                      top: 2,
                                      right: 2,
                                      child: IconButton(
                                          tooltip: '移除这个模型',
                                          visualDensity: VisualDensity.compact,
                                          icon: const Icon(Icons.close_rounded,
                                              size: 16),
                                          onPressed: () =>
                                              _removeCustomVrm(custom))),
                                ]);
                              }).toList());
                        }),
                        const SizedBox(height: 28),
                        _formSection('基本信息', [
                          // Name field
                          TextFormField(
                            controller: _nameController,
                            decoration: const InputDecoration(
                              labelText: '角色名字',
                              hintText: '输入角色的名字',
                              prefixIcon: Icon(Icons.person),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return '请输入角色名字';
                              }
                              if (value.trim().length > 20) {
                                return '名字不能超过20个字符';
                              }
                              return null;
                            },
                            onChanged: (_) => setState(() {}),
                          ),
                          const SizedBox(height: 16),

                          // Age field
                          TextFormField(
                            controller: _ageController,
                            decoration: const InputDecoration(
                              labelText: '年龄',
                              hintText: '18 岁以上，不填按 20 岁',
                              prefixIcon: Icon(Icons.cake),
                            ),
                            keyboardType: TextInputType.number,
                            validator: (value) {
                              final text = value?.trim() ?? '';
                              if (text.isEmpty) return null;
                              final age = int.tryParse(text);
                              if (age == null || age > 999) return '请输入有效的年龄';
                              if (age < minAge) return '她必须年满 $minAge 岁';
                              return null;
                            },
                          ),
                          const SizedBox(height: 24),
                        ]),
                        const SizedBox(height: 24),
                        _formSection('性格与声音', [
                          // Personality traits
                          Text(
                            '性格标签',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '选择角色的性格特点（至少选择一个）',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: _availableTraits.map((trait) {
                              final isSelected =
                                  _selectedTraits.contains(trait);
                              return FilterChip(
                                label: Text(trait),
                                selected: isSelected,
                                onSelected: (_) => _toggleTrait(trait),
                                selectedColor: colorScheme.primaryContainer,
                                checkmarkColor: colorScheme.onPrimaryContainer,
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 24),

                          // Speaking style (可选)
                          TextFormField(
                            controller: _styleController,
                            decoration: const InputDecoration(
                              labelText: '说话风格（可选）',
                              hintText: '描述角色说话的方式和语气...',
                              prefixIcon: Icon(Icons.record_voice_over),
                              alignLabelWithHint: true,
                            ),
                            maxLines: 4,
                            minLines: 2,
                            validator: (value) {
                              if (value != null && value.trim().length > 500) {
                                return '描述不能超过500个字符';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              '可选。留空则由 AI 根据性格标签和聊天记录自然发挥',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 24),

                          // Voice description
                          TextFormField(
                            controller: _voiceDescController,
                            decoration: const InputDecoration(
                              labelText: '音色描述（可选）',
                              hintText: '例如：温柔甜美的年轻女声，语速稍慢，带有撒娇感...',
                              prefixIcon: Icon(Icons.mic),
                              alignLabelWithHint: true,
                            ),
                            maxLines: 3,
                            minLines: 2,
                            validator: (value) {
                              if (value != null && value.trim().length > 300) {
                                return '描述不能超过300个字符';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              '使用文本描述来设计专属音色，留空则使用默认音色',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 32),
                        ]),
                        const SizedBox(height: 24),
                        _formSection('她的作息（可以不填）', [
                          Text('按她的性格排一张一天的时间表，她说起自己在做什么时会按这张表来。',
                              style: TextStyle(
                                  color: AppTheme.textSecondary, fontSize: 13)),
                          const SizedBox(height: 12),
                          for (final slot in _customSchedule ?? const <DailySlot>[])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(children: [
                                SizedBox(
                                    width: 56,
                                    child: Text(slot.start,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600))),
                                Expanded(child: Text(slot.doing)),
                              ]),
                            ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.tonalIcon(
                                onPressed: _generatingSchedule
                                    ? null
                                    : _generateSchedule,
                                icon: const Icon(Icons.auto_awesome, size: 16),
                                label: Text(_generatingSchedule
                                    ? '正在排…'
                                    : _customSchedule == null
                                        ? '让 AI 排一张'
                                        : '重新排一张')),
                          ),
                        ]),
                        const SizedBox(height: 24),
                        // 微信聊天风格模仿
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.chat_bubble_outline,
                                        color: colorScheme.primary),
                                    const SizedBox(width: 8),
                                    Text(
                                      '微信聊天风格模仿',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '可选。粘贴你和对方的微信聊天记录，创建角色后，她在主界面和你聊天时会一直模仿聊天记录中这个人的语气',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextFormField(
                                        controller: _otherWechatNameController,
                                        decoration: const InputDecoration(
                                          labelText: '对方微信名',
                                          hintText: '要模仿的人',
                                          prefixIcon:
                                              Icon(Icons.person_outline),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: TextFormField(
                                        controller: _myWechatNameController,
                                        decoration: const InputDecoration(
                                          labelText: '我的微信名',
                                          hintText: '你自己',
                                          prefixIcon: Icon(Icons.person),
                                          isDense: true,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _chatLogController,
                                  decoration: const InputDecoration(
                                    labelText: '聊天记录',
                                    hintText:
                                        '示例：\n我：在干嘛呢\n小美：刚下班，累死了\n我：晚上一起吃饭？\n小美：行啊，你来接我',
                                    alignLabelWithHint: true,
                                  ),
                                  maxLines: 7,
                                  minLines: 5,
                                ),
                                const SizedBox(height: 8),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12),
                                  child: Text(
                                    '留空则按普通方式聊天；填写后她会用聊天记录里「对方微信名」的口吻和你对话',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 32),

                        // Save button
                        FilledButton(
                          onPressed: _isSaving ? null : () => _saveCharacter(),
                          style: FilledButton.styleFrom(
                              minimumSize: const Size(double.infinity, 52)),
                          child: _isSaving
                              ? SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      color: AppTheme.textOnPrimary),
                                )
                              : Text(
                                  _isEditing ? '保存修改' : '创建角色',
                                  style: const TextStyle(fontSize: 15),
                                ),
                        ),
                      ]),
                ),
              ))),
    );
  }
}
