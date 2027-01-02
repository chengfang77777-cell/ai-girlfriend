import '../../data/storage_service.dart';
import 'holidays.dart';

/// 一门课在一周里的一次。
///
/// 时间有两种写法：[from]～[to] 第几节（钟点按 [Timetable.sections] 查），
/// 或者直接写明 [start]～[end]（从零点起的分钟数）；两种都有时以钟点为准。
class Course {
  const Course({
    required this.id,
    required this.name,
    required this.weekday,
    this.from = 0,
    this.to = 0,
    this.start = -1,
    this.end = -1,
    this.weeks = const {},
    this.room = '',
    this.teacher = '',
  });

  final String id;
  final String name;

  /// 1 是周一，7 是周日
  final int weekday;

  /// 第几节到第几节，0 是没写
  final int from;
  final int to;
  final int start;
  final int end;

  /// 哪几周上；空的是每周都上
  final Set<int> weeks;
  final String room;
  final String teacher;

  bool get hasClock => start >= 0 && end > start;

  Course withId(String id) => Course(
      id: id,
      name: name,
      weekday: weekday,
      from: from,
      to: to,
      start: start,
      end: end,
      weeks: weeks,
      room: room,
      teacher: teacher);

  static Course? fromRaw(Object? raw) {
    if (raw is! Map) return null;
    int number(String key, int or) => raw[key] is int ? raw[key] as int : or;
    String text(String key) => raw[key] is String ? raw[key] as String : '';
    final weekday = number('weekday', 0);
    if (text('id').isEmpty || text('name').isEmpty) return null;
    if (weekday < 1 || weekday > 7) return null;
    final weeks = raw['weeks'];
    return Course(
      id: text('id'),
      name: text('name'),
      weekday: weekday,
      from: number('from', 0),
      to: number('to', 0),
      start: number('start', -1),
      end: number('end', -1),
      weeks: weeks is List ? weeks.whereType<int>().toSet() : const {},
      room: text('room'),
      teacher: text('teacher'),
    );
  }

  Map<String, Object> toMap() => {
        'id': id,
        'name': name,
        'weekday': weekday,
        'from': from,
        'to': to,
        'start': start,
        'end': end,
        'weeks': weeks.toList()..sort(),
        'room': room,
        'teacher': teacher,
      };
}

/// 某一天实际要上的一次课。
class ClassTime {
  const ClassTime(this.course, this.start, this.end);
  final Course course;
  final DateTime start;
  final DateTime end;
}

/// 要交的作业。
class Homework {
  const Homework({
    required this.id,
    required this.text,
    required this.dueMs,
    this.createdMs = 0,
    this.doneMs = 0,
  });

  final String id;

  /// 写清是哪门课的什么，例如“高数第五章习题”
  final String text;
  final int dueMs;
  final int createdMs;

  /// 交了的时间，0 是还没交
  final int doneMs;

  DateTime get due => DateTime.fromMillisecondsSinceEpoch(dueMs);
  bool get done => doneMs > 0;

  Homework copyWith({String? text, int? dueMs, int? doneMs}) => Homework(
      id: id,
      text: text ?? this.text,
      dueMs: dueMs ?? this.dueMs,
      createdMs: createdMs,
      doneMs: doneMs ?? this.doneMs);

  static Homework? fromRaw(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], text = raw['text'], due = raw['due'];
    if (id is! String || text is! String || due is! int) return null;
    return Homework(
      id: id,
      text: text,
      dueMs: due,
      createdMs: raw['created'] is int ? raw['created'] as int : 0,
      doneMs: raw['done'] is int ? raw['done'] as int : 0,
    );
  }

  Map<String, Object> toMap() => {
        'id': id,
        'text': text,
        'due': dueMs,
        'created': createdMs,
        'done': doneMs,
      };
}

/// 课表：课、第一周从哪天开始、每一节几点上下课。
class Timetable {
  const Timetable({
    this.courses = const [],
    this.firstMonday,
    this.sections = defaultSections,
    this.remindMinutes = 20,
    this.quietInClass = true,
  });

  final List<Course> courses;

  /// 第一周的星期一；没填时不管单双周，每门课都当成这周有
  final DateTime? firstMonday;

  /// 每一节的上下课时间（从零点起的分钟数）
  final List<(int, int)> sections;

