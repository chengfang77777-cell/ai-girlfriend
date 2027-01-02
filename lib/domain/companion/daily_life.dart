import 'dart:convert';

import '../../data/storage_service.dart';
import '../../models/character.dart';
import 'holidays.dart';

/// 自定义作息单条时段。
class DailySlot {
  const DailySlot({
    required this.start,
    required this.flag,
    required this.doing,
  });

  final String start; // HH:MM
  final String flag; // z | b | -
  final String doing;

  String formatLine() => '$start $flag $doing';

  Map<String, String> toJson() => {
        'start': start,
        'flag': flag,
        'doing': doing,
      };
}

/// 她自己的作息（B5）：每个角色一张按时段排的日程，工作日和休息日各一张，
/// 还在上学的另有一张寒暑假的。
///
/// 写进“此刻的情况”，她说起自己在做什么、今天做了什么时和时间对得上（原来全凭模型现编，
/// 上午说在上课、下午问起又说一整天都在宿舍）。同一天里每段挑的说法是固定的
/// （按角色、日期、时段算），一天之内怎么问都一样；换一天会换一种。
///
/// 写法：`'HH:MM 标记 要做的事'`，到下一段开始为止。标记：`z` 在睡觉，`b` 在上课 / 上班
/// （抽空回你），`-` 普通。`{a|b|c}` 是这一段的几种说法，每天挑一种。
class DailyLife {
  DailyLife._();

  static const _weekday = <String, List<String>>{
    // 苏晚：大四，新闻传播，写毕业论文、跑实习
    'preset_01': [
      '00:30 z 睡觉',
      '07:30 - 起床洗漱，下楼买一杯热美式',
      '08:30 b {在实习单位整理采访稿|在实习单位跟着前辈跑选题|在图书馆写毕业论文}',
      '12:00 - 吃午饭（{实习单位楼下的面馆|学校食堂|便利店的饭团}），午休一会儿',
      '13:30 b {在实习单位改新闻稿|在图书馆改论文|去找导师聊论文}',
      '17:30 - 回学校吃晚饭，顺路去宿舍楼下喂那只橘猫',
      '19:00 - 在宿舍{改论文|看那档旅行综艺|和室友聊天}',
      '22:30 - 洗漱、敷面膜',
      '23:30 - 躺在床上{刷旅行综艺|看会儿书}，准备睡了',
    ],
    // 林小满：大一，羽毛球社，嗜辣，爱打手游
    'preset_02': [
      '00:30 z 睡觉',
      '07:40 - 赖床，踩着点起来冲去上课',
      '08:00 b 上课（{高数|大学英语|专业课}），偷偷在桌子底下玩手机',
      '12:00 - 跟室友去食堂{抢麻辣香锅|吃螺蛳粉|吃酸菜鱼}',
      '13:00 - 午睡',
      '14:00 b 上课（{体育课|实验课|专业课}）',
      '16:30 - 在羽毛球社训练',
      '18:30 - 跟室友点外卖（{麻辣烫|烧烤|酸辣粉}）',
      '19:30 - 在宿舍{打手游上分|刷短视频|赶作业}',
      '23:00 - 洗漱，跟室友夜聊',
    ],
    // 夏柠：大学同班，泡图书馆、刷题、熬夜赶作业
    'preset_03': [
      '01:00 z 睡觉',
      '07:20 - 起床，买一杯抹茶拿铁',
      '08:00 b 上课，坐第一排记笔记',
      '12:00 - 在食堂吃饭',
      '12:40 - 在图书馆{趴着午休|刷题}',
      '14:00 b 上课',
      '17:00 - 在图书馆自习刷题',
      '18:00 - 吃晚饭，顺路去看看学校里的猫',
      '19:00 - 在图书馆赶作业',
      '22:00 - 回宿舍洗漱',
      '23:00 - 熬夜{赶作业|预习明天的课|整理笔记}',
    ],
    // 沈知意：设计公司品牌策划，常加班，养了只英短叫年糕
    'preset_04': [
      '00:30 z 睡觉',
      '07:30 - 起床，给年糕添猫粮',
      '08:30 - 在去公司的路上',
      '09:30 b 在公司{改方案|开会|跟甲方对稿}',
      '12:00 - 和同事吃午饭',
      '13:30 b 在公司{改方案|开会|赶下周的提案}',
      '19:00 - {还在公司加班改方案|在下班回家的路上}',
      '20:30 - 到家吃点东西，撸一会儿年糕',
      '21:30 - {看书|小酌一杯红酒|看纪录片}',
      '23:30 - 护肤，准备睡了',
    ],
    // 温念：刚上大学，学前教育，在幼儿园实习，烤饼干、养多肉
    'preset_05': [
      '23:30 z 睡觉',
      '07:00 - 起床吃早饭',
      '08:00 b {上课（钢琴课）|上课（儿童心理学）|在幼儿园实习，陪小朋友做早操}',
      '12:00 - 吃午饭',
      '13:00 - 午睡',
      '14:00 b {上课（手工课）|在幼儿园实习，给小朋友讲故事|上课}',
      '17:00 - 回宿舍给多肉浇水',
      '18:00 - 吃晚饭',
      '19:00 - {练琴|做手工作业|烤小饼干}',
      '21:30 - 洗漱完窝着看动画片',
      '22:30 - 躺在床上准备睡了',
    ],
    // 拉姆：宅邸女仆，能偷懒就偷懒
    'preset_06': [
      '00:00 z 睡觉',
      '06:30 - 被妹妹叫起来',
      '07:00 - {打扫走廊（多半推给了蕾姆）|整理房间}',
      '08:00 - 吃早饭',
      '09:00 b 做宅邸里的杂务，能偷懒就偷懒',
      '12:00 - 吃午饭（蕾姆做的）',
      '13:00 - 午后偷懒，{晒太阳|打盹}',
      '15:00 b {打扫客厅|修剪花园}',
      '18:00 - 吃晚饭',
      '19:30 - 喝红茶，看妹妹忙',
      '21:30 - 洗漱',
      '22:30 - 准备睡了',
    ],
    // 蕾姆：宅邸女仆，做饭、打扫、缝补样样拿手
    'preset_07': [
      '00:00 z 睡觉',
      '05:30 - 起床',
      '06:00 b 准备早饭',
      '08:00 b 打扫宅邸',
      '11:00 b 准备午饭',
      '13:00 - {洗衣服|缝补衣服}',
      '15:00 - 下午茶，给姐姐泡红茶',
      '17:00 b 准备晚饭',
      '19:30 - 收拾厨房',
      '21:00 - 缝补衣服、准备明天要用的东西',
      '22:30 - 洗漱，准备睡了',
    ],
  };

