import 'dart:convert';

import 'timetable_service.dart';

/// 从别处导入的课表：认出来的课，和（日历文件里才有的）第一周星期一。
typedef ImportedTimetable = ({List<Course> courses, DateTime? firstMonday});

/// 把日历文件、CSV、截图或粘贴的文字变成课表。
///
/// 日历文件（.ics，课程表应用多半能导出）和有表头的 CSV 在本机直接读；
/// 截图和随便粘贴的文字交给模型认，认完先给你看一遍再存。
class TimetableImport {
  TimetableImport._();

  static const system = '你负责把课程表抄成 JSON。照着原文抄，看不清的留空，不要编。只输出 JSON。';

  /// 让模型认课表时的要求（截图、文字共用）。
  static const ask = '把里面的每一节课都列出来，只输出 JSON：\n'
      '{"courses":[{"name":"课程名","weekday":1,"from":1,"to":2,"start":"","end":"",'
      '"weeks":"1-16周","room":"教室","teacher":"老师"}]}\n'
      '- weekday：星期一是 1，星期日是 7，按它在哪一列（或哪一行）定，列要对准表头。\n'
      '- from、to：第几节到第几节的数字；一格跨几节就写几节。没写节次就填 0。\n'
      '- start、end：图里或文字里明确写了这节课的钟点才填，例如 "08:00"；没写就留空，不要自己推算。\n'
      '- weeks：照抄周次，例如 "1-8周,10-16周"、"1-15周(单)"；没写就留空。\n'
      '- 同一格里有几门课（不同周次）就分成几条；同一门课一周上几次也分成几条。\n'
      '- 课程名不要带课程代码、学分、班级。不是课程表就输出 {"courses":[]}。';

  static final _ics = RegExp(r'BEGIN:VCALENDAR', caseSensitive: false);

  /// 能在本机直接读的就读；读不了返回 null，由调用方去问模型。
  static ImportedTimetable? parseLocal(String text) {
    if (_ics.hasMatch(text)) return fromIcs(text);
    final courses = _fromCsv(text);
    return courses == null ? null : (courses: courses, firstMonday: null);
  }

  // ---------------------------------------------------------------- CSV

  static List<String> _cells(String line) {
    if (line.contains('\t')) {
      return [for (final cell in line.split('\t')) cell.trim()];
    }
    final cells = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (c == '"') {
        if (quoted && i + 1 < line.length && line[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == ',' && !quoted) {
        cells.add(cell.toString().trim());
        cell.clear();
      } else {
        cell.write(c);
      }
    }
    cells.add(cell.toString().trim());
    return cells;
  }

  /// 一行一节课、第一行是表头的表格。认不出必要的几列时返回 null。
  static List<Course>? _fromCsv(String text) {
    final lines = const LineSplitter()
        .convert(text.replaceFirst('\uFEFF', ''))
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) return null;
    final head = _cells(lines.first);
    int find(RegExp pattern) => head.indexWhere(pattern.hasMatch);
    final name = find(RegExp('课程|课名')), day = find(RegExp('星期|周几'));
    final from = find(RegExp('开始')), to = find(RegExp('结束'));
    if (name < 0 || day < 0 || from < 0 || to < 0) return null;
    final weeks = find(RegExp('周数|周次')), room = find(RegExp('地点|教室'));
    final teacher = find(RegExp('老师|教师'));
    final result = <Course>[];
    for (final line in lines.skip(1)) {
      final cells = _cells(line);
      String at(int i) => i >= 0 && i < cells.length ? cells[i] : '';
      final course = _course({
        'name': at(name),
        'weekday': at(day),
        'from': at(from),
        'to': at(to),
        'start': at(from),
        'end': at(to),
        'weeks': at(weeks),
        'room': at(room),
        'teacher': at(teacher),
      }, result.length);
      if (course != null) result.add(course);
    }
    return result.isEmpty ? null : result;
  }

  // ---------------------------------------------------------------- 模型