  /// 上课前多少分钟提醒，0 是不提醒
  final int remindMinutes;

  /// 上课时她不主动出声
  final bool quietInClass;

  /// 没写周次的课，填了开学日时只算到这一周：不然放假了还天天提醒上课
  static const defaultWeeks = 20;

  /// 这一学期到第几周为止
  int get lastWeek => courses.fold(
      defaultWeeks,
      (last, course) => course.weeks.fold(last, (a, b) => a > b ? a : b));

  /// 多数学校是这个时间，页面上可以改成自己学校的
  static const defaultSections = [
    (480, 525), (535, 580), (600, 645), (655, 700), //
    (840, 885), (895, 940), (960, 1005), (1015, 1060),
    (1140, 1185), (1195, 1240), (1250, 1295), (1305, 1350),
  ];

  bool get isEmpty => courses.isEmpty;

  Timetable copyWith({
    List<Course>? courses,
    DateTime? firstMonday,
    List<(int, int)>? sections,
    int? remindMinutes,
    bool? quietInClass,
  }) =>
      Timetable(
        courses: courses ?? this.courses,
        firstMonday: firstMonday ?? this.firstMonday,
        sections: sections ?? this.sections,
        remindMinutes: remindMinutes ?? this.remindMinutes,
        quietInClass: quietInClass ?? this.quietInClass,
      );

  factory Timetable.fromRaw(Object? raw) {
    if (raw is! Map) return const Timetable();
    final courses = raw['courses'], sections = raw['sections'];
    final times = sections is List
        ? parseSections(sections.whereType<String>().join('\n'))
        : null;
    return Timetable(
      courses: [
        if (courses is List)
          for (final item in courses)
            if (Course.fromRaw(item) case final course?) course,
      ],
      firstMonday:
          raw['monday'] is String ? DateTime.tryParse(raw['monday']) : null,
      sections: times ?? defaultSections,
      remindMinutes: raw['remind'] is int ? raw['remind'] as int : 20,
      quietInClass: raw['quiet'] != false,
    );
  }

  Map<String, Object> toMap() => {
        'courses': [for (final course in courses) course.toMap()],
        'monday': firstMonday == null ? '' : dayKey(firstMonday!),
        'sections': [for (final (a, b) in sections) '${clock(a)}-${clock(b)}'],
        'remind': remindMinutes,
        'quiet': quietInClass,
      };

  static String _two(int v) => v.toString().padLeft(2, '0');
  static String clock(int minutes) =>
      '${_two(minutes ~/ 60)}:${_two(minutes % 60)}';
  static String dayKey(DateTime day) =>
      '${day.year}-${_two(day.month)}-${_two(day.day)}';

  /// “8:00” → 480；不是钟点返回 null。
  static int? minutesOf(String text) {
    final m = RegExp(r'^\s*(\d{1,2})\s*[:：]\s*(\d{2})\s*$').firstMatch(text);
    if (m == null) return null;
    final hour = int.parse(m.group(1)!), minute = int.parse(m.group(2)!);
    return hour > 23 || minute > 59 ? null : hour * 60 + minute;
  }