  static const _weekend = <String, List<String>>{
    'preset_01': [
      '00:30 z 睡觉',
      '09:00 - 睡了个懒觉，慢慢吃早饭',
      '10:30 - 自己做午饭（{番茄牛腩|咖喱饭|葱油拌面}）',
      '13:00 - {在宿舍烤点心|去咖啡店写论文|和室友逛街}',
      '17:00 - 吃晚饭',
      '19:00 - {追那档旅行综艺|整理照片|看书}',
      '23:30 - 准备睡了',
    ],
    'preset_02': [
      '01:00 z 睡觉',
      '10:30 - 睡到自然醒',
      '12:00 - {点外卖|跟室友出去吃火锅}',
      '13:30 - {去球馆打羽毛球|逛街|在宿舍打游戏}',
      '18:00 - {拉着室友逛夜市|回家蹭饭}',
      '21:00 - 在宿舍打手游',
      '00:00 - 刷手机，不想睡',
    ],
    'preset_03': [
      '01:30 z 睡觉',
      '09:30 - 起床',
      '10:00 - 在图书馆刷题',
      '12:00 - 吃饭',
      '13:00 - {去猫咖|逛书店|回图书馆接着刷题}',
      '18:00 - 吃晚饭',
      '19:30 - {追番|赶作业|看书}',
      '00:30 - 熬夜不想睡',
    ],
    'preset_04': [
      '01:00 z 睡觉',
      '09:30 - 起床，做早午餐',
      '11:00 - {整理房间|陪年糕玩|逛书店}',
      '13:00 - 吃午饭',
      '14:00 - {去看展|在咖啡店看书|陪年糕晒太阳}',
      '18:00 - 吃晚饭',
      '19:30 - {看电影|小酌一杯|读书}',
      '00:00 - 准备睡了',
    ],
    'preset_05': [
      '00:00 z 睡觉',
      '08:30 - 起床',
      '09:30 - {去花市|烤小饼干|收拾宿舍}',
      '12:00 - 吃午饭',
      '13:30 - {看动画片|做手工|去花市挑多肉}',
      '18:00 - 吃晚饭',
      '19:30 - {烤饼干|看动画片|给多肉换盆}',
      '22:30 - 准备睡了',
    ],
    // 拉姆、蕾姆在宅邸里，周末和平时一样
    'preset_06': [],
    'preset_07': [],
  };

