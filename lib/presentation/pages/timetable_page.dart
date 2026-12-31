import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/deepseek_api.dart';
import '../../domain/chat_provider.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/timetable_import.dart';
import '../../domain/companion/timetable_service.dart';
import '../widgets/confirm_dialog.dart';

/// 课表和作业：导入或手动加课，记要交的作业。所有角色共用一份，只存在本机。
class TimetablePage extends ConsumerStatefulWidget {
  const TimetablePage({super.key});

  @override
  ConsumerState<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends ConsumerState<TimetablePage> {
  TimetableService get _service =>
      ref.read(companionControllerProvider).timetable;

  /// 正在认截图或文字
  bool _reading = false;

  static const _maxWeek = 25;

  void _notice(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
  }

  Future<void> _save(Timetable table) async {
    await _service.save(table);
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- 导入

  Future<void> _fromImage({required bool clipboard}) async {
    final bridge = ref.read(companionControllerProvider).bridge;
    Uint8List? bytes;
    if (clipboard) {
      bytes = await bridge.readClipboardImage(maxWidth: 2560, quality: 92);
      if (bytes == null) {
        _notice('剪贴板里没有图片，先用 Win+Shift+S 截一张课表');
        return;
      }
    } else {
      final path = await bridge.pickFile(
          title: '选择课表截图',
          filter:
              '图片文件 (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp');
      if (path == null || path.isEmpty) return;
      try {
        bytes = await File(path).readAsBytes();
      } catch (_) {
        _notice('这个文件打不开');
        return;
      }
    }
    final image = bytes;
    await _askModel(
        ref.read(visionApiProvider), '识图模型', (api) => api.readImage(image,
            system: TimetableImport.system, ask: '这是我的课程表。${TimetableImport.ask}'));
  }

  Future<void> _fromFile() async {
    final path = await ref.read(companionControllerProvider).bridge.pickFile(
        title: '选择课表文件',
        filter: '课表文件 (*.ics;*.csv;*.txt)|*.ics;*.csv;*.txt');
    if (path == null || path.isEmpty) return;
    final String text;
    try {
      final bytes = await File(path).readAsBytes();
      text = utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      _notice('这个文件打不开');
      return;
    }
    if (path.toLowerCase().endsWith('.ics') &&
        TimetableImport.parseLocal(text) == null) {
      _notice('这个日历文件里没有读出课来，换成截图试试');
      return;
    }
    if (text.contains('\uFFFD')) {
      _notice('文件不是 UTF-8 编码：用 Excel 打开后全选复制，再点「粘贴文字」');
      return;
    }
    await _fromText(text);
  }

  Future<void> _paste() async {
    final controller = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('粘贴课表'),
        content: SizedBox(
          width: 520,
          child: TextField(
            key: const ValueKey('timetable-paste'),
            controller: controller,
            autofocus: true,
            minLines: 8,
            maxLines: 14,
            decoration: const InputDecoration(
                hintText: '从教务系统或 Excel 里全选复制，粘贴到这里；自己打字写也行，'
                    '例如：周一 1-2节 高等数学 教3-201 1-16周'),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消')),
          FilledButton(
              key: const ValueKey('timetable-paste-ok'),
              onPressed: () => Navigator.of(ctx).pop(controller.text),
              child: const Text('识别')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (text != null && text.trim().isNotEmpty) await _fromText(text);
  }

  Future<void> _fromText(String text) async {
    final local = TimetableImport.parseLocal(text);
    if (local != null) {
      await _confirm(local);
      return;
    }
    final short = text.length > 12000 ? text.substring(0, 12000) : text;
    await _askModel(
        ref.read(llmApiProvider),
        '语言模型',
        (api) => api.completeText(messages: [
              {'role': 'system', 'content': TimetableImport.system},
              {
                'role': 'user',
                'content': '下面是我的课程表。${TimetableImport.ask}\n\n$short'
              },
            ], maxTokens: 4000, temperature: 0, json: true));
  }

  Future<void> _askModel(DeepSeekApi? api, String role,
      Future<String> Function(DeepSeekApi api) ask) async {
    if (api == null) {
      _notice('还没有可用的$role，先在「设置 - 模型」里填好密钥');
      return;
    }
    setState(() => _reading = true);
    try {
      final courses = TimetableImport.fromModel(
          await ask(api).timeout(const Duration(seconds: 90)));
      if (!mounted) return;
      if (courses.isEmpty) {
        _notice('没认出课来。换一张清楚、完整的截图，或者用「粘贴文字」');
        return;
      }
      setState(() => _reading = false);
      await _confirm((courses: courses, firstMonday: null));
    } catch (error) {
      debugPrint('[Timetable] read failed: $error');
      _notice('没认成功，过一会儿再试');
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  static List<DropdownMenuItem<int>> get _weekItems => [
        for (var i = 1; i <= _maxWeek; i++)
          DropdownMenuItem(value: i, child: Text('第 $i 周'))
      ];

  /// 认出来的先给你看一遍，确认了才存。
  Future<void> _confirm(ImportedTimetable found) async {
    final table = _service.load();
    final now = DateTime.now();
    var week = (found.firstMonday == null
            ? table
            : table.copyWith(firstMonday: found.firstMonday))
        .weekOf(now);
    if (week != null && week > _maxWeek) week = null;
    // 日历文件里写着日期，不用问现在第几周
    final dated = found.firstMonday != null;
    final courses = [...found.courses]..sort((a, b) =>
        a.weekday != b.weekday
            ? a.weekday - b.weekday
            : (table.timeOf(a)?.$1 ?? 0) - (table.timeOf(b)?.$1 ?? 0));
    final untimed = courses.where((c) => table.timeOf(c) == null).length;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('认出 ${courses.length} 节课，核对一下'),
          content: SizedBox(
            width: 560,
            height: 420,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!dated) ...[
                DropdownButtonFormField<int>(
                  key: const ValueKey('timetable-import-week'),
                  value: week,
                  decoration: const InputDecoration(
                      labelText: '现在是第几周', helperText: '用来算单双周和哪几周有课'),
                  items: _weekItems,
                  onChanged: (value) => setLocal(() => week = value),
                ),
                const SizedBox(height: 12),
              ],
              if (untimed > 0) ...[
                Text('有 $untimed 节课的节次超出了作息表，存好后去「每节几点上课」里补上',
                    style: TextStyle(color: AppTheme.angry, fontSize: 13)),
                const SizedBox(height: 8),
              ],
              Expanded(
                child: ListView(children: [
                  for (final course in courses)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(course.name),
                      subtitle: Text(_describe(course, table)),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('不要')),
            if (!table.isEmpty)
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop('add'),
                  child: const Text('加到现有课表')),
            FilledButton(
                key: const ValueKey('timetable-import-ok'),
                onPressed: !dated && week == null
                    ? null
                    : () => Navigator.of(ctx).pop('replace'),
                child: Text(table.isEmpty ? '存下来' : '换掉现有课表')),
          ],
        ),
      ),
    );
    if (choice == null) return;
    // 日历文件的第一周是文件里最早那节课的那周，不一定是现有课表的第一周：加进来时对齐
    final own = choice == 'add' ? table.firstMonday : null;
    final offset = dated && own != null
        ? DateTime.utc(found.firstMonday!.year, found.firstMonday!.month,
                    found.firstMonday!.day)
                .difference(DateTime.utc(own.year, own.month, own.day))
                .inDays ~/
            7
        : 0;
    final fresh = [
      for (final c in courses)
        if (Timetable.shift(c, offset) case final moved?)
          moved.withId(_service.newId())
    ];
    await _save(table.copyWith(
      courses: choice == 'add' ? [...table.courses, ...fresh] : fresh,
      firstMonday: dated
          ? own ?? found.firstMonday
          : week == null
              ? null
              : Timetable.mondayFor(week!, now),
    ));
    _notice('课表已存好，她下一句话就知道了');
  }

  static String _describe(Course course, Timetable table,
      {bool weekday = true}) {
    final time = table.timeOf(course);
    return [
      if (weekday) TimetableService.weekdayText(course.weekday),
      if (course.from > 0) '第${course.from}-${course.to}节',
      time == null
          ? '时间没写'
          : '${Timetable.clock(time.$1)}-${Timetable.clock(time.$2)}',
      if (course.room.isNotEmpty) course.room,
      Timetable.weeksText(course.weeks),
    ].join(' · ');
  }

  // ---------------------------------------------------------------- 手动改

  Future<void> _editCourse([Course? course]) async {
    final table = _service.load();
    final name = TextEditingController(text: course?.name ?? '');
    final room = TextEditingController(text: course?.room ?? '');
    final time = course == null ? null : table.timeOf(course);
    final start = TextEditingController(
        text: time == null ? '' : Timetable.clock(time.$1));
    final end = TextEditingController(
        text: time == null ? '' : Timetable.clock(time.$2));
    final weeks = TextEditingController(
        text: course == null || course.weeks.isEmpty
            ? ''
            : Timetable.weeksText(course.weeks));
    var weekday = course?.weekday ?? DateTime.now().weekday;
    String? problem;
    Course? edited;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text(course == null ? '加一节课' : '修改这节课'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    key: const ValueKey('course-name'),
                    controller: name,
                    autofocus: course == null,
                    maxLength: 40,
                    decoration:
                        InputDecoration(labelText: '课程名', errorText: problem)),
                DropdownButtonFormField<int>(
                  value: weekday,
                  decoration: const InputDecoration(labelText: '星期几'),
                  items: [
                    for (var i = 1; i <= 7; i++)
                      DropdownMenuItem(
                          value: i, child: Text(TimetableService.weekdayText(i)))
                  ],
                  onChanged: (value) =>
                      setLocal(() => weekday = value ?? weekday),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(
                      child: TextField(
                          key: const ValueKey('course-start'),
                          controller: start,
                          decoration: const InputDecoration(
                              labelText: '几点上课', hintText: '08:00'))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: TextField(
                          key: const ValueKey('course-end'),
                          controller: end,
                          decoration: const InputDecoration(
                              labelText: '几点下课', hintText: '09:40'))),
                ]),
                const SizedBox(height: 12),
                TextField(
                    controller: room,
                    decoration: const InputDecoration(labelText: '教室（可以不填）')),
                const SizedBox(height: 12),
                TextField(
                    controller: weeks,
                    decoration: const InputDecoration(
                        labelText: '哪几周（不填就是每周）',
                        hintText: '例如 1-16、1-15单、2,4,6')),
              ]),
            ),
          ),
          actions: [
            if (course != null)
              TextButton(
                  onPressed: () => Navigator.of(ctx).pop('delete'),
                  style: TextButton.styleFrom(
                      foregroundColor: Theme.of(ctx).colorScheme.error),
                  child: const Text('删掉')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消')),
            FilledButton(
                key: const ValueKey('course-save'),
                onPressed: () {
                  final from = Timetable.minutesOf(start.text);
                  final to = Timetable.minutesOf(end.text);
                  final weekSet = Timetable.parseWeeks(weeks.text);
                  final wrong = name.text.trim().isEmpty
                      ? '写一下是什么课'
                      : from == null || to == null || to <= from
                          ? '上下课时间写成 08:00 这样'
                          : weeks.text.trim().isNotEmpty &&
                                  weekSet.isEmpty &&
                                  weeks.text.trim() != '每周'
                              ? '周数写成 1-16 这样'
                              : null;
                  if (wrong != null) {
                    setLocal(() => problem = wrong);
                    return;
                  }
                  // 时间没动过的，还按第几节算：以后改作息表也跟着变
                  final same = time != null && time.$1 == from && time.$2 == to;
                  edited = Course(
                    id: course?.id ?? _service.newId(),
                    name: name.text.trim(),
                    weekday: weekday,
                    from: same ? course!.from : 0,
                    to: same ? course!.to : 0,
                    start: same ? course!.start : from!,
                    end: same ? course!.end : to!,
                    weeks: weekSet,
                    room: room.text.trim(),
                    teacher: course?.teacher ?? '',
                  );
                  Navigator.of(ctx).pop('save');
                },
                child: const Text('保存')),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final c in [name, room, start, end, weeks]) {
        c.dispose();
      }
    });
    if (result == null) return;
    final next = edited;
    await _save(table.copyWith(courses: [
      for (final c in table.courses)
        if (c.id != course?.id) c else if (next != null) next,
      if (course == null && next != null) next,
    ]));
  }

  Future<void> _editSections() async {
    final table = _service.load();
    final controller = TextEditingController(
        text: [
      for (final (a, b) in table.sections)
        '${Timetable.clock(a)}-${Timetable.clock(b)}'
    ].join('\n'));
    var wrong = false;
    final result = await showDialog<List<(int, int)>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('每节几点上课'),
          content: SizedBox(
            width: 360,
            child: TextField(
              key: const ValueKey('timetable-sections'),
              controller: controller,
              minLines: 10,
              maxLines: 14,
              decoration: InputDecoration(
                  helperText: '一行一节，从第 1 节开始，写成 08:00-08:45',
                  errorText: wrong ? '有一行写得不对：要有上下课两个时间，并且按先后排' : null),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('取消')),
            FilledButton(
                onPressed: () {
                  final sections = Timetable.parseSections(controller.text);
                  if (sections == null) {
                    setLocal(() => wrong = true);
                  } else {
                    Navigator.of(ctx).pop(sections);
                  }
                },
                child: const Text('保存')),
          ],
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
    if (result != null) await _save(table.copyWith(sections: result));
  }

  Future<void> _clear() async {
    final ok = await confirmAction(context,
        title: '清空课表',
        message: '确定把课表里的课全部删掉吗？作业不受影响。',
        confirmLabel: '清空',
        danger: true);
    if (ok) await _save(_service.load().copyWith(courses: const []));
  }

  Future<void> _addHomework() async {
    final text = TextEditingController();
    final time = TextEditingController(text: '23:59');
    final now = DateTime.now();
    var day = DateTime(now.year, now.month, now.day + 1);
    String? problem;
    DateTime? due;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('加一项作业'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  key: const ValueKey('homework-text'),
                  controller: text,
                  autofocus: true,
                  maxLength: 60,
                  decoration: InputDecoration(
                      labelText: '哪门课的什么',
                      hintText: '例如：高数第五章习题',
                      errorText: problem)),
              Row(children: [
                Expanded(
                    child: OutlinedButton.icon(
                        icon: const Icon(Icons.event_outlined, size: 18),
                        label: Text('${day.month}月${day.day}日'
                            '（${TimetableService.weekdayText(day.weekday)}）'),
                        onPressed: () async {
                          final picked = await showDatePicker(
                              context: ctx,
                              initialDate: day,
                              firstDate: DateTime(now.year, now.month, now.day),
                              lastDate:
                                  DateTime(now.year + 1, now.month, now.day));
                          if (picked != null) setLocal(() => day = picked);
                        })),
                const SizedBox(width: 12),
                SizedBox(
                    width: 120,
                    child: TextField(
                        controller: time,
                        decoration:
                            const InputDecoration(labelText: '几点截止'))),
              ]),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('取消')),
            FilledButton(
                key: const ValueKey('homework-save'),
                onPressed: () {
                  final minutes = Timetable.minutesOf(time.text);
                  final at = minutes == null
                      ? null
                      : DateTime(day.year, day.month, day.day, minutes ~/ 60,
                          minutes % 60);
                  final wrong = text.text.trim().isEmpty
                      ? '写一下是什么作业'
                      : at == null
                          ? '时间写成 23:59 这样'
                          : !at.isAfter(DateTime.now())
                              ? '这个时间已经过了'
                              : null;
                  if (wrong != null) {
                    setLocal(() => problem = wrong);
                    return;
                  }
                  due = at;
                  Navigator.of(ctx).pop(true);
                },
                child: const Text('保存')),
          ],
        ),
      ),
    );
    final what = text.text.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      text.dispose();
      time.dispose();
    });
    if (ok != true || due == null) return;
    await _service.addHomework(what, due!);
    if (mounted) setState(() {});
  }

  // ---------------------------------------------------------------- 画面

  Widget _heading(String title, String subtitle, {List<Widget>? actions}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(subtitle,
                    style: TextStyle(
                        fontSize: 12.5, color: AppTheme.textSecondary)),
              ])),
          ...?actions,
        ]),
      );

  Widget _day(int weekday, Timetable table, DateTime now) {
    final colors = Theme.of(context).colorScheme;
    final today = weekday == now.weekday;
    final week = table.weekOf(now);
    final courses = table.courses.where((c) => c.weekday == weekday).toList()
      ..sort((a, b) =>
          (table.timeOf(a)?.$1 ?? 0).compareTo(table.timeOf(b)?.$1 ?? 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        margin: const EdgeInsets.all(3),
        padding: const EdgeInsets.symmetric(vertical: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: today ? colors.primary.withOpacity(.14) : null,
            borderRadius: BorderRadius.circular(8)),
        child: Text(TimetableService.weekdayText(weekday),
            style: TextStyle(
                fontWeight: FontWeight.w600,
                color: today ? colors.primary : AppTheme.textSecondary)),
      ),
      for (final course in courses)
        Builder(builder: (context) {
          // 这周不上的课淡一些
          final on = week == null ||
              course.weeks.isEmpty ||
              course.weeks.contains(week);
          final time = table.timeOf(course);
          return Padding(
            padding: const EdgeInsets.all(3),
            child: Material(
              color: colors.primary.withOpacity(on ? .1 : .03),
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: ValueKey('course-${course.id}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => _editCourse(course),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Opacity(
                    opacity: on ? 1 : .55,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(course.name,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(
                              [
                                time == null
                                    ? '第${course.from}-${course.to}节（时间没写）'
                                    : '${Timetable.clock(time.$1)}-${Timetable.clock(time.$2)}',
                                if (course.room.isNotEmpty) course.room,
                                Timetable.weeksText(course.weeks),
                                if (!on) '这周没有',
                              ].join('\n'),
                              style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.45,
                                  color: AppTheme.textSecondary)),
                        ]),
                  ),
                ),
              ),
            ),
          );
        }),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final table = _service.load();
    final homework = _service.homework();
    final now = DateTime.now();
    final week = table.weekOf(now);
    final canSave = ref.read(companionControllerProvider).bridge.isSupported;
    return Scaffold(
      appBar: AppBar(title: const Text('课表和作业'), centerTitle: false),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: ListView(padding: const EdgeInsets.all(24), children: [
            Text('只存在这台电脑上，每个角色都知道。上课前、截止前她会出声提醒；应用没开着时不会响。',
                style: TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 24),

            _heading('作业', '前一天晚上 8 点和截止前 2 小时各提醒一次；聊天里跟她说“高数作业周五交”也会记下',
                actions: [
                  FilledButton.tonalIcon(
                      key: const ValueKey('homework-add'),
                      onPressed: _addHomework,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('加一项')),
                ]),
            Card(
              child: homework.isEmpty
                  ? const ListTile(title: Text('没有要交的作业'))
                  : Column(children: [
                      for (final work in homework)
                        CheckboxListTile(
                          key: ValueKey('homework-${work.id}'),
                          controlAffinity: ListTileControlAffinity.leading,
                          value: work.done,
                          title: Text(work.text,
                              style: TextStyle(
                                  fontSize: 14.5,
                                  color:
                                      work.done ? AppTheme.textSecondary : null,
                                  decoration: work.done
                                      ? TextDecoration.lineThrough
                                      : null)),
                          subtitle: Text(work.done
                              ? '已交'
                              : '${TimetableService.dueText(work.due, now)}截止'
                                  ' · ${TimetableService.leftText(work.due, now)}'),
                          onChanged: (value) async {
                            await _service.setDone(work.id, value ?? false);
                            if (mounted) setState(() {});
                          },
                          secondary: IconButton(
                            tooltip: '删掉这项作业',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () async {
                              await _service.removeHomework(work.id);
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                    ]),
            ),
            const SizedBox(height: 24),

            _heading(
                '课表',
                week == null
                    ? '点一节课可以改'
                    : '现在是第 $week 周，颜色淡的这周没有；点一节课可以改'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.tonalIcon(
                  key: const ValueKey('timetable-image'),
                  onPressed: _reading || !canSave
                      ? null
                      : () => _fromImage(clipboard: false),
                  icon: const Icon(Icons.image_search_rounded, size: 18),
                  label: const Text('选截图识别')),
              FilledButton.tonalIcon(
                  onPressed: _reading || !canSave
                      ? null
                      : () => _fromImage(clipboard: true),
                  icon: const Icon(Icons.content_paste_rounded, size: 18),
                  label: const Text('识别剪贴板里的截图')),
              FilledButton.tonalIcon(
                  key: const ValueKey('timetable-text'),
                  onPressed: _reading ? null : _paste,
                  icon: const Icon(Icons.notes_rounded, size: 18),
                  label: const Text('粘贴文字')),
              FilledButton.tonalIcon(
                  onPressed: _reading || !canSave ? null : _fromFile,
                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                  label: const Text('选文件（.ics / .csv）')),
              OutlinedButton.icon(
                  key: const ValueKey('course-add'),
                  onPressed: () => _editCourse(),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('加一节课')),
              if (!table.isEmpty)
                TextButton(onPressed: _clear, child: const Text('清空课表')),
            ]),
            const SizedBox(height: 6),
            Text('截图、粘贴的文字会发给你在用的识图 / 语言模型来认；.ics 和带表头的 .csv 直接在本机读。',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
            const SizedBox(height: 12),
            if (_reading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text('正在认，课多的时候要半分钟左右…',
                  style:
                      TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
              const SizedBox(height: 12),
            ],
            Card(
              child: table.isEmpty
                  ? const ListTile(
                      title: Text('还没有课'),
                      subtitle: Text('从教务系统截一张完整的课表，点「选截图识别」最省事'))
                  : Padding(
                      padding: const EdgeInsets.all(8),
                      child: LayoutBuilder(builder: (context, box) {
                        // 窄窗口放不下七列：横着滚
                        final width = box.maxWidth < 700 ? 700.0 : box.maxWidth;
                        return SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: width,
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (var i = 1; i <= 7; i++)
                                    Expanded(child: _day(i, table, now)),
                                ]),
                          ),
                        );
                      }),
                    ),
            ),
            const SizedBox(height: 24),

            _heading('怎么算、怎么提醒', '改了马上生效'),
            Card(
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.date_range_rounded),
                  title: const Text('现在是第几周'),
                  subtitle: Text(week == null
                      ? '没填时每门课都当成这周有'
                      : '第一周从 ${table.firstMonday!.month}月${table.firstMonday!.day}日 开始'),
                  trailing: DropdownButton<int>(
                    key: const ValueKey('timetable-week'),
                    value: week != null && week <= _maxWeek ? week : null,
                    hint: const Text('没填'),
                    items: _weekItems,
                    onChanged: (value) {
                      if (value != null) {
                        _save(table.copyWith(
                            firstMonday: Timetable.mondayFor(value, now)));
                      }
                    },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.schedule_rounded),
                  title: const Text('每节几点上课'),
                  subtitle: Text('第 1 节 ${Timetable.clock(table.sections.first.$1)}'
                      '，一共 ${table.sections.length} 节；和你们学校不一样就改一下'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _editSections,
                ),
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: const Text('上课前提醒'),
                  trailing: DropdownButton<int>(
                    value: const [0, 10, 20, 30, 45].contains(table.remindMinutes)
                        ? table.remindMinutes
                        : 20,
                    items: [
                      for (final minutes in const [0, 10, 20, 30, 45])
                        DropdownMenuItem(
                            value: minutes,
                            child: Text(
                                minutes == 0 ? '不提醒' : '提前 $minutes 分钟'))
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        _save(table.copyWith(remindMinutes: value));
                      }
                    },
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.volume_off_outlined),
                  title: const Text('上课时她不主动说话'),
                  subtitle: const Text('你跟她说话她照常回；你自己设的到点提醒也照常响'),
                  value: table.quietInClass,
                  onChanged: (value) =>
                      _save(table.copyWith(quietInClass: value)),
                ),
              ]),
            ),
            const SizedBox(height: 24),
          ]),
        ),
      ),
    );
  }
}