  /// 一行一节：`08:00-08:45`。有一行写得不对就返回 null。
  static List<(int, int)>? parseSections(String text) {
    final result = <(int, int)>[];
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty) continue;
      final times = RegExp(r'\d{1,2}\s*[:：]\s*\d{2}')
          .allMatches(line)
          .map((m) => minutesOf(m.group(0)!))
          .toList();
      if (times.length != 2 || times[0] == null || times[1] == null) return null;
      if (times[1]! <= times[0]!) return null;
      if (result.isNotEmpty && times[0]! < result.last.$2) return null;
      result.add((times[0]!, times[1]!));
    }
    return result.isEmpty ? null : result;
  }

  /// “1-16周(单),18” → {1,3,…,15,18}。看不懂的部分跳过。
  static Set<int> parseWeeks(String text) {
    final result = <int>{};
    // 数字之间的空格是分隔，别处的空格不算（“1 - 16周”“1-16周 单周”）
    final plain = text
        .replaceAllMapped(RegExp(r'(\d)\s+(?=\d)'), (m) => '${m.group(1)},')
        .replaceAll(RegExp(r'\s'), '');
    final ranges = RegExp(r'(\d{1,2})周?(?:[-~～—–至到]第?(\d{1,2}))?([^\d,，、;；/]*)')
        .allMatches(plain)
        .toList();
    // 只写了“单周”“双周”
    if (ranges.isEmpty && RegExp('[单双]').hasMatch(plain)) {
      return parseWeeks('1-$defaultWeeks${plain.contains('单') ? '单' : '双'}');
    }
    // “单周1-16”：写在最前面的管后面没写的
    final lead = ranges.isEmpty ? '' : plain.substring(0, ranges.first.start);
    for (final m in ranges) {
      final from = int.parse(m.group(1)!);
      final to = int.tryParse(m.group(2) ?? '') ?? from;
      final own = m.group(3)!;
      final mark = RegExp('[单双]').hasMatch(own) ? own : lead;
      final odd = mark.contains('单'), even = mark.contains('双');
      for (var week = from; week <= to && week <= 30; week++) {
        if (week < 1 || odd && week.isEven || even && week.isOdd) continue;
        result.add(week);
      }
    }
    return result;
  }

  /// {1,2,3,5} → “1-3、5周”；单双周写成“1-15周（单）”。
  static String weeksText(Set<int> weeks) {
    if (weeks.isEmpty) return '每周';
    final list = weeks.toList()..sort();
    if (list.length >= 3 &&
        [for (var i = 1; i < list.length; i++) list[i] - list[i - 1]]
            .every((gap) => gap == 2)) {
      return '${list.first}-${list.last}周（${list.first.isOdd ? '单' : '双'}）';
    }
    final parts = <String>[];
    for (var i = 0; i < list.length;) {
      var j = i;
      while (j + 1 < list.length && list[j + 1] == list[j] + 1) {
        j++;
      }
      parts.add(i == j ? '${list[i]}' : '${list[i]}-${list[j]}');
      i = j + 1;
    }
    return '${parts.join('、')}周';
  }

  /// 按日历算相差几天。
  static int _days(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  /// 这一天是第几周；没填第一周、或者还没开学时返回 null。
  int? weekOf(DateTime day) {
    final monday = firstMonday;
    if (monday == null) return null;
    final days = _days(monday, day);
    return days < 0 ? null : days ~/ 7 + 1;
  }

  /// 今天是第 [week] 周的话，第一周的星期一是哪天。
  static DateTime mondayFor(int week, DateTime today) => DateTime(
      today.year, today.month, today.day - (today.weekday - 1) - (week - 1) * 7);

  /// 整张表挪 [weeks] 周：两份课表的“第一周”不是同一天时，合到一起之前先对齐。
  /// 挪完一周都不剩的（全在第一周以前）返回 null。
  static Course? shift(Course course, int weeks) {
    if (weeks == 0 || course.weeks.isEmpty) return course;
    final moved = [
      for (final week in course.weeks)
        if (week + weeks >= 1) week + weeks
    ];
    return moved.isEmpty
        ? null
        : Course.fromRaw({...course.toMap(), 'weeks': moved});
  }

  /// 这门课几点到几点（从零点起的分钟数）；节次超出作息表时返回 null。
  (int, int)? timeOf(Course course) {
    if (course.hasClock) return (course.start, course.end);
    final to = course.to < course.from ? course.from : course.to;
    if (course.from < 1 || to > sections.length) return null;
    return (sections[course.from - 1].$1, sections[to - 1].$2);
  }

  /// 这一天的课，按时间先后；同一门课连着的几节合成一次。法定节假日没有课。
  List<ClassTime> on(DateTime day) {
    final week = weekOf(day);
    if (Holidays.of(day) != null) return const [];
    // 填了开学日、又还没开学：没有课
    if (firstMonday != null && (week == null || week > lastWeek)) return const [];
    DateTime at(int minutes) =>
        DateTime(day.year, day.month, day.day, minutes ~/ 60, minutes % 60);
    final list = [
      for (final course in courses)
        if (course.weekday == day.weekday &&
            (week == null ||
                course.weeks.isEmpty ||
                course.weeks.contains(week)))
          if (timeOf(course) case (final start, final end))
            ClassTime(course, at(start), at(end)),
    ]..sort((a, b) => a.start.compareTo(b.start));
    final result = <ClassTime>[];
    for (final next in list) {
      final last = result.lastOrNull;
      if (last != null &&
          last.course.name == next.course.name &&
          last.course.room == next.course.room &&
          next.start.difference(last.end) <= const Duration(minutes: 30)) {
        result.last = ClassTime(last.course, last.start,
            next.end.isAfter(last.end) ? next.end : last.end);
      } else {
        result.add(next);
      }
    }
    return result;
  }

  /// 正在上的课。
  ClassTime? current(DateTime now) => on(now)
      .where((c) => !now.isBefore(c.start) && now.isBefore(c.end))
      .firstOrNull;
}