  /// 读模型写的 JSON；写到一半断了的，前面完整的几条照样要。
  static List<Course> fromModel(String raw) {
    final list = <Course>[];
    final start = raw.indexOf('[');
    if (start < 0) return list;
    // 每门课都是一层花括号，逐个取出来：整段 JSON 坏了也不影响别的课
    for (final m
        in RegExp(r'\{[^{}]*\}').allMatches(raw.substring(start))) {
      try {
        final item = jsonDecode(m.group(0)!);
        final course = item is Map ? _course(item, list.length) : null;
        if (course != null) list.add(course);
      } catch (_) {/* 这一条写坏了，跳过 */}
    }
    return _dedupe(list);
  }

  static int _weekday(Object? value) {
    if (value is num) return value.toInt();
    final text = '$value'.trim();
    final m = RegExp(r'[一二三四五六日天1-7]').allMatches(text).lastOrNull;
    if (m == null) return 0;
    final at = '一二三四五六日'.indexOf(m.group(0)!);
    return at >= 0 ? at + 1 : (m.group(0) == '天' ? 7 : int.parse(m.group(0)!));
  }

  static int _int(Object? value) => value is num
      ? value.toInt()
      : int.tryParse('$value'.replaceAll(RegExp(r'[第节\s]'), '')) ?? 0;

  static Course? _course(Map<dynamic, dynamic> raw, int index) {
    String text(String key) =>
        '${raw[key] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
    final name = text('name');
    final weekday = _weekday(raw['weekday']);
    if (name.isEmpty || weekday < 1 || weekday > 7) return null;
    final from = _int(raw['from']);
    final to = _int(raw['to']);
    final start = Timetable.minutesOf(text('start')) ?? -1;
    final end = Timetable.minutesOf(text('end')) ?? -1;
    final clock = start >= 0 && end > start;
    if (!clock && (from < 1 || from > 20)) return null;
    return Course(
      id: 'new$index',
      name: name.length > 40 ? name.substring(0, 40) : name,
      weekday: weekday,
      from: from < 1 ? 0 : from,
      to: to < from ? from : to,
      start: clock ? start : -1,
      end: clock ? end : -1,
      weeks: Timetable.parseWeeks(text('weeks')),
      room: text('room'),
      teacher: text('teacher'),
    );
  }

  static List<Course> _dedupe(List<Course> list) {
    final seen = <String>{};
    return [
      for (final c in list)
        if (seen.add('${c.name}|${c.weekday}|${c.from}|${c.to}|${c.start}'
            '|${c.end}|${c.room}|${(c.weeks.toList()..sort()).join(',')}'))
          c
    ];
  }

  // ---------------------------------------------------------------- 日历文件

  static DateTime? _icsTime(String? value) {
    final m = RegExp(r'(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?')
        .firstMatch(value ?? '');
    if (m == null) return null;
    int n(int i) => int.parse(m.group(i) ?? '0');
    return m.group(7) != null
        ? DateTime.utc(n(1), n(2), n(3), n(4), n(5)).toLocal()
        : DateTime(n(1), n(2), n(3), n(4), n(5));
  }

  static String _icsText(String? value) => (value ?? '')
      .replaceAll(RegExp(r'\\[nN]'), ' ')
      .replaceAllMapped(RegExp(r'\\(.)'), (m) => m.group(1)!)
      .trim();

