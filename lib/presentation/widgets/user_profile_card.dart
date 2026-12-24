import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/user_profile.dart';
import '../../domain/background_provider.dart';
import '../../domain/character_provider.dart';

/// 设置页的「关于你」：名字、她怎么叫你、生日、在一起的日子。
///
/// 存在本机，下一句话就生效（每次聊天都重新读），不用重启。
class UserProfileCard extends ConsumerStatefulWidget {
  const UserProfileCard({super.key});

  @override
  ConsumerState<UserProfileCard> createState() => _UserProfileCardState();
}

class _UserProfileCardState extends ConsumerState<UserProfileCard> {
  late UserProfile _saved;
  late final TextEditingController _name;
  late final TextEditingController _nickname;
  int _birthdayMonth = 0;
  int _birthdayDay = 0;
  int _year = 0;
  int _month = 0;
  int _day = 0;

  @override
  void initState() {
    super.initState();
    _saved = UserProfile.load(ref.read(storageServiceProvider));
    _name = TextEditingController(text: _saved.name);
    _nickname = TextEditingController(text: _saved.nickname);
    _birthdayMonth = _saved.birthdayMonth;
    _birthdayDay = _saved.birthdayDay;
    final anniversary = _saved.anniversary;
    if (anniversary != null) {
      _year = anniversary.year;
      _month = anniversary.month;
      _day = anniversary.day;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _nickname.dispose();
    super.dispose();
  }

  /// 在一起的日子三个下拉框都选了才算填了；选出不存在的日期（2 月 30 日）时取当月最后一天。
  DateTime? get _anniversary {
    if (_year == 0 || _month == 0 || _day == 0) return null;
    final last = DateTime(_year, _month + 1, 0).day;
    return DateTime(_year, _month, _day > last ? last : _day);
  }

  UserProfile get _draft => UserProfile(
        name: _name.text.trim(),
        nickname: _nickname.text.trim(),
        birthdayMonth: _birthdayMonth,
        birthdayDay: _birthdayMonth == 0 ? 0 : _birthdayDay,
        anniversary: _anniversary,
      );

  bool get _changed {
    final draft = _draft;
    return draft.name != _saved.name ||
        draft.nickname != _saved.nickname ||
        (draft.hasBirthday ? draft.birthdayMonth : 0) != _saved.birthdayMonth ||
        (draft.hasBirthday ? draft.birthdayDay : 0) != _saved.birthdayDay ||
        draft.anniversary != _saved.anniversary;
  }

  Future<void> _save() async {
    final storage = ref.read(storageServiceProvider);
    final draft = _draft;
    final future = draft.anniversary?.isAfter(DateTime.now()) ?? false;
    if (future) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('在一起的日子不能是将来的日期'),
          behavior: SnackBarBehavior.floating));
      return;
    }
    await draft.save(storage);
    if (!mounted) return;
    setState(() => _saved = UserProfile.load(storage));
    // 今天正好是生日、纪念日的话，房间马上布置起来
    ref.invalidate(roomFestivalProvider);
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('已保存，她下一句话就知道了'),
        behavior: SnackBarBehavior.floating));
  }

  Widget _picker({
    required String label,
    required int value,
    required List<int> options,
    required String unit,
    required ValueChanged<int> onChanged,
    Key? key,
  }) {
    return DropdownButtonFormField<int>(
      key: key,
      value: options.contains(value) ? value : 0,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: 0, child: Text('不填')),
        for (final option in options)
          DropdownMenuItem(value: option, child: Text('$option$unit')),
      ],
      onChanged: (next) {
        if (next != null) setState(() => onChanged(next));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final noteStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.5);
    final now = DateTime.now();
    final draft = _draft;
    final together = draft.daysTogether(now);
    final toBirthday = draft.daysToBirthday(now);
    final summary = [
      if (toBirthday != null)
        toBirthday == 0 ? '今天是你的生日' : '离你的生日还有 $toBirthday 天',
      if (together != null) '今天是你们在一起的第 $together 天',
    ].join(' · ');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.person_outline_rounded, color: colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
                child: Text('让她认识你',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600))),
          ]),
          const SizedBox(height: 4),
          Text('都可以不填。填了以后她叫得出你的名字，记得你的生日和你们在一起多久了。只存在这台电脑上。',
              style: noteStyle),
          const SizedBox(height: 16),
          LayoutBuilder(builder: (context, constraints) {
            final wide = constraints.maxWidth >= 520;
            final name = TextField(
              key: const Key('profile-name'),
              controller: _name,
              maxLength: UserProfile.maxNameLength,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                  labelText: '你的名字', hintText: '她会这样称呼你', counterText: ''),
            );
            final nickname = TextField(
              key: const Key('profile-nickname'),
              controller: _nickname,
              maxLength: UserProfile.maxNameLength,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                  labelText: '想让她怎么叫你',
                  hintText: '不填就按她自己的习惯，比如学姐叫你“学弟”',
                  counterText: ''),
            );
            return wide
                ? Row(children: [
                    Expanded(child: name),
                    const SizedBox(width: 12),
                    Expanded(child: nickname),
                  ])
                : Column(children: [name, const SizedBox(height: 12), nickname]);
          }),
          const SizedBox(height: 18),
          Text('你的生日',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: _picker(
                    key: const Key('profile-birthday-month'),
                    label: '月',
                    value: _birthdayMonth,
                    options: [for (var m = 1; m <= 12; m++) m],
                    unit: ' 月',
                    onChanged: (month) {
                      _birthdayMonth = month;
                      if (month == 0) {
                        _birthdayDay = 0;
                      } else if (_birthdayDay > UserProfile.daysInMonth(month)) {
                        _birthdayDay = UserProfile.daysInMonth(month);
                      }
                    })),
            const SizedBox(width: 12),
            Expanded(
                child: _picker(
                    key: const Key('profile-birthday-day'),
                    label: '日',
                    value: _birthdayDay,
                    options: [
                      for (var d = 1;
                          d <=
                              UserProfile.daysInMonth(
                                  _birthdayMonth == 0 ? 1 : _birthdayMonth);
                          d++)
                        d
                    ],
                    unit: ' 日',
                    onChanged: (day) => _birthdayDay = day)),
          ]),
          const SizedBox(height: 18),
          Text('你们在一起的那一天',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                flex: 4,
                child: _picker(
                    key: const Key('profile-anniversary-year'),
                    label: '年',
                    value: _year,
                    options: [for (var y = now.year; y >= now.year - 30; y--) y],
                    unit: ' 年',
                    onChanged: (year) => _year = year)),
            const SizedBox(width: 12),
            Expanded(
                flex: 3,
                child: _picker(
                    label: '月',
                    value: _month,
                    options: [for (var m = 1; m <= 12; m++) m],
                    unit: ' 月',
                    onChanged: (month) => _month = month)),
            const SizedBox(width: 12),
            Expanded(
                flex: 3,
                child: _picker(
                    label: '日',
                    value: _day,
                    options: [for (var d = 1; d <= 31; d++) d],
                    unit: ' 日',
                    onChanged: (day) => _day = day)),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _changed ? AppTheme.textHint : AppTheme.primaryColor,
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
                child: Text(
                    _changed
                        ? '有改动，点「保存」后生效'
                        : _saved.isEmpty
                            ? '还没有填'
                            : summary.isEmpty
                                ? '已保存'
                                : '已保存 · $summary',
                    style: TextStyle(
                        fontSize: 12,
                        color: _changed
                            ? colorScheme.onSurfaceVariant
                            : AppTheme.primaryColor))),
            const SizedBox(width: 8),
            FilledButton.tonal(
                key: const Key('profile-save'),
                onPressed: _changed ? _save : null,
                child: const Text('保存')),
          ]),
        ]),
      ),
    );
  }
}