/// 该提醒你的一件事：上课、交作业。
class TimetableNotice {
  const TimetableNotice(
      {required this.title,
      required this.subject,
      required this.reason,
      required this.plain});

  /// 一句话写明是什么事，记在日志里
  final String title;

  /// 她那句话里一定要说到的（课名、作业名）
  final String subject;

  /// 告诉她为什么开口
  final String reason;

  /// 模型没写出来时直接用的话
  final String plain;
}

/// 课表和作业。只存在本机，所有角色共用：谁在就由谁来提醒。
class TimetableService {
  TimetableService(this._storage, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final StorageService _storage;
  final DateTime Function() _clock;
  int _serial = 0;

  static const _key = 'companion_timetable_v1';
  static const _homeworkKey = 'companion_homework_v1';
  static const _firedKey = 'companion_timetable_fired_v1';

  /// 没说几点交的，算当天 23:59
  static const endOfDay = 23 * 60 + 59;

  /// 截止前这么久再提醒一次
  static const lastCall = Duration(hours: 2);

  /// 前一天这个钟点先提醒一次
  static const eveHour = 20;

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  static String weekdayText(int weekday) => '周${_weekdays[weekday - 1]}';

  String newId() => 'c${_clock().millisecondsSinceEpoch}_${_serial++}';

  Timetable load() => Timetable.fromRaw(_storage.getSetting<dynamic>(_key));

  Future<void> save(Timetable table) =>
      _storage.setSetting(_key, table.toMap());

  // ---------------------------------------------------------------- 作业

  /// 全部作业：没交的在前，快到期的在前。
  List<Homework> homework() {
    final raw = _storage.getSetting<dynamic>(_homeworkKey);
    return [
      if (raw is List)
        for (final item in raw)
          if (Homework.fromRaw(item) case final work?) work,
    ]..sort((a, b) => a.done != b.done
        ? (a.done ? 1 : -1)
        : a.done
            ? b.dueMs.compareTo(a.dueMs)
            : a.dueMs.compareTo(b.dueMs));
  }

  Future<void> _saveHomework(List<Homework> list) =>
      _storage.setSetting(_homeworkKey, [for (final w in list) w.toMap()]);

  /// 加一项作业。同一项已经有了就改它的截止时间。
  Future<Homework> addHomework(String text, DateTime due) async {
    final list = homework();
    final same = list.where((w) => !w.done && w.text == text).firstOrNull;
    final now = _clock().millisecondsSinceEpoch;
    final work = Homework(
        id: same?.id ?? 'h${now}_${_serial++}',
        text: text,
        dueMs: due.millisecondsSinceEpoch,
        // 改了截止时间也算刚说的：已经过去的提醒点不用马上补
        createdMs: now);
    // 交了的只留最近 30 项
    final done = list.where((w) => w.done).take(30);
    await _saveHomework(
        [...list.where((w) => !w.done && w.id != work.id), work, ...done]);
    if (same != null) await _forget(same.id);
    return work;
  }

  Future<void> removeHomework(String id) async =>
      _saveHomework(homework().where((w) => w.id != id).toList());

  Future<void> setDone(String id, bool done) async => _saveHomework([
        for (final w in homework())
          w.id == id
              ? w.copyWith(doneMs: done ? _clock().millisecondsSinceEpoch : 0)
              : w
      ]);

  /// 你说“高数作业交了”：把最像的那一项标成交了。对不上、或者好几项分不出是哪个时返回 null。
  Future<Homework?> finish(String text) async {
    final open = homework().where((w) => !w.done).toList();
    int score(Homework work) {
      final chars = text.runes.toSet();
      return work.text.runes.toSet().where(chars.contains).length;
    }

    // “作业”“报告”这些字谁都有，不能只靠它们对上
    final generic = '作业报告论文实验的了我'.runes.toSet();
    bool fits(Homework work) =>
        work.text == text ||
        work.text.runes
            .toSet()
            .difference(generic)
            .intersection(text.runes.toSet())
            .isNotEmpty;
    // 说清了是哪门课，就得对上一半以上的字：别把“英语作业”当成“大学物理报告”
    final said = text.runes.toSet().difference({...generic, ...'交写完做好已经都那个项份我了'.runes});
    final hits = open.where((work) =>
        fits(work) &&
        (said.isEmpty ||
            said.where(work.text.runes.toSet().contains).length * 2 >=
                said.length)).toList()
      ..sort((a, b) => score(b).compareTo(score(a)));
    final Homework found;
    if (hits.isEmpty) {
      if (open.length != 1 || said.isNotEmpty) return null;
      found = open.first;
    } else {
      if (hits.length > 1 && score(hits[0]) == score(hits[1])) return null;
      found = hits.first;
    }
    await setDone(found.id, true);
    return found;
  }

  // ---------------------------------------------------------------- 到点

  Map<String, int> _fired() {
    final raw = _storage.getSetting<dynamic>(_firedKey);
    return {
      if (raw is Map)
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is int)
            entry.key as String: entry.value as int
    };
  }

