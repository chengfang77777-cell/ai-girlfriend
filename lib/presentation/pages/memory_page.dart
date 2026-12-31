import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../domain/character_provider.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/memory_service.dart';
import '../../domain/companion/mood_service.dart';
import '../../domain/companion/reminder_service.dart';
import '../../models/character_names.dart';

/// 她记得的事：摘要、关于你的事实（按分类、带记下的时间）、你说过要发生的事、她的日记。
/// 都可以看；事实和摘要可以改、可以删，也可以手动加一条。
class MemoryPage extends ConsumerStatefulWidget {
  const MemoryPage({super.key});

  @override
  ConsumerState<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends ConsumerState<MemoryPage> {
  MemoryService get _memory => ref.read(companionControllerProvider).memory;
  DateTime _diaryMonth = DateTime(DateTime.now().year, DateTime.now().month);
  String? _selectedDiaryDay;

  static String _dateOf(int ms) {
    if (ms <= 0) return '';
    final time = DateTime.fromMillisecondsSinceEpoch(ms);
    final now = DateTime.now();
    return time.year == now.year
        ? '${time.month}月${time.day}日'
        : '${time.year}年${time.month}月${time.day}日';
  }

  String _nameOf(String id) {
    final character = ref.read(storageServiceProvider).getCharacter(id);
    return character == null ? '别的角色' : CharacterNames.nameOf(character);
  }

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// 加一条或改一条事实。[fact] 为 null 是新加。
  Future<void> _editFact(String characterId, [MemoryFact? fact]) async {
    final controller = TextEditingController(text: fact?.text ?? '');
    var category = fact?.category ?? MemoryCategories.other;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(fact == null ? '让她记住一件事' : '修改这件事'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                key: const ValueKey('memory-fact-text'),
                controller: controller,
                autofocus: true,
                maxLength: 60,
                maxLines: 2,
                minLines: 1,
                decoration: const InputDecoration(
                    labelText: '关于你的一件事', hintText: '例如：不吃香菜'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const ValueKey('memory-fact-category'),
                value: category,
                decoration: const InputDecoration(labelText: '分类'),
                items: [
                  for (final name in MemoryCategories.all)
                    DropdownMenuItem(value: name, child: Text(name)),
                ],
                onChanged: (value) {
                  if (value != null) setLocal(() => category = value);
                },
              ),
            ]),
          ),
          actions: [
            if (fact != null)
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop('delete'),
                  style: TextButton.styleFrom(
                      foregroundColor: Theme.of(ctx).colorScheme.error),
                  child: const Text('让她忘掉')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消')),
            FilledButton(
                key: const ValueKey('memory-fact-save'),
                onPressed: () => Navigator.of(ctx).pop('save'),
                child: const Text('保存')),
          ],
        ),
      ),
    );
    final text = controller.text.trim();
    // 等对话框的收起动画走完再释放，否则输入框还在用它
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (result == 'delete' && fact != null) {
      await _memory.deleteFact(characterId, fact.id);
      _notice('已经让她忘掉这件事');
    } else if (result == 'save' && text.isNotEmpty) {
      if (fact == null) {
        await _memory.remember(characterId, text, category: category);
      } else {
        await _memory.updateFact(characterId, fact.id,
            text: text, category: category);
      }
    } else {
      return;
    }
    if (mounted) setState(() {});
  }

  Future<void> _editSummary(String characterId, String current) async {
    final controller = TextEditingController(text: current);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('修改摘要'),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: controller,
            autofocus: true,
            maxLines: 8,
            minLines: 4,
            maxLength: 400,
            decoration: const InputDecoration(
                helperText: '她对你们关系和你近况的概括；下次整理记忆时会在这个基础上更新',
                helperMaxLines: 2),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('保存')),
        ],
      ),
    );
    final text = controller.text;
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (saved != true) return;
    await _memory.updateSummary(characterId, text);
    if (mounted) setState(() {});
  }

  Future<void> _clearAll(String characterId, String name) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('清除长期记忆'),
        content: Text('确定让"$name"忘掉这里的全部内容吗？聊天记录不受影响。\n'
            '别的角色也记着的基本情况和喜好，她仍然知道。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('取消')),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: TextButton.styleFrom(foregroundColor: AppTheme.angry),
              child: const Text('清除')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _memory.clear(characterId);
    if (mounted) setState(() {});
    _notice('已清除"$name"的长期记忆');
  }

  Widget _heading(String title, String subtitle, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(subtitle,
              style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
        ])),
        if (trailing != null) trailing,
      ]),
    );
  }

  /// 心情的起因是写给她看的（“我刚才对你说了……”）：换成你这边的说法。
  static String _fromYourSide(String cause) =>
      cause.replaceAll('你', '她').replaceAll('我', '你');

  @override
  Widget build(BuildContext context) {
    final character = ref.watch(currentCharacterProvider);
    final colorScheme = Theme.of(context).colorScheme;
    if (character == null) {
      return Scaffold(
          appBar: AppBar(title: const Text('她记得的事'), centerTitle: false),
          body: const Center(child: Text('先选一个角色')));
    }
    final memory = _memory.load(character.id);
    final reminders = ref.read(companionControllerProvider).reminders.all();
    final shared = _memory.sharedFacts(character.id);
    final now = DateTime.now();
    final days = memory.diary.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      appBar: AppBar(
        title: Text('${CharacterNames.nameOf(character)}记得的事'),
        centerTitle: false,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text('这些只存在这台电脑上。每个角色各记各的，只有你的基本情况和喜好大家都知道。',
                style: TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 24),

            // 她现在的心情、你们的亲密度（设置里关了“她有自己的心情”就不显示）
            if (ref.read(companionControllerProvider).settings.moods) ...[
              Builder(builder: (context) {
                final feeling = ref
                    .read(companionControllerProvider)
                    .mood
                    .load(character.id,
                        history: ref
                            .read(storageServiceProvider)
                            .getMessages(character.id));
                final milestone = MoodService.milestoneOf(feeling.closeness);
                final progress =
                    MoodService.nextMilestoneProgress(feeling.closeness);
                return Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        key: const ValueKey('memory-mood'),
                        leading: const Icon(Icons.favorite_border_rounded),
                        title: Text('现在：${MoodService.moodLabel(feeling)}'
                            '${feeling.cause.isEmpty ? '' : '（${_fromYourSide(feeling.cause)}）'}'),
                        subtitle: Text('亲密度：${MoodService.closenessLabel(feeling.closeness)}'
                            ' · ${feeling.closeness.round()}/100（每天聊天、说好话、摸摸头会慢慢涨）'),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Lv.${milestone.level} ${milestone.title}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.primary,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 6,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              milestone.level >= 5
                                  ? '已达成最高羁绊 · ${milestone.perk}'
                                  : '当前里程碑：${milestone.perk}',
                              style: TextStyle(
                                  fontSize: 12, color: AppTheme.textSecondary),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final m in MoodService.milestones)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: feeling.closeness >= m.minCloseness
                                          ? colorScheme.primary
                                              .withOpacity(0.12)
                                          : Colors.black.withOpacity(0.04),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      'Lv.${m.level} ${m.title}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: feeling.closeness >= m.minCloseness
                                            ? colorScheme.primary
                                            : AppTheme.textSecondary,
                                        fontWeight:
                                            milestone.level == m.level
                                                ? FontWeight.w600
                                                : FontWeight.normal,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 24),
            ],

            _heading('关于你', '聊天里整理出来的，和你亲口让她记的；点一条可以改',
                trailing: FilledButton.tonalIcon(
                    key: const ValueKey('memory-add'),
                    onPressed: () => _editFact(character.id),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('加一条'))),
            Card(
              child: memory.facts.isEmpty
                  ? const ListTile(
                      title: Text('还没有'),
                      subtitle: Text('聊得多了她会自己整理；也可以在聊天里说“记住……”，或者点右上角加一条'))
                  : Column(children: [
                      for (final category in MemoryCategories.all)
                        if (memory.facts
                            .any((f) => f.category == category)) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                            child: Align(
                                alignment: Alignment.centerLeft,
                                child: Text(category,
                                    style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: colorScheme.primary))),
                          ),
                          for (final fact in memory.facts
                              .where((f) => f.category == category))
                            ListTile(
                              key: ValueKey('fact-${fact.id}'),
                              dense: true,
                              title: Text(fact.text,
                                  style: const TextStyle(fontSize: 14.5)),
                              subtitle: Text([
                                if (fact.createdMs > 0)
                                  '${_dateOf(fact.createdMs)}记下',
                                fact.pinned ? '你让她记的' : '她自己整理的',
                              ].join(' · ')),
                              trailing: Icon(Icons.edit_outlined,
                                  size: 18, color: AppTheme.textSecondary),
                              onTap: () => _editFact(character.id, fact),
                            ),
                        ],
                      const SizedBox(height: 6),
                    ]),
            ),
            const SizedBox(height: 24),

            if (shared.isNotEmpty) ...[
              _heading('她也知道的', '你告诉别的角色的基本情况和喜好；可以改、可以删，不想共用就去设置里关掉'),
              Card(
                child: Column(children: [
                  for (final item in shared)
                    ListTile(
                      key: ValueKey('shared-${item.from}-${item.fact.id}'),
                      dense: true,
                      title: Text(item.fact.text,
                          style: const TextStyle(fontSize: 14.5)),
                      subtitle: Text([
                        if (item.fact.createdMs > 0)
                          '${_dateOf(item.fact.createdMs)}记下',
                        '${_nameOf(item.from)}记着的',
                      ].join(' · ')),
                      trailing: Icon(Icons.edit_outlined,
                          size: 18, color: AppTheme.textSecondary),
                      onTap: () => _editFact(item.from, item.fact),
                    ),
                ]),
              ),
              const SizedBox(height: 24),
            ],

            _heading('到点叫你', '到时间她会出声叫你；哪个角色在就由哪个来叫'),
            Card(
              child: reminders.isEmpty
                  ? const ListTile(
                      title: Text('还没有'),
                      subtitle: Text('跟她说“九点半提醒我吃药”“十分钟后叫我关火”就会记在这里'))
                  : Column(children: [
                      for (final reminder in reminders)
                        ListTile(
                          key: ValueKey('reminder-${reminder.id}'),
                          dense: true,
                          leading: const Icon(Icons.alarm_rounded, size: 20),
                          title: Text(reminder.text,
                              style: const TextStyle(fontSize: 14.5)),
                          subtitle:
                              Text(ReminderService.whenText(reminder, now)),
                          trailing: IconButton(
                            tooltip: '取消这条提醒',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () async {
                              await ref
                                  .read(companionControllerProvider)
                                  .reminders
                                  .remove(reminder.id);
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                    ]),
            ),
            const SizedBox(height: 24),

            _heading('你说过要发生的事', '快到时她会关心一句，过去之后会问你结果'),
            Card(
              child: memory.events.isEmpty
                  ? const ListTile(
                      title: Text('还没有'),
                      subtitle: Text('聊天里提到“周五面试”“下周出差”这类事，她会记在这里'))
                  : Column(children: [
                      for (final event in memory.events)
                        ListTile(
                          key: ValueKey('event-${event.id}'),
                          dense: true,
                          leading: const Icon(Icons.event_outlined, size: 20),
                          title: Text(event.text,
                              style: const TextStyle(fontSize: 14.5)),
                          subtitle: Text([
                            MemoryService.whenText(event, now),
                            if (event.askedMs > 0)
                              '问过结果了'
                            else if (event.cheeredMs > 0)
                              '提前关心过了',
                          ].join(' · ')),
                          trailing: IconButton(
                            tooltip: '不用她记这件事了',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () async {
                              await _memory.deleteEvent(character.id, event.id);
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                    ]),
            ),
            const SizedBox(height: 24),

            _heading('摘要', '她对你们的关系和你近况的概括',
                trailing: memory.summary.isEmpty
                    ? null
                    : TextButton(
                        onPressed: () =>
                            _editSummary(character.id, memory.summary),
                        child: const Text('修改'))),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                    width: double.infinity,
                    child: Text(
                        memory.summary.isEmpty
                            ? '还没有。聊够二十多句之后她会整理第一次。'
                            : memory.summary,
                        style: TextStyle(
                            height: 1.7,
                            color: memory.summary.isEmpty
                                ? AppTheme.textSecondary
                                : AppTheme.textPrimary))),
              ),
            ),
            const SizedBox(height: 24),

            _heading('她的日记', '每次整理记忆时写一句，点日历查看那天的心情记录'),
            _buildDiaryCalendarCard(
                days: days,
                diary: memory.diary,
                colorScheme: colorScheme),
            const SizedBox(height: 24),

            Card(
              child: ListTile(
                leading: Icon(Icons.psychology_alt_outlined,
                    color: colorScheme.error),
                title: Text('清除她对当前角色的长期记忆',
                    style: TextStyle(color: colorScheme.error)),
                subtitle: const Text('摘要、事实、要发生的事和日记都清掉，不删除聊天记录'),
                onTap: memory.isEmpty
                    ? null
                    : () => _clearAll(character.id, character.name),
              ),
            ),
            const SizedBox(height: 32),
          ]),
        ),
      ),
    );
  }

  Widget _buildDiaryCalendarCard({
    required List<String> days,
    required Map<String, String> diary,
    required ColorScheme colorScheme,
  }) {
    final activeDay = _selectedDiaryDay != null && diary.containsKey(_selectedDiaryDay)
        ? _selectedDiaryDay
        : (days.isNotEmpty ? days.first : null);
    final firstOfMonth = DateTime(_diaryMonth.year, _diaryMonth.month, 1);
    final daysInMonth = DateTime(_diaryMonth.year, _diaryMonth.month + 1, 0).day;
    final leadingBlanks = firstOfMonth.weekday - 1; // Monday = 0

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '${_diaryMonth.year}年${_diaryMonth.month}月',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                IconButton(
                  tooltip: '上个月',
                  icon: const Icon(Icons.chevron_left_rounded, size: 20),
                  onPressed: () => setState(() {
                    _diaryMonth = DateTime(
                        _diaryMonth.year, _diaryMonth.month - 1, 1);
                  }),
                ),
                IconButton(
                  tooltip: '下个月',
                  icon: const Icon(Icons.chevron_right_rounded, size: 20),
                  onPressed: () => setState(() {
                    _diaryMonth = DateTime(
                        _diaryMonth.year, _diaryMonth.month + 1, 1);
                  }),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final w in ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(
                    child: Center(
                      child: Text(w,
                          style: TextStyle(
                              fontSize: 11.5, color: AppTheme.textSecondary)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: leadingBlanks + daysInMonth,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 1.15,
              ),
              itemBuilder: (context, idx) {
                if (idx < leadingBlanks) return const SizedBox.shrink();
                final dayNum = idx - leadingBlanks + 1;
                final key = MemoryService.dateKey(
                    DateTime(_diaryMonth.year, _diaryMonth.month, dayNum));
                final hasEntry = diary.containsKey(key);
                final selected = key == activeDay;
                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: hasEntry
                      ? () => setState(() => _selectedDiaryDay = key)
                      : null,
                  child: Container(
                    decoration: BoxDecoration(
                      color: selected
                          ? colorScheme.primary.withOpacity(0.16)
                          : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$dayNum',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight:
                                hasEntry ? FontWeight.w600 : FontWeight.normal,
                            color: hasEntry
                                ? colorScheme.primary
                                : AppTheme.textSecondary,
                          ),
                        ),
                        if (hasEntry)
                          Container(
                            margin: const EdgeInsets.only(top: 2),
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 20),
            if (activeDay == null)
              Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text('还没有日记记录',
                    style: TextStyle(color: AppTheme.textSecondary)),
              )
            else ...[
              Text(activeDay,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary)),
              const SizedBox(height: 4),
              Text(
                diary[activeDay]!,
                style: const TextStyle(fontSize: 14.5, height: 1.55),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
