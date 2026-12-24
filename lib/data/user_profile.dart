import 'storage_service.dart';

/// 你告诉她的关于你自己的事：名字、她怎么叫你、生日、在一起的日子。
///
/// 只存在本机的设置里；每次聊天时写进“此刻的情况”，她才叫得出你的名字、
/// 知道今天是不是你的生日、你们在一起多久了。全都没填时什么也不写。
class UserProfile {
  const UserProfile({
    this.name = '',
    this.nickname = '',
    this.birthdayMonth = 0,
    this.birthdayDay = 0,
    this.anniversary,
  });

  /// 你的名字
  final String name;

  /// 希望她怎么叫你；不填就按她人设里的习惯来
  final String nickname;

  /// 生日只记月和日，0 表示没填
  final int birthdayMonth;
  final int birthdayDay;

  /// 你们在一起的那一天
  final DateTime? anniversary;

  static const nameKey = 'user_profile_name';
  static const nicknameKey = 'user_profile_nickname';
  static const birthdayKey = 'user_profile_birthday';
  static const anniversaryKey = 'user_profile_anniversary';

  /// 名字和称呼最多留这么多字，免得一大段话被塞进提示词
  static const maxNameLength = 16;

  bool get hasBirthday =>
      birthdayMonth >= 1 &&
      birthdayMonth <= 12 &&
      birthdayDay >= 1 &&
      birthdayDay <= daysInMonth(birthdayMonth);

  bool get isEmpty =>
      name.isEmpty && nickname.isEmpty && !hasBirthday && anniversary == null;

  /// 这个月最多有几天（2 月按 29 天算，生日可以是 2 月 29 日）。
  static int daysInMonth(int month) => switch (month) {
        2 => 29,
        4 || 6 || 9 || 11 => 30,
        _ => 31,
      };

  static String _clean(String value) {
    final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.length > maxNameLength ? text.substring(0, maxNameLength) : text;
  }

  factory UserProfile.load(StorageService storage) {
    String text(String key) {
      final value = storage.getSetting<dynamic>(key);
      return value is String ? _clean(value) : '';
    }

    var month = 0, day = 0;
    final birthday =
        RegExp(r'^(\d{1,2})-(\d{1,2})$').firstMatch(text(birthdayKey));
    if (birthday != null) {
      month = int.parse(birthday.group(1)!);
      day = int.parse(birthday.group(2)!);
    }
    final rawAnniversary = storage.getSetting<dynamic>(anniversaryKey);
    final profile = UserProfile(
      name: text(nameKey),
      nickname: text(nicknameKey),
      birthdayMonth: month,
      birthdayDay: day,
      anniversary:
          rawAnniversary is String ? DateTime.tryParse(rawAnniversary) : null,
    );
    return profile.hasBirthday
        ? profile
        : UserProfile(
            name: profile.name,
            nickname: profile.nickname,
            anniversary: profile.anniversary);
  }

  Future<void> save(StorageService storage) async {
    await storage.setSetting(nameKey, _clean(name));
    await storage.setSetting(nicknameKey, _clean(nickname));
    await storage.setSetting(
        birthdayKey, hasBirthday ? '$birthdayMonth-$birthdayDay' : '');
    final day = anniversary;
    await storage.setSetting(
        anniversaryKey,
        day == null
            ? ''
            : '${day.year.toString().padLeft(4, '0')}-'
                '${day.month.toString().padLeft(2, '0')}-'
                '${day.day.toString().padLeft(2, '0')}');
  }

  UserProfile copyWith({
    String? name,
    String? nickname,
    int? birthdayMonth,
    int? birthdayDay,
    DateTime? anniversary,
    bool clearAnniversary = false,
  }) =>
      UserProfile(
        name: name ?? this.name,
        nickname: nickname ?? this.nickname,
        birthdayMonth: birthdayMonth ?? this.birthdayMonth,
        birthdayDay: birthdayDay ?? this.birthdayDay,
        anniversary: clearAnniversary ? null : anniversary ?? this.anniversary,
      );

  static bool _isLeap(int year) =>
      year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

  /// 今年（或明年）的生日是哪一天；2 月 29 日在平年按 2 月 28 日过。
  DateTime _birthdayIn(int year) => DateTime(
      year,
      birthdayMonth,
      birthdayMonth == 2 && birthdayDay == 29 && !_isLeap(year)
          ? 28
          : birthdayDay);

  /// 离下一次生日还有几天；今天就是生日时为 0。没填生日时返回 null。
  int? daysToBirthday(DateTime now) {
    if (!hasBirthday) return null;
    final today = DateTime(now.year, now.month, now.day);
    var next = _birthdayIn(today.year);
    if (next.isBefore(today)) next = _birthdayIn(today.year + 1);
    return _daysBetween(today, next);
  }

  /// 在一起的第几天（当天算第 1 天）；没填、或者填的是将来的日子时返回 null。
  int? daysTogether(DateTime now) {
    final start = anniversary;
    if (start == null) return null;
    final days = _daysBetween(DateTime(start.year, start.month, start.day),
        DateTime(now.year, now.month, now.day));
    return days < 0 ? null : days + 1;
  }

  /// 按日历算相差几天（不受夏令时那一小时的影响）。
  static int _daysBetween(DateTime from, DateTime to) =>
      DateTime.utc(to.year, to.month, to.day)
          .difference(DateTime.utc(from.year, from.month, from.day))
          .inDays;

  static const _callSparingly = '多数时候不用叫，直接说话；别拿称呼当每句话的开头。';

  /// 写进“此刻的情况”的几句话；什么都没填时返回空串。
  String describe(DateTime now) {
    if (isEmpty) return '';
    final lines = <String>[];
    if (name.isNotEmpty && nickname.isNotEmpty) {
      lines.add('我叫$name，你平时叫我「$nickname」。$_callSparingly');
    } else if (name.isNotEmpty) {
      lines.add('我叫$name。怎么叫我按你自己的人设来，始终用同一个叫法；'
          '人设里没有专门的叫法，才叫我的名字。$_callSparingly');
    } else if (nickname.isNotEmpty) {
      lines.add('你平时叫我「$nickname」。$_callSparingly');
    }

    final toBirthday = daysToBirthday(now);
    if (toBirthday != null) {
      final date = '$birthdayMonth月$birthdayDay日';
      lines.add(switch (toBirthday) {
        0 => '今天（$date）是我的生日。',
        1 => '明天（$date）是我的生日。',
        <= 7 => '我的生日是$date，还有$toBirthday天。',
        _ => '我的生日是$date。',
      });
    }

    final start = anniversary;
    final together = daysTogether(now);
    if (start != null && together != null) {
      final years = now.year - start.year;
      final sameDay = now.month == start.month && now.day == start.day;
      lines.add('我们是${start.year}年${start.month}月${start.day}日在一起的，'
          '今天是第$together天'
          '${sameDay && years >= 1 ? '，正好是$years周年纪念日' : ''}。');
    }
    return '关于我：${lines.join()}';
  }
}