  Future<void> _mark(Iterable<String> keys, [Map<String, int>? fired]) {
    final now = _clock().millisecondsSinceEpoch;
    final all = (fired ?? _fired())
      ..removeWhere((_, at) => now - at > 40 * 86400000);
    for (final key in keys) {
      all[key] = now;
    }
    return _storage.setSetting(_firedKey, all);
  }

  /// 截止时间改了：前面提醒过的不算。
  Future<void> _forget(String id) async {
    final fired = _fired()..removeWhere((key, _) => key.startsWith('$id:'));
    await _storage.setSetting(_firedKey, fired);
  }

  /// 取出一件现在该提醒的事（同一件不会再取到）；没有返回 null。
  Future<TimetableNotice?> takeDue() async {
    final now = _clock();
    final table = load();
    final today = table.on(now);
    // 正在上课：别的都等下课再说
    if (table.quietInClass &&
        today.any((c) => !now.isBefore(c.start) && now.isBefore(c.end))) {
      return null;
    }
    final fired = _fired();
    if (table.remindMinutes > 0) {
      for (final next in today) {
        final left = next.start.difference(now);
        if (left <= Duration.zero ||
            left > Duration(minutes: table.remindMinutes)) {
          continue;
        }
        final key = 'class:${Timetable.dayKey(now)}'
            ':${next.start.hour * 60 + next.start.minute}:${next.course.name}';
        if (fired.containsKey(key)) continue;
        await _mark([key], fired);
        final minutes = (left.inSeconds / 60).ceil();
        final name = next.course.name, room = next.course.room;
        final clock = _clockOf(next.start);
        final place = room.isEmpty ? '' : '，在$room';
        return TimetableNotice(
          title: '$minutes 分钟后上课：$name${room.isEmpty ? '' : '（$room）'}',
          subject: name,
          reason: '我$minutes分钟后有课：$name，$clock开始$place。提醒我准备去上课：'
              '课名${room.isEmpty ? '' : '、教室'}和还有多久一定要说到，就一两句。',
          plain: '还有$minutes分钟上$name$place，该准备走了。',
        );
      }
    }
    for (final work in homework()) {
      if (work.done || !work.due.isAfter(now)) continue;
      final due = work.due;
      final points = [
        ('eve', DateTime(due.year, due.month, due.day - 1, eveHour)),
        ('last', due.subtract(lastCall)),
      ];
      // 记下的时候就已经过了的那几个点不用补
      final passed = [
        for (final (name, at) in points)
          if (!at.isAfter(now) && at.millisecondsSinceEpoch > work.createdMs)
            '${work.id}:$name'
      ];
      if (passed.isEmpty || fired.containsKey(passed.last)) continue;
      await _mark(passed, fired);
      final when = dueText(due, now);
      return TimetableNotice(
        title: '${work.text}：$when截止',
        subject: work.text,
        reason: '我有一项要交的：「${work.text}」，$when截止（${leftText(due, now)}）。'
            '提醒我一声，是什么、什么时候截止都要说到；我要是交了就跟你说一声。',
        plain: '${work.text}$when截止，${leftText(due, now)}，交了跟我说一声。',
      );
    }
    return null;
  }

