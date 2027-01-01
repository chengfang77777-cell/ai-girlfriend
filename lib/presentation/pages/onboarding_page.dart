import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/api_keys.dart';
import '../../data/llm_provider.dart';
import '../../data/user_profile.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';
import '../../domain/model_check.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../widgets/character_portrait.dart';
import '../widgets/press_scale.dart';
import 'home_page.dart';

/// 第一次打开时的三步：选她、填密钥、告诉她怎么叫你。每一步都可以跳过，
/// 之后都能在设置里改。
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  int _step = 0;
  String? _characterId;
  LlmProvider _provider = LlmProvider.deepseek;
  final _keyController = TextEditingController();
  final _nameController = TextEditingController();
  bool _testing = false;
  bool _obscure = true;
  ({bool ok, String message})? _result;

  @override
  void dispose() {
    _keyController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveKey() async {
    final storage = ref.read(storageServiceProvider);
    await storage.setSetting(AppConstants.llmProviderKey, _provider.id);
    ref.read(chatChoiceProvider.notifier).state = _provider.id;
    await ApiKeys(storage)
        .save(ModelRole.chat, _provider.vendor, _keyController.text);
    ref.read(apiKeysVersionProvider.notifier).state++;
  }

  Future<void> _next() async {
    if (_step == 0) {
      final id = _characterId ?? ref.read(allCharactersProvider).first.id;
      ref.read(currentCharacterIdProvider.notifier).state = id;
    } else if (_step == 1) {
      if (_keyController.text.trim().isNotEmpty) {
        setState(() {
          _testing = true;
          _result = null;
        });
        final result =
            await checkChatModel(_provider, _keyController.text.trim());
        if (!mounted) return;
        setState(() {
          _testing = false;
          _result = result;
        });
        if (!result.ok) return;
        await _saveKey();
      }
    } else {
      final name = _nameController.text.trim();
      if (name.isNotEmpty) {
        await ref
            .read(storageServiceProvider)
            .setSetting(UserProfile.nicknameKey, name);
      }
      return _finish();
    }
    if (mounted) setState(() => _step++);
  }

  Future<void> _finish() async {
    await ref
        .read(storageServiceProvider)
        .setSetting(AppConstants.onboardedKey, true);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => const HomePage(),
      transitionsBuilder: (_, animation, __, child) =>
          FadeTransition(opacity: animation, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final characters =
        ref.watch(allCharactersProvider).where((c) => c.isPreset).toList();
    final chosen = characters.where((c) => c.id == _characterId).firstOrNull ??
        characters.firstOrNull;
    final herName = chosen == null ? '她' : CharacterNames.nameOf(chosen);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1060),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 260),
                    child: Center(
                      key: ValueKey(_step),
                      child: SingleChildScrollView(
                        child: switch (_step) {
                          0 => _chooseStep(characters, chosen),
                          1 => _keyStep(herName),
                          _ => _nameStep(chosen, herName),
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(children: [
                  if (_step > 0)
                    TextButton(
                        onPressed:
                            _testing ? null : () => setState(() => _step--),
                        child: const Text('上一步')),
                  const Spacer(),
                  if (_step > 0)
                    TextButton(
                        onPressed: _testing
                            ? null
                            : () => _step == 2
                                ? _finish()
                                : setState(() => _step++),
                        child: const Text('跳过')),
                  const SizedBox(width: 8),
                  FilledButton(
                      onPressed: _testing ? null : _next,
                      child: Text(switch (_step) {
                        0 => '选择$herName',
                        1 => _testing ? '正在连接…' : '连接并继续',
                        _ => '开始使用',
                      })),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heading(String title, String subtitle) => Padding(
        padding: const EdgeInsets.only(bottom: 26),
        child: Column(children: [
          Text(title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineLarge),
          const SizedBox(height: 8),
          Text(subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(height: 1.7, color: AppTheme.textSecondary)),
        ]),
      );

  Widget _chooseStep(List<Character> characters, Character? chosen) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        _heading('选择角色', '之后可以随时更换，也可以创建自己的角色。'),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 14,
          runSpacing: 18,
          children: [
            for (final character in characters)
              _PersonChoice(
                character: character,
                selected: character.id == chosen?.id,
                onTap: () => setState(() => _characterId = character.id),
              ),
          ],
        ),
      ]);

  Widget _keyStep(String herName) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _heading('连接语言模型', '对话由语言模型生成，需要使用你自己的 API Key。\n密钥加密保存在本机。'),
          DropdownButtonFormField<String>(
            value: _provider.id,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '语言模型'),
            items: [
              for (final p in LlmProvider.chatModels)
                DropdownMenuItem(value: p.id, child: Text(p.name)),
            ],
            onChanged: _testing
                ? null
                : (id) => setState(() {
                      _provider = LlmProvider.fromId(id);
                      _result = null;
                    }),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _keyController,
            obscureText: _obscure,
            enabled: !_testing,
            autofocus: true,
            onSubmitted: (_) => _next(),
            decoration: InputDecoration(
              labelText: '${_provider.vendorName} API Key',
              suffixIcon: IconButton(
                tooltip: _obscure ? '显示密钥' : '隐藏密钥',
                icon: Icon(_obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 24,
            child: Text(
                _result?.message ??
                    '在${_provider.vendorName}开放平台创建 API Key，并粘贴到此处。',
                style: TextStyle(
                    fontSize: 13,
                    color: _result?.ok == false
                        ? AppTheme.angry
                        : AppTheme.textSecondary)),
          ),
        ]),
      );

  Widget _nameStep(Character? chosen, String herName) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (chosen != null) ...[
            CharacterPortrait.of(chosen, size: 132),
            const SizedBox(height: 22),
          ],
          _heading('你的称呼', '选填。留空时使用角色默认的称呼。'),
          TextField(
            controller: _nameController,
            autofocus: true,
            textAlign: TextAlign.center,
            maxLength: UserProfile.maxNameLength,
            onSubmitted: (_) => _next(),
            decoration:
                const InputDecoration(hintText: '比如 阿哲', counterText: ''),
          ),
        ]),
      );
}

class _PersonChoice extends StatelessWidget {
  const _PersonChoice(
      {required this.character, required this.selected, required this.onTap});

  final Character character;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final role = CharacterNames.roleOf(character);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: PressScale(
          pressed: .95,
          child: Padding(
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: 108,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        width: 3,
                        color: selected
                            ? AppTheme.accentPink
                            : Colors.transparent)),
                child: CharacterPortrait.of(character, size: 92),
              ),
              const SizedBox(height: 8),
              Text(CharacterNames.nameOf(character),
                  style: Theme.of(context).textTheme.titleMedium),
              Text(role ?? character.personalityTags.take(2).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          ),
        ),
      ),
    );
  }
}
