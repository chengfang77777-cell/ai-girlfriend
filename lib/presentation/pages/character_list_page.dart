import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../data/backup_service.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';
import '../../domain/data_safety.dart';
import '../widgets/character_card.dart';
import '../widgets/character_portrait.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/page_route.dart';
import 'character_create_page.dart';

class CharacterListPage extends ConsumerWidget {
  const CharacterListPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allCharacters = ref.watch(allCharactersProvider);
    final currentId = ref.watch(currentCharacterIdProvider);
    ref.watch(messageRefreshProvider);
    final presets = allCharacters.where((c) => c.isPreset).toList();
    final custom = allCharacters.where((c) => !c.isPreset).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('她们'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 20),
            child: FilledButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(softRoute(const CharacterCreatePage())),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('创建新角色'),
            ),
          ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1160),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 40),
            children: [
              // 自己创造的排在前面：它们才是你特意花过心思的
              if (custom.isNotEmpty) ...[
                _sectionTitle(context, '你创造的', custom.length),
                const SizedBox(height: 14),
                _characterGrid(context, ref, custom, currentId),
                const SizedBox(height: 32),
                _sectionTitle(context, '预设角色', presets.length),
                const SizedBox(height: 14),
              ],
              _characterGrid(context, ref, presets, currentId),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String title, int count) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(title,
          style: Theme.of(context)
              .textTheme
              .titleMedium
              ?.copyWith(fontWeight: FontWeight.w600)),
      const SizedBox(width: 10),
      Text('$count',
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 13)),
    ]);
  }

  /// 卡片上那行“上次聊到哪”。
  String? _lastLineOf(WidgetRef ref, String characterId) {
    final messages = ref.read(storageServiceProvider).getMessages(characterId);
    if (messages.isEmpty) return null;
    final last = messages.last;
    final text = last.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    return last.isUser ? '你：$text' : text;
  }

  void _choose(BuildContext context, WidgetRef ref, Character character) {
    ref.read(currentCharacterIdProvider.notifier).state = character.id;
    ref.read(messageRefreshProvider.notifier).state++;
    Navigator.of(context).pop();
  }

  Widget _characterGrid(BuildContext context, WidgetRef ref,
      List<Character> characters, String? currentId) {
    if (characters.isEmpty) return const Text('暂无预设角色');
    return LayoutBuilder(builder: (context, constraints) {
      final columns = (constraints.maxWidth / 240).floor().clamp(1, 4);
      final width = (constraints.maxWidth - (columns - 1) * 18) / columns;
      return Wrap(
        spacing: 18,
        runSpacing: 18,
        children: [
          for (final character in characters)
            SizedBox(
              width: width,
              child: CharacterCard(
                name: CharacterNames.nameOf(character),
                role: CharacterNames.roleOf(character),
                age: character.age,
                model: CharacterPortrait.modelOf(character),
                lastLine: _lastLineOf(ref, character.id),
                personalityTags: character.personalityTags
                    .map((tag) => PersonalityTag(label: tag))
                    .toList(),
                isSelected: character.id == currentId,
                onTap: () => _choose(context, ref, character),
                onEdit: character.isPreset
                    ? null
                    : () => Navigator.of(context).push(softRoute(
                        CharacterCreatePage(editingCharacter: character))),
                onDelete: character.isPreset
                    ? null
                    : () => _delete(context, ref, character),
                onClearChat: () => _clearChat(context, ref, character),
              ),
            ),
        ],
      );
    });
  }

  Future<void> _clearChat(
      BuildContext context, WidgetRef ref, Character character) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    await backupNow(container, BackupReason.beforeClear);
    await container.read(chatNotifierProvider.notifier).clearChat(character.id);
    container.read(messageRefreshProvider.notifier).state++;
    messenger.showSnackBar(SnackBar(
        content: Text('已清除与「${CharacterNames.nameOf(character)}」的聊天记录')));
  }

  Future<void> _delete(
      BuildContext context, WidgetRef ref, Character character) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await confirmAction(context,
        title: '删除角色',
        message:
            '确定要删除「${character.name}」吗？和她的聊天记录也会一起删除。\n删除前会自动备份一份，可以在「设置 - 数据」里恢复。',
        confirmLabel: '删除',
        danger: true);
    if (!confirmed) return;
    await backupNow(container, BackupReason.beforeClear);
    await container
        .read(characterNotifierProvider.notifier)
        .deleteCharacter(character.id);
    // 删掉的正好是当前角色：换回第一个，主页不至于空着
    if (container.read(currentCharacterIdProvider) == character.id) {
      final next = container.read(allCharactersProvider).firstOrNull?.id;
      container.read(currentCharacterIdProvider.notifier).state = next;
    }
  }
}