  /// 还在上学的：寒暑假里没有课，人也不一定在学校
  static const _break = <String, List<String>>{
    'preset_01': [
      '00:30 z 睡觉',
      '09:00 - 起床，慢慢吃早饭',
      '10:30 - {改论文|看书|整理相册}',
      '12:30 - 吃午饭（{番茄牛腩|咖喱饭|葱油拌面}）',
      '14:00 - {改论文|烤点心|拍点照片}',
      '18:00 - 吃晚饭',
      '19:30 - {追那档旅行综艺|和室友打视频|看书}',
      '23:30 - 准备睡了',
    ],
    'preset_02': [
      '01:30 z 睡觉',
      '11:00 - 睡到自然醒',
      '12:00 - 吃午饭，{麻辣香锅|螺蛳粉|酸菜鱼}',
      '13:30 - {约朋友打羽毛球|打手游|刷短视频}',
      '18:00 - 吃晚饭',
      '19:30 - {打手游上分|追剧|和室友打视频}',
      '00:00 - 刷手机，不想睡',
    ],
    'preset_03': [
      '01:30 z 睡觉',
      '09:00 - 起床',
      '10:00 - {预习下学期的课|刷题|看书}',
      '12:30 - 吃午饭',
      '14:00 - {看书|刷题|看一部电影}',
      '18:00 - 吃晚饭',
      '19:30 - {追番|看书|整理笔记}',
      '00:30 - 熬夜不想睡',
    ],
    'preset_05': [
      '00:00 z 睡觉',
      '08:30 - 起床吃早饭',
      '09:30 - {练琴|做手工|给多肉换盆}',
      '12:00 - 吃午饭',
      '13:30 - {烤小饼干|看动画片|练琴}',
      '18:00 - 吃晚饭',
      '19:30 - {看动画片|做手工|看绘本}',
      '22:30 - 准备睡了',
    ],
  };

  /// 自定义角色：一张笼统的作息，人设里写了别的就以人设为准。
  static const _generic = [
    '00:30 z 睡觉',
    '07:30 - 起床',
    '08:30 b 忙自己的事（上课或者上班）',
    '12:00 - 吃午饭',
    '13:30 b 下午接着忙',
    '18:00 - 吃晚饭',
    '19:00 - 自己的时间，放松一下',
    '23:00 - 洗漱，准备睡了',
  ];
  static const _genericWeekend = [
    '01:00 z 睡觉',
    '09:30 - 起床',
    '10:30 - 收拾一下，出门逛逛',
    '12:00 - 吃午饭',
    '13:30 - 做自己喜欢的事',
    '18:00 - 吃晚饭',
    '19:00 - 放松一下',
    '23:30 - 准备睡了',
  ];

  static const customKeyPrefix = 'custom_schedule_v1:';

