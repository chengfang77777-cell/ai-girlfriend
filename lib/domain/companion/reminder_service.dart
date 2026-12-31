import '../../data/storage_service.dart';

/// 多久重复一次。
enum ReminderRepeat {
  none(''),
  daily('每天'),
  weekdays('工作日'),
  weekly('每周');

  const ReminderRepeat(this.label);
  final String label;

  static ReminderRepeat of(Object? name) =>
      values.where((r) => r.name == name).firstOrNull ?? none;
}

/// 你让她到点叫你的一件事。倒计时也是它，只是没有写明几点。
class Reminder {
  const Reminder({
    required this.id,
    required this.text,
    required this.dueMs,
    this.createdMs = 0,
    this.repeat = ReminderRepeat.none,
    this.minutes = 0,
  });

  final String id;

  /// 要做的事，例如“吃药”
  final String text;
  final int dueMs;
  final int createdMs;
  final ReminderRepeat repeat;

  /// 倒计时的分钟数；按钟点提醒的是 0
  final int minutes;

  DateTime get due => DateTime.fromMillisecondsSinceEpoch(dueMs);

  static Reminder? fromRaw(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], text = raw['text'], due = raw['due'];
    if (id is! String || text is! String || due is! int) return null;
    return Reminder(
      id: id,
      text: text,
      dueMs: due,
      createdMs: raw['created'] is int ? raw['created'] as int : 0,
      repeat: ReminderRepeat.of(raw['repeat']),
      minutes: raw['minutes'] is int ? raw['minutes'] as int : 0,
    );
  }

  Map<String, Object> toMap() => {
        'id': id,
        'text': text,
        'due': dueMs,
        'created': createdMs,
        'repeat': repeat.name,
        'minutes': minutes,
      };

  Reminder at(DateTime due) => Reminder(
      id: id,
      text: text,
      dueMs: due.millisecondsSinceEpoch,
      createdMs: createdMs,
      repeat: repeat,
      minutes: minutes);
}