  static ImportedTimetable? fromIcs(String text) {
    // 长行会折到下一行，行首多一个空格
    final lines = text.replaceAll(RegExp(r'\r?\n[ \t]'), '').split(RegExp(r'\r?\n'));
    final events = <({String name, String room, DateTime start, DateTime end, List<DateTime> days})>[];
    Map<String, String>? event;
    var nested = 0;
    for (final line in lines) {
      if (line.startsWith('BEGIN:VEVENT')) {
        event = {};
        nested = 0;
        continue;
      }
      if (event == null) continue;
      if (line.startsWith('BEGIN:')) nested++;
      if (line.startsWith('END:VEVENT')) {
        final start = _icsTime(event['DTSTART']), end = _icsTime(event['DTEND']);
        final name = _icsText(event['SUMMARY']);
        if (start != null && end != null && end.isAfter(start) && name.isNotEmpty) {
          events.add((
            name: name,
            room: _icsText(event['LOCATION']),
            start: start,
            end: end,
            days: _repeats(start, event['RRULE'], event['EXDATE'])
          ));
        }
        event = null;
        continue;
      }
      if (line.startsWith('END:')) {
        nested--;
        continue;
      }
      // 提醒（VALARM）里也有同名的字段，不要
      if (nested > 0) continue;
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final key = line.substring(0, colon).split(';').first.toUpperCase();
      final value = line.substring(colon + 1);
      event[key] = key == 'EXDATE' && event[key] != null
          ? '${event[key]},$value'
          : value;
    }
    if (events.isEmpty) return null;
    final first = events
        .expand((e) => e.days)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final monday =
        DateTime(first.year, first.month, first.day - (first.weekday - 1));
    final table = Timetable(firstMonday: monday);
    final groups = <String, ({Course course, Set<int> weeks})>{};
    for (final e in events) {
      for (final day in e.days) {
        final week = table.weekOf(day);
        // 超过三十周的不是课表（每年重复的生日这类）
        if (week == null || week > 30) continue;
        final start = e.start.hour * 60 + e.start.minute;
        final end = start + e.end.difference(e.start).inMinutes;
        if (end >= 24 * 60) continue;
        groups
            .putIfAbsent(
                '${e.name}|${e.room}|${day.weekday}|$start|$end',
                () => (
                      course: Course(
                          id: 'new${groups.length}',
                          name: e.name,
                          weekday: day.weekday,
                          start: start,
                          end: end,
                          room: e.room),
                      weeks: <int>{}
                    ))
            .weeks
            .add(week);
      }
    }
    if (groups.isEmpty) return null;
    return (
      courses: [
        for (final g in groups.values)
          Course(
              id: g.course.id,
              name: g.course.name,
              weekday: g.course.weekday,
              start: g.course.start,
              end: g.course.end,
              room: g.course.room,
              weeks: g.weeks)
      ],
      firstMonday: monday
    );
  }

  static List<DateTime> _repeats(DateTime start, String? rule, String? except) {
    if (rule == null || !rule.toUpperCase().contains('FREQ=WEEKLY')) {
      return [start];
    }
    String? part(String key) =>
        RegExp('$key=([^;]+)', caseSensitive: false).firstMatch(rule)?.group(1);
    final step = int.tryParse(part('INTERVAL') ?? '') ?? 1;
    final count = int.tryParse(part('COUNT') ?? '');
    final until = _icsTime(part('UNTIL'));
    // 没写到哪天为止的，按一学期二十周算
    final last = until ??
        DateTime(start.year, start.month, start.day + 7 * 20 - 1, 23, 59);
    const names = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    final days = {
      for (final name in (part('BYDAY') ?? '').split(','))
        if (names.contains(name.trim().toUpperCase()))
          names.indexOf(name.trim().toUpperCase()) + 1
    };
    if (days.isEmpty) days.add(start.weekday);
    final skipped = {
      for (final value in (except ?? '').split(','))
        if (_icsTime(value) case final day?) Timetable.dayKey(day)
    };
    final result = <DateTime>[];
    var n = 0;
    for (var week = 0; week < 60; week += step < 1 ? 1 : step) {
      for (final weekday in days.toList()..sort()) {
        final day = DateTime(start.year, start.month,
            start.day - start.weekday + weekday + week * 7, start.hour, start.minute);
        if (day.isBefore(start)) continue;
        // UNTIL 只写日期时，那一天本身也算
        if (day.isAfter(last) && Timetable.dayKey(day) != Timetable.dayKey(last)) {
          return result;
        }
        if (count != null && n >= count) return result;
        n++;
        if (!skipped.contains(Timetable.dayKey(day))) result.add(day);
      }
    }
    return result;
  }
}