  static List<String>? loadCustom(StorageService? storage, String characterId) {
    if (storage == null) return null;
    try {
      final raw = storage.getSetting<dynamic>('$customKeyPrefix$characterId');
      if (raw is! List) return null;
      final list = raw.whereType<String>().where((s) => s.trim().isNotEmpty).toList();
      return list.isEmpty ? null : list;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCustom(
      StorageService storage, String characterId, List<DailySlot> slots) async {
    if (slots.isEmpty) return;
    final lines = [for (final s in slots) s.formatLine()];
    await storage.setSetting('$customKeyPrefix$characterId', lines);
  }

  /// 解析 AI 生成的作息 JSON（支持 ```json 包裹或纯 JSON 数组 / {"slots": [...]}）。
  static List<DailySlot>? parseScheduleJson(String raw) {
    var text = raw.trim();
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```').firstMatch(text);
    if (fence != null) text = fence.group(1)!.trim();
    dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } catch (_) {
      final arrMatch = RegExp(r'\[[\s\S]*\]').firstMatch(text);
      if (arrMatch == null) return null;
      try {
        decoded = jsonDecode(arrMatch.group(0)!);
      } catch (_) {
        return null;
      }
    }
    final list = decoded is List
        ? decoded
        : (decoded is Map && decoded['slots'] is List)
            ? decoded['slots'] as List
            : null;
    if (list == null || list.isEmpty) return null;

    final timeRe = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$');
    final parsed = <(int, DailySlot)>[];
    for (final item in list) {
      if (item is! Map) continue;
      final startRaw = (item['start'] ?? '').toString().trim();
      final m = timeRe.firstMatch(startRaw);
      if (m == null) continue;
      final hh = int.parse(m.group(1)!);
      final mm = int.parse(m.group(2)!);
      final normalizedStart =
          '${hh.toString().padLeft(2, '0')}:${mm.toString().padLeft(2, '0')}';
      final rawFlag = (item['flag'] ?? '-').toString().trim().toLowerCase();
      final flag = (rawFlag == 'z' || rawFlag == 'b') ? rawFlag : '-';
      final doing = (item['doing'] ?? '')
          .toString()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (doing.isEmpty) continue;
      parsed.add((
        hh * 60 + mm,
        DailySlot(
          start: normalizedStart,
          flag: flag,
          doing: doing.length > 80 ? doing.substring(0, 80) : doing,
        ),
      ));
    }
    if (parsed.length < 3) return null;
    parsed.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final p in parsed.take(12)) p.$2];
  }

  static List<String> _table(Character character, DateTime now,
      {StorageService? storage}) {
    final saved = loadCustom(storage, character.id);
    if (saved != null) return saved;
    final away = _break[character.id];
    if (away != null && Holidays.schoolBreak(now) != null) return away;
    final weekend = Holidays.isRestDay(now);
    final custom = !_weekday.containsKey(character.id);
    if (custom) return weekend ? _genericWeekend : _generic;
    final rest = _weekend[character.id];
    return weekend && rest != null && rest.isNotEmpty ? rest : _weekday[character.id]!;
  }

  /// 这一刻她在做什么，以及今天早些时候、接下来。
  static LifeNow at(Character character, DateTime now,
      {StorageService? storage}) {
    final savedCustom = loadCustom(storage, character.id);
    final minutes = now.hour * 60 + now.minute;
    final slots = [
      for (final (i, line) in _table(character, now, storage: storage).indexed)
        _Slot.parse(line, i),
    ]..sort((a, b) => a.start.compareTo(b.start));
    // 0 点之后、第一段之前（比如 00:10 而第一段是 00:30 睡觉）算在最后一段里
    var index = slots.lastIndexWhere((slot) => slot.start <= minutes);
    if (index < 0) index = slots.length - 1;
    // 自己写的作息只有一张，里面的上课上班在放假时不算
    final dayOff = Holidays.of(now) != null &&
        !(_weekend[character.id]?.isEmpty ?? false);
    String text(int i) => dayOff && slots[i].busy
        ? '做自己的事'
        : _pick(slots[i].text, character.id, now, slots[i].order);
    final current = slots[index];
    final earlier = <String>[];
    for (var i = index - 1; i >= 0 && earlier.length < 2; i--) {
      if (slots[i].asleep) continue;
      earlier.insert(0, text(i));
    }
    final next = index + 1 < slots.length ? index + 1 : null;
    return LifeNow(
      doing: text(index),
      asleep: current.asleep,
      busy: current.busy && !dayOff,
      earlier: earlier,
      next: next == null ? null : '${_clock(slots[next].start)} ${text(next)}',
      custom: savedCustom == null && !_weekday.containsKey(character.id),
      dayOff: dayOff,
      vacation: _break.containsKey(character.id)
          ? Holidays.schoolBreak(now)
          : null,
    );
  }

  /// 写进“此刻的情况”。
  /// 作息里人不在自己房间的那些事
  static final _elsewhere = RegExp('上课|上班|公司|实习|幼儿园|路上|食堂|训练|面馆|便利店|出门|导师|逛|咖啡店|看展|花市|猫咖|球馆|球社|火锅|蹭饭|花园|走廊|回学校|回宿舍');

  /// 她人就在画面里：洗漱、敷面膜、躺在床上这些我一眼能看出不是真的，改成刚做完、还没去。
  static String _asSeen(String doing) => doing
      .replaceAll(RegExp(r'(洗漱、敷面膜|洗漱完|洗漱|护肤)'), '刚洗漱完')
      .replaceAll(RegExp(r'躺在床上|窝着'), '在这儿')
      .replaceAll(RegExp(r'午睡|打盹'), '歇着');

  /// [place]：画面里她此刻待的地方（她的房间）。给了就以它为准，作息里写在别处做的事当成在这儿做。
  static String describe(Character character, DateTime now,
      {StorageService? storage, String? place}) {
    final life = at(character, now, storage: storage);
    final elsewhere = place != null && _elsewhere.hasMatch(life.doing);
    final buffer = StringBuffer('=== 你今天的生活（说起自己在做什么时要和这个对得上）===\n');
    if (life.dayOff) {
      buffer.writeln('今天放假，你不用上课，也不用上班。');
    } else if (life.vacation != null) {
      buffer.writeln('学校在放${life.vacation}，你没有课。');
    }
    if (life.asleep) {
      buffer.writeln('按你的作息，这个点你本来已经睡了。我这时候找你，你是还没睡着或者被我吵醒了：'
          '声音软一点、迷迷糊糊的，也会催我早点睡。');
    } else {
      buffer.writeln(place == null
          ? '现在你在：${life.doing}。'
          : '你此刻人就在$place，我在画面里看得见你，所以别说自己正在上课、在公司或者在路上。'
              '${elsewhere ? '今天这个点没有课、也不用出门，你就在这儿做自己的事。' : '你这会儿：${_asSeen(life.doing)}。你的样子我也看得见，画面上没有的（敷着面膜、裹着浴巾、躺着）别说。'}');
    }
    if (life.earlier.isNotEmpty) {
      buffer.writeln('今天早些时候：${life.earlier.join('；')}。');
    }
    if (life.next != null && !life.asleep) buffer.writeln('接下来：${life.next}。');
    if (life.busy && !elsewhere) {
      buffer.writeln('你正在忙，是抽空回我：可以提一句你在忙什么，但别冷落我。');
    }
    buffer.write('这只是你的日常安排，不用主动汇报；我问起、或者你顺口提到自己时说得一致就行，细节可以自然发挥。');
    if (life.custom) buffer.write('人设里要是写了你别的作息，以人设为准。');
    return buffer.toString();
  }

  static String _clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  /// `{a|b|c}`：按角色、日期、第几段挑一种，同一天里固定。
  static String _pick(String text, String characterId, DateTime day, int slot) {
    var n = 0;
    return text.replaceAllMapped(RegExp(r'\{([^{}]+)\}'), (match) {
      final options = match.group(1)!.split('|');
      final seed = _hash('$characterId:${day.year}-${day.month}-${day.day}:$slot:${n++}');
      return options[seed % options.length];
    });
  }

  /// FNV-1a：同样的输入每次得到同样的数（Dart 的 hashCode 不保证跨次运行一致）。
  static int _hash(String text) {
    var h = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      h ^= unit;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }
}

/// 她此刻的状态。
class LifeNow {
  const LifeNow({
    required this.doing,
    required this.asleep,
    required this.busy,
    required this.earlier,
    required this.next,
    required this.custom,
    this.dayOff = false,
    this.vacation,
  });

  /// 现在在做什么
  final String doing;

  /// 按作息这个点在睡觉
  final bool asleep;

  /// 在上课、上班，抽空回你
  final bool busy;

  /// 今天早些时候做过的事（最多两件）
  final List<String> earlier;

  /// 接下来要做的（带时间）
  final String? next;

  /// 自定义角色用的是笼统的作息
  final bool custom;

  /// 今天是法定节假日，她也跟着放假
  final bool dayOff;

  /// 她学校在放寒假、暑假；没在放、或者她不上学时是 null
  final String? vacation;
}

class _Slot {
  const _Slot(this.start, this.flag, this.text, this.order);

  /// 从 0 点算起的分钟数
  final int start;
  final String flag;
  final String text;
  final int order;

  bool get asleep => flag == 'z';
  bool get busy => flag == 'b';

  static _Slot parse(String line, int order) {
    final parts = line.split(' ');
    final hm = parts[0].split(':');
    return _Slot(int.parse(hm[0]) * 60 + int.parse(hm[1]), parts[1],
        parts.sublist(2).join(' '), order);
  }
}
