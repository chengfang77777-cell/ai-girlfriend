import 'world_context.dart';

/// 哪天放假、哪天调休上班。
///
/// 2026、2027 年照国务院办公厅的放假通知写；还没公布的年份只认法定节日当天，不猜调休。
/// 每年 11 月左右公布下一年的安排，照着 [_official] 的样子加一组就行。
class Holidays {
  Holidays._();

  /// 放假：第一天、最后一天（含）
  static const _official = <int, List<(String, String, String)>>{
    // 国办发明电〔2025〕7号
    2026: [
      ('元旦', '01-01', '01-03'),
      ('春节', '02-15', '02-23'),
      ('清明节', '04-04', '04-06'),
      ('劳动节', '05-01', '05-05'),
      ('端午节', '06-19', '06-21'),
      ('中秋节', '09-25', '09-27'),
      ('国庆节', '10-01', '10-07'),
    ],
    // 国办发明电〔2026〕10号
    2027: [
      ('元旦', '01-01', '01-03'),
      ('春节', '02-05', '02-13'),
      ('清明节', '04-03', '04-05'),
      ('劳动节', '05-01', '05-05'),
      ('端午节', '06-09', '06-09'),
      ('中秋节', '09-15', '09-15'),
      ('国庆节', '10-01', '10-07'),
    ],
  };

  /// 周末要上班的那几天
  static const _makeup = {
    '2026-01-04', '2026-02-14', '2026-02-28', '2026-05-09', '2026-09-20', //
    '2026-10-10',
    '2027-01-31', '2027-02-14', '2027-05-08', '2027-09-26', '2027-10-09',
  };

  static String _two(int v) => v.toString().padLeft(2, '0');
  static String _key(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
  static DateTime _next(DateTime d, [int days = 1]) =>
      DateTime(d.year, d.month, d.day + days);

  /// 这天放的是什么假；不放假返回 null（普通周末不算）。
  static String? of(DateTime day) {
    final official = _official[day.year];
    if (official != null) {
      final at = '${_two(day.month)}-${_two(day.day)}';
      for (final (name, from, to) in official) {
        if (at.compareTo(from) >= 0 && at.compareTo(to) <= 0) return name;
      }
      return null;
    }
    final month = day.month, date = day.day;
    if (month == 1 && date == 1) return '元旦';
    if (month == 5 && date <= 2) return '劳动节';
    if (month == 10 && date <= 3) return '国庆节';
    if (month == 4 && date == _qingming(day.year)) return '清明节';
    final today = WorldContext.festivalsOf(day);
    for (final name in const ['端午节', '中秋节']) {
      if (today.contains(name)) return name;
    }
    // 除夕到初三
    for (var back = -1; back <= 2; back++) {
      if (WorldContext.festivalsOf(_next(day, -back)).contains('春节')) {
        return '春节';
      }
    }
    return null;
  }

  /// 21 世纪清明是 4 月几号
  static int _qingming(int year) {
    final y = year % 100;
    return (y * 0.2422 + 4.81).floor() - y ~/ 4;
  }

  /// 周末，但是调休要上班。
  static bool isMakeupWorkday(DateTime day) => _makeup.contains(_key(day));

  /// 这天不用上班上课：放假，或者没被调休占掉的周末。
  static bool isRestDay(DateTime day) =>
      of(day) != null ||
      day.weekday >= DateTime.saturday && !isMakeupWorkday(day);

  /// 大学的寒暑假，各校不同，取个大概：春节前三周到元宵后，七月上旬到八月底。
  static String? schoolBreak(DateTime day) {
    if (day.month == 7 && day.day >= 8 || day.month == 8) return '暑假';
    if (day.month > 3) return null;
    for (var ahead = -15; ahead <= 21; ahead++) {
      if (WorldContext.festivalsOf(_next(day, ahead)).contains('春节')) {
        return '寒假';
      }
    }
    return null;
  }

  /// 这个假的第一天和最后一天；[day] 不在放假返回 null。
  static (DateTime, DateTime)? span(DateTime day) {
    final name = of(day);
    if (name == null) return null;
    var from = DateTime(day.year, day.month, day.day), to = from;
    while (of(_next(from, -1)) == name) {
      from = _next(from, -1);
    }
    while (of(_next(to)) == name) {
      to = _next(to);
    }
    return (from, to);
  }

  static String _date(DateTime d) => '${d.month}月${d.day}日';

  /// 写进“此刻的情况”的一句：今天放假、调休上班，或者明天开始放假。平常日子是空串。
  static String describe(DateTime now) {
    final name = of(now);
    if (name != null) {
      final (from, to) = span(now)!;
      if (from == to) return '今天是$name假期';
      final last = _key(to) == _key(now);
      return '今天是$name假期（${_date(from)}到${_date(to)}${last ? '，今天是最后一天' : ''}）';
    }
    if (isMakeupWorkday(now)) return '今天是周末，但调休要上班上课';
    final tomorrow = _next(now);
    final coming = of(tomorrow);
    if (coming == null) return '';
    final to = span(tomorrow)!.$2;
    return '明天开始放$coming假期'
        '${_key(to) == _key(tomorrow) ? '' : '，放到${_date(to)}'}';
  }
}