  // ---------------------------------------------------------------- 写给她看

  static String _clockOf(DateTime t) =>
      Timetable.clock(t.hour * 60 + t.minute);

  static String leftText(DateTime due, DateTime now) {
    final left = due.difference(now);
    if (left.isNegative) return '已经过了';
    if (left.inHours >= 48) return '还有${left.inDays}天';
    if (left.inHours >= 1) return '还有${left.inHours}小时';
    return '还有${left.inMinutes}分钟';
  }

  /// “今天 23:59”“明天 12:00”“1月3日（周日）23:59”。
  static String dueText(DateTime due, DateTime now) {
    final days = Timetable._days(now, due);
    final day = switch (days) {
      -1 => '昨天',
      0 => '今天',
      1 => '明天',
      2 => '后天',
      _ => '${due.month}月${due.day}日（${weekdayText(due.weekday)}）',
    };
    return '$day ${_clockOf(due)}';
  }

  static final _aboutClass = RegExp(r'课|周[一二三四五六日天末]|星期|礼拜|这周|本周|下周|后天|放假|有空|没空');

  /// “我的课表和作业”这一段提示词；都没填时返回空串。
  /// 平时只写今天和明天；你这句话（[query]）问到别的日子时把整周写上。
  String render(DateTime now, {String query = ''}) {
    final table = load();
    final lines = <String>[];
    if (!table.isEmpty) {
      final week = table.weekOf(now);
      String line(ClassTime c, {bool status = false}) {
        final state = !status
            ? ''
            : now.isBefore(c.start)
                ? ''
                : now.isBefore(c.end)
                    ? '（正在上）'
                    : now.difference(c.end) < const Duration(minutes: 30)
                        ? '（刚下课）'
                        : '（上完了）';
        return '${_clockOf(c.start)}-${_clockOf(c.end)} ${c.course.name}'
            '${c.course.room.isEmpty ? '' : '@${c.course.room}'}$state';
      }

      String day(DateTime d, {bool status = false}) {
        final holiday = Holidays.of(d);
        if (holiday != null) return '$holiday放假，没课';
        final list = table.on(d);
        return [
          list.isEmpty
              ? '没课'
              : list.map((c) => line(c, status: status)).join('；'),
          // 补哪天的课各个学校不一样
          if (Holidays.isMakeupWorkday(d)) '（调休上班，可能要补课，以学校通知为准）',
        ].join();
      }

      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      if (week != null) lines.add('这周是第$week周。');
      lines
        ..add('今天的课：${day(now, status: true)}')
        ..add('明天的课：${day(tomorrow)}');
      if (_aboutClass.hasMatch(query)) {
        final next = RegExp(r'下个?(周|星期|礼拜)').hasMatch(query);
        final monday = DateTime(now.year, now.month,
            now.day - (now.weekday - 1) + (next ? 7 : 0));
        lines.add('${next ? '下周' : '这周'}整周：');
        for (var i = 0; i < 7; i++) {
          final d = DateTime(monday.year, monday.month, monday.day + i);
          lines.add('- ${weekdayText(i + 1)}（${d.month}月${d.day}日）：${day(d)}');
        }
      }
    }
    final open = [
      for (final work in homework())
        if (!work.done && now.difference(work.due) < const Duration(days: 3))
          work
    ];
    if (open.isNotEmpty) {
      lines.add('要交的作业：');
      for (final work in open.take(8)) {
        final late = !work.due.isAfter(now);
        lines.add('- ${work.text}：${dueText(work.due, now)}截止'
            '${late ? '（已经过了，还没听我说交没交）' : '（${leftText(work.due, now)}）'}');
      }
    }
    if (lines.isEmpty) return '';
    return '=== 我的课表和作业 ===\n${lines.join('\n')}\n'
        '我问起课和作业就照这个说，别编；上课前、截止前会自动提醒，平时不用主动念。';
  }
}