/// 到点提醒：存在设置库里，关掉应用再打开也还在。
///
/// 不分角色：你跟谁说的都算，到点时谁在就由谁来叫你。
class ReminderService {
  ReminderService(this._storage, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final StorageService _storage;
  final DateTime Function() _clock;
  int _serial = 0;

  static const _key = 'companion_reminders_v1';
  static const maxReminders = 50;

  /// 晚了这么久以上，就要说明一句“那会儿应用没开着”
  static const lateAfter = Duration(minutes: 3);

  /// 重复的提醒错过这么久就不补了，等下一次
  static const repeatGrace = Duration(hours: 2);

  /// 全部提醒，快到的在前。
  List<Reminder> all() {
    final raw = _storage.getSetting<dynamic>(_key);
    return [
      if (raw is List)
        for (final item in raw)
          if (Reminder.fromRaw(item) case final reminder?) reminder,
    ]..sort((a, b) => a.dueMs.compareTo(b.dueMs));
  }

  Future<void> _save(List<Reminder> list) =>
      _storage.setSetting(_key, [for (final r in list) r.toMap()]);

  /// 加一条。同一时刻的同一件事不重复加。
  Future<Reminder> add(String text, DateTime due,
      {ReminderRepeat repeat = ReminderRepeat.none, int minutes = 0}) async {
    final list = all();
    final same = list
        .where((r) =>
            r.text == text &&
            r.due.difference(due).abs() < const Duration(minutes: 1))
        .firstOrNull;
    if (same != null) return same;
    final now = _clock().millisecondsSinceEpoch;
    final reminder = Reminder(
      id: 'r${now}_${_serial++}',
      text: text,
      dueMs: due.millisecondsSinceEpoch,
      createdMs: now,
      repeat: repeat,
      minutes: minutes,
    );
    // 太多时挤掉最晚才到的那条，马上要响的不能丢
    final kept =
        list.length >= maxReminders ? list.sublist(0, maxReminders - 1) : list;
    await _save([...kept, reminder]);
    return reminder;
  }

  Future<void> remove(String id) async =>
      _save(all().where((r) => r.id != id).toList());

  /// 取消提到 [query] 的提醒；`all` 是全部。返回取消掉的。
  Future<List<Reminder>> cancel(String query) async {
    final list = all();
    final words = query.trim();
    final gone = words == 'all'
        ? list
        : list
            .where((r) => r.text.contains(words) || words.contains(r.text))
            .toList();
    if (gone.isNotEmpty) {
      await _save(list.where((r) => !gone.contains(r)).toList());
    }
    return gone;
  }

  /// 取出一条已经到点的（同时从表里拿掉；重复的改成下一次）。没有返回 null。
  /// 先拿掉再去叫你：叫到一半应用关了也不会每次打开都响一遍。
  Future<Reminder?> takeDue() async {
    final now = _clock();
    final list = all();
    Reminder? due;
    final next = <Reminder>[];
    for (final reminder in list) {
      if (reminder.due.isAfter(now)) {
        next.add(reminder);
        continue;
      }
      if (reminder.repeat == ReminderRepeat.none) {
        if (due == null) {
          due = reminder;
        } else {
          next.add(reminder);
        }
        continue;
      }
      final missed = now.difference(reminder.due) > repeatGrace;
      if (!missed && due != null) {
        next.add(reminder);
        continue;
      }
      if (!missed) due = reminder;
      next.add(reminder.at(nextTime(reminder.due, reminder.repeat, now)));
    }
    if (due == null && next.length == list.length) {
      final moved = [for (var i = 0; i < list.length; i++) i]
          .any((i) => list[i].dueMs != next[i].dueMs);
      if (!moved) return null;
    }
    await _save(next);
    return due;
  }

  /// 重复的提醒在 [now] 之后的下一次。
  static DateTime nextTime(
      DateTime due, ReminderRepeat repeat, DateTime now) {
    var day = due;
    final step = repeat == ReminderRepeat.weekly ? 7 : 1;
    do {
      day = DateTime(day.year, day.month, day.day + step, day.hour, day.minute);
    } while (!day.isAfter(now) ||
        (repeat == ReminderRepeat.weekdays && day.weekday > DateTime.friday));
    return day;
  }

  /// 按日期和钟点算出提醒时间；已经过去、或者写得不对时返回 null。
  /// 没说哪天的，今天这个点过了就算明天。
  static DateTime? resolve(String? date, String time, DateTime now,
      {ReminderRepeat repeat = ReminderRepeat.none}) {
    final clock = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(time.trim());
    if (clock == null) return null;
    final hour = int.parse(clock.group(1)!), minute = int.parse(clock.group(2)!);
    if (hour > 23 || minute > 59) return null;
    if (date == null) {
      final today = DateTime(now.year, now.month, now.day, hour, minute);
      if (repeat == ReminderRepeat.weekdays && today.weekday > 5 ||
          !today.isAfter(now)) {
        return nextTime(today,
            repeat == ReminderRepeat.none ? ReminderRepeat.daily : repeat, now);
      }
      return today;
    }
    final day = DateTime.tryParse(date);
    if (day == null) return null;
    final right = fixYear(day, now);
    final due = DateTime(right.year, right.month, right.day, hour, minute);
    if (due.isAfter(now)) return due;
    return repeat == ReminderRepeat.none ? null : nextTime(due, repeat, now);
  }

  /// 模型偶尔把年份写错（写成去年；年底说“1月3号”时写成今年）：
  /// 月和日是对的，按离现在最近的将来算。前两个月内的就是真的过去了，不动。
  static DateTime fixYear(DateTime day, DateTime now) {
    if (day.year > now.year) return day;
    final here = DateTime(now.year, day.month, day.day);
    return now.difference(here) > const Duration(days: 60)
        ? DateTime(now.year + 1, day.month, day.day)
        : here;
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  /// “今天 21:30”“明天 15:00”“12月30日 09:00”“每天 22:00”。
  static String whenText(Reminder reminder, DateTime now) {
    final due = reminder.due;
    final clock = '${_two(due.hour)}:${_two(due.minute)}';
    if (reminder.repeat != ReminderRepeat.none) {
      const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
      return reminder.repeat == ReminderRepeat.weekly
          ? '每周${weekdays[due.weekday - 1]} $clock'
          : '${reminder.repeat.label} $clock';
    }
    final days = DateTime(due.year, due.month, due.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;
    return switch (days) {
      0 => '今天 $clock',
      1 => '明天 $clock',
      2 => '后天 $clock',
      _ => '${due.month}月${due.day}日 $clock',
    };
  }

  /// “你答应到点叫我的事”这一段提示词；没有时返回空串。
  String render(DateTime now) {
    final list = all();
    if (list.isEmpty) return '';
    return '=== 你答应到点叫我的事（已经设好了，到时候会响）===\n'
        '${[
      for (final r in list.take(8)) '- ${whenText(r, now)}：${r.text}'
    ].join('\n')}';
  }

  /// 到点时她开口的起因。
  static String reasonFor(Reminder reminder, DateTime now) {
    final late = now.difference(reminder.due) > lateAfter;
    final what = reminder.minutes > 0
        ? '我让你${reminder.minutes}分钟后叫我：「${reminder.text}」。'
        : '我让你到点提醒我：「${reminder.text}」。';
    return late
        ? '$what本来该在${whenText(reminder, now)}叫我的，那会儿应用没开着，现在补上：'
            '告诉我这件事、说一声晚了。'
        : '$what现在时间到了，马上叫我：一定要说清楚是什么事，别拐弯。';
  }

  /// 模型没来得及写出来时直接用的话。
  static String plainLine(Reminder reminder, DateTime now) {
    if (now.difference(reminder.due) > lateAfter) {
      return '刚才应用没开着，补一句：${whenText(reminder, now)}你要我提醒你${reminder.text}。';
    }
    return reminder.minutes > 0
        ? '${reminder.minutes}分钟到了，${reminder.text}。'
        : '时间到了，该${reminder.text}了。';
  }
}
