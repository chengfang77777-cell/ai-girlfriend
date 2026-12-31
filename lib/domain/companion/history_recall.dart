import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../models/message.dart';
import 'memory_service.dart' show JsonCompleter;

/// 一段时间，[start] 含、[end] 不含。[label] 是你的说法（“昨天”“上周三”）。
typedef RecallRange = ({DateTime start, DateTime end, String label});

/// 你问起以前的事时，去全部聊天记录里把原话翻出来给她看。
///
/// 她平时只看得到最近二三十句和整理过的记忆，“上次你推荐的那部电影叫什么”这种
/// 细节两边都没有，以前只能编。搜索全在本机做；只有明确在问以前的事、按你的用词
/// 又没翻到时，才请语言模型猜几个当时可能用的词再翻一次。
class HistoryRecall {
  HistoryRecall._();

  /// 两句话隔了这么久，就算另一次聊天
  static const _talkGap = Duration(minutes: 30);
  static const _maxSnippets = 3;
  static const _maxLine = 130;

  static const _time = r'上次|上回|之前|以前|当时|那天|那次|那时候|前几天|前两天|前阵子|前段时间|好久前|很久前'
      r'|刚认识|第一次|最早|最开始|一开始|昨天|昨晚|前天|前晚|大前天|今天|今早|刚才|刚刚'
      r'|\d+\s*[天周]前|[一二两三四五六七八九十几]+[天周]前|[一二两三四五六七八九十几\d]+个(?:月|星期|礼拜)前'
      r'|上周|上个?星期|上个?礼拜|上个?月|去年|周末|(?:周|星期|礼拜)[一二三四五六日天]'
      r'|\d{1,2}\s*月\s*\d{1,2}|\d{1,2}\s*[号日]';
  static const _said = r'说|聊|讲|提|推荐|告诉|答应|问|教|叫|取|发|给|夸|骂|约|定|送|选|起';

  static final _question = RegExp(r'什么|啥|哪|谁|几[个点号次天本部首家]|多少|怎么|为什么|来着'
      r'|[吗么嘛][。？?！!~～]*$|没有[。？?]*$|是不是|有没有|[？?]');

  /// 一定是在说过去的时间；“今天、周五、周末、12月31日”也可能是将来，另算
  static const _past = r'上次|上回|之前|以前|当时|那天|那次|那时候|前几天|前两天|前阵子|前段时间|好久前|很久前'
      r'|刚认识|第一次|最早|最开始|一开始|昨天|昨晚|前天|前晚'
      r'|\d+\s*[天周]前|[一二两三四五六七八九十几]+[天周]前|[一二两三四五六七八九十几\d]+个(?:月|星期|礼拜)前'
      r'|上周|上个?星期|上个?礼拜|上个?月|去年';
  static const _talk = r'说|聊|讲|提|推荐|告诉|答应';

  /// 说完了的说法：“说过、聊了、推荐的、答应过我”
  static const _said2 = '(?:$_said)(?:给?[你我])?(?:过(?![分来去敏程得年期头于度节])|了|的)';

  /// 明说了在问旧事
  static final _surely = [
    RegExp(r'还?记不记得|还记得|记得.{0,20}[吗么不没][。？?]*$|你忘了|忘没忘|忘了没'),
    RegExp(r'来着'),
    RegExp(r'(?:翻|查|找)[^，。！？]{0,6}(?:聊天|记录|以前|之前)'),
  ];

  /// 提到了过去说的话
  static final _likely = [
    RegExp('(?:$_past)[^。！？]{0,14}(?:$_talk)'),
    RegExp('(?:$_talk)[^。！？]{0,10}(?:$_past)'),
    RegExp('(?:$_time)[^。！？]{0,14}$_said2'),
    RegExp('(?:我|你|咱们|我们)[^，。！？]{0,8}(?:$_said)[^，。！？过]{0,3}过(?![分来去敏程得年期头于度节])'),
  ];

  /// 在说将来的事、在要主意：不是在问以前说过什么
  static final _notPast = RegExp(r'明天|明晚|后天|下个?(?:周|月|星期|礼拜)|待会|等会|打算|想要|要不要|好不好'
      r'|怎么办|怎么改|(?<![说讲诉我])该(?:说|怎么|送|买|做|去)|应该|讲讲|教教|教我|帮我(?![^，。！？]{0,6}[的过了])');

  /// 是不是在问以前的事。
  static bool asksPast(String text) {
    if (!_question.hasMatch(text)) return false;
    if (_surely.any((r) => r.hasMatch(text))) return true;
    return !_notPast.hasMatch(text) && _likely.any((r) => r.hasMatch(text));
  }

  /// 没在问，但提到了以前聊过的东西（“那家店我今天去了”）
  static final _pointing =
      RegExp(r'那[部家首本款集个只条件双道场次间位份篇种]|上次|上回|之前|后来');

  static final _first = RegExp(r'第一次|最早|最开始|一开始|刚认识');

  /// 搜的时候没用的词：谁问的、时间、问句本身。长的放前面。
  static final _noise = RegExp('(?:$_time)'
      r'|还记不记得|记不记得|还记得|记得|记不记|忘了没|忘没忘|忘了|来着|翻一?下|翻翻|聊天记录|记录'
      r'|是不是|有没有|没有|为什么|怎么样|怎么|什么|多少|哪个|哪家|哪部|哪首|哪本|哪里|哪儿|哪天|哪'
      r'|告诉过?|说过|聊过|提过|讲过|问过|跟你|和你|跟我|和我|咱们|我们|你们'
      r'|那[部家首本款集个只条件双道场次间位份篇种]|这[部家首本款集个只条件双道场次间位份篇种]'
      r'|一下|时候|事情|东西|名字|后来|知道|觉得|应该|可以|现在|就是|不是|但是|所以|因为|然后'
      r'|[我你她他它的了吗呢吧啊呀哦么嘛啥谁几过是在有都也就还又很和跟给把被让说聊讲提叫问，。！？、；：,.!?~～…\s“”"《》（）()]');

  /// 把一句话切成拿去搜的片段：先去掉没用的词，剩下的每段再两个字两个字地切。
  static Set<String> tokensOf(String text) {
    final result = <String>{};
    for (final part in text.toLowerCase().split(_noise)) {
      for (final word in RegExp(r'[a-z0-9]{2,}').allMatches(part)) {
        result.add(word.group(0)!);
      }
      for (final run in RegExp(r'[\u4e00-\u9fff]{2,}').allMatches(part)) {
        final chars = run.group(0)!;
        for (var i = 0; i + 2 <= chars.length; i++) {
          result.add(chars.substring(i, i + 2));
        }
      }
    }
    return result;
  }

  // ---------------------------------------------------------------- 时间

  static const _digits = {
    '一': 1, '二': 2, '两': 2, '三': 3, '四': 4, '五': 5,
    '六': 6, '七': 7, '八': 8, '九': 9, '十': 10, '日': 7, '天': 7,
  };

  static int? _number(String text) => int.tryParse(text) ?? _digits[text];

  /// 你说的是哪段时间；没说、或者说得太含糊（“之前”“前几天”）时返回 null。
  static RecallRange? rangeOf(String text, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    DateTime day(int offset) =>
        DateTime(today.year, today.month, today.day + offset);
    // 过了零点还在聊的，算在前一天里
    RecallRange days(int from, int to, String label) => (
          start: day(from),
          end: day(to).add(const Duration(hours: 4)),
          label: label
        );
    RegExpMatch? m;
    if ((m = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})').firstMatch(text)) != null) {
      final month = int.parse(m!.group(1)!), date = int.parse(m.group(2)!);
      var that = DateTime(now.year, month, date);
      if (that.month != month) return null;
      if (that.isAfter(now)) that = DateTime(now.year - 1, month, date);
      return (
        start: that,
        end: DateTime(that.year, that.month, that.day + 1, 4),
        label: '$month月$date日'
      );
    }
    if (text.contains('大前天')) return days(-3, -2, '大前天');
    if (RegExp(r'前天|前晚').hasMatch(text)) return days(-2, -1, '前天');
    if (RegExp(r'昨天|昨晚|昨儿').hasMatch(text)) return days(-1, 0, '昨天');
    if (RegExp(r'今天|今早|刚才|刚刚').hasMatch(text)) return days(0, 1, '今天');
    m = RegExp(r'(\d+|[一二两三四五六七八九十])\s*(天|周|个星期|个礼拜|个月)前')
        .firstMatch(text);
    if (m != null) {
      final n = _number(m.group(1)!);
      if (n == null) return null;
      final label = m.group(0)!;
      return switch (m.group(2)!) {
        '天' => days(-n, -n + 1, label),
        // “两周前”没那么准，前后放宽一些
        '个月' => days(-n * 30 - 12, -n * 30 + 13, label),
        _ => days(-n * 7 - 3, -n * 7 + 4, label),
      };
    }
    final monday = 1 - now.weekday;
    m = RegExp(r'(上上|上个?|这个?)?(?:周|星期|礼拜)([一二三四五六日天末])(?![次遍个])')
        .firstMatch(text);
    if (m != null && !RegExp(r'下个?(周|星期|礼拜)').hasMatch(text)) {
      final prefix = m.group(1) ?? '';
      final back = prefix == '上上' ? 14 : prefix.startsWith('上') ? 7 : 0;
      final label = m.group(0)!;
      if (m.group(2) == '末') {
        final from = monday - back + 5;
        // 还没到这个周末，说的就是上一个
        return from > 0 ? days(from - 7, from - 5, label) : days(from, from + 2, label);
      }
      var at = monday - back + _digits[m.group(2)!]! - 1;
      if (at > 0) at -= 7;
      return days(at, at + 1, label);
    }
    if (RegExp(r'上个?(周|星期|礼拜)').hasMatch(text)) {
      return days(monday - 7, monday, '上周');
    }
    if (RegExp(r'上个?月').hasMatch(text)) {
      return (
        start: DateTime(now.year, now.month - 1),
        end: DateTime(now.year, now.month, 1, 4),
        label: '上个月'
      );
    }
    if (text.contains('去年')) {
      return (
        start: DateTime(now.year - 1),
        end: DateTime(now.year, 1, 1, 4),
        label: '去年'
      );
    }
    return null;
  }

  // ---------------------------------------------------------------- 翻

  /// 翻一遍，返回要补给她看的那段说明；不是在说以前的事、或没必要补时返回空串。
  ///
  /// [older] 是她这一轮看不到的旧消息，[all] 是全部（按日期问的时候用），都按时间先后，
  /// 都不含你刚说的这句。
  static Future<String> recall(
    String text, {
    required List<Message> older,
    required List<Message> all,
    required DateTime now,
    JsonCompleter? complete,
  }) async {
    final asks = asksPast(text);
    if (!asks && !_pointing.hasMatch(text)) return '';
    final tokens = tokensOf(text);
    final range = asks ? rangeOf(text, now) : null;

    if (range != null) {
      final that = [
        for (final m in all)
          if (!m.timestamp.isBefore(range.start) &&
              m.timestamp.isBefore(range.end))
            m
      ];
      // “昨天我们聊了什么”：没有别的线索，就把那天聊的大致给她看
      if (tokens.isEmpty) {
        return that.isEmpty
            ? _note('我问的是${range.label}的聊天，记录里${range.label}我们没有说过话。照实说，别编。')
            : _found(_sample(that), now, about: range.label);
      }
      final hits = _search(that, tokens, now);
      if (hits.isNotEmpty) return _found(hits, now);
      // 日子可能记错了：下面再在全部记录里找
    }

    if (asks && tokens.isEmpty) {
      if (_first.hasMatch(text) && all.isNotEmpty) {
        return _found([all.take(8).toList()], now, about: '我们最早');
      }
      return '';
    }
    if (tokens.isEmpty || older.isEmpty) {
      return asks ? _missing(range) : '';
    }

    var hits = _search(older, tokens, now,
        earliest: _first.hasMatch(text), strict: !asks);
    if (asks && complete != null && !_strong(hits, tokens)) {
      final more = await _guess(text, complete);
      if (more.isNotEmpty) {
        final again = _search(older, {...tokens, ...more}, now,
            earliest: _first.hasMatch(text));
        // 你自己的用词翻到的排前面，猜的词翻到的补在后面
        final seen = {for (final talk in hits) talk.first.id};
        hits = [
          ...hits.take(1),
          for (final talk in again)
            if (!seen.contains(talk.first.id)) talk,
        ].take(_maxSnippets).toList();
      }
    }
    if (hits.isEmpty) return asks ? _missing(range) : '';
    return _found(hits, now, sure: asks);
  }

  /// 最像的那一段有没有说到你提的大部分东西。
  static bool _strong(List<List<Message>> hits, Set<String> tokens) {
    if (hits.isEmpty) return false;
    final text = [for (final m in hits.first) m.content.toLowerCase()].join('\n');
    return tokens.where(text.contains).length * 2 > tokens.length;
  }

  /// 找出最像的几段对话，按像的程度排。[strict]：没在问、只是提到，要很像才给。
  static List<List<Message>> _search(
      List<Message> messages, Set<String> tokens, DateTime now,
      {bool earliest = false, bool strict = false}) {
    final words = tokens.toList();
    final counts = List.filled(words.length, 0);
    final matched = <int, List<int>>{};
    for (var i = 0; i < messages.length; i++) {
      final text = messages[i].content.toLowerCase();
      List<int>? found;
      for (var w = 0; w < words.length; w++) {
        if (!text.contains(words[w])) continue;
        counts[w]++;
        (found ??= []).add(w);
      }
      if (found != null) matched[i] = found;
    }
    if (matched.isEmpty) return const [];
    // 越少见的词越说明问题
    final weight = [
      for (final n in counts)
        n == 0 ? 0.0 : math.log(1 + messages.length / n) + .3
    ];
    double sum(Iterable<int> found) =>
        found.fold(0, (total, w) => total + weight[w]);

    final best = matched.keys.toList()
      ..sort((a, b) {
        final order = sum(matched[b]!).compareTo(sum(matched[a]!));
        return order != 0 ? order : (earliest ? a - b : b - a);
      });
    final talks = <({int from, int to, double score, int kinds})>[];
    for (final at in best.take(60)) {
      final (from, to) = _around(messages, at);
      final kinds = <int>{};
      var asked = true;
      for (var i = from; i <= to; i++) {
        final found = matched[i];
        if (found == null) continue;
        kinds.addAll(found);
        if (!asksPast(messages[i].content)) asked = false;
      }
      var score = sum(kinds);
      // 你以前也这么问过：那几句里只有问题，没有答案
      if (asked) score *= .4;
      // 差不多像时，要新的（问“第一次”时要旧的）
      final age = now.difference(messages[at].timestamp).inDays;
      final fresh = 1 / (1 + age / 60);
      score *= 1 + .25 * (earliest ? 1 - fresh : fresh);
      talks.add((from: from, to: to, score: score, kinds: kinds.length));
    }
    talks.sort((a, b) => b.score.compareTo(a.score));
    final result = <({int from, int to})>[];
    for (final talk in talks) {
      if (result.length >= (strict ? 1 : _maxSnippets)) break;
      if (talk.score < talks.first.score * .45) break;
      if (strict && talk.kinds < 2) continue;
      if (result.any((r) => talk.from <= r.to && talk.to >= r.from)) continue;
      result.add((from: talk.from, to: talk.to));
    }
    return [for (final r in result) messages.sublist(r.from, r.to + 1)];
  }

  /// 命中的这句连同前后几句，不跨到另一次聊天。
  static (int, int) _around(List<Message> messages, int at) {
    var from = at, to = at;
    bool near(int a, int b) =>
        messages[b].timestamp.difference(messages[a].timestamp) < _talkGap;
    while (from > 0 && at - from < 2 && near(from - 1, from)) {
      from--;
    }
    while (to + 1 < messages.length && to - at < 4 && near(to, to + 1)) {
      to++;
    }
    return (from, to);
  }

  /// 一段时间里聊了很多：匀着挑几处，每处一问一答。
  static List<List<Message>> _sample(List<Message> messages) {
    const most = 20;
    if (messages.length <= most) return _split(messages);
    final asked = [
      for (var i = 0; i + 1 < messages.length; i++)
        if (messages[i].isUser &&
            !messages[i + 1].isUser &&
            messages[i].content.trim().length >= 4)
          i
    ];
    if (asked.length < 3) return _split(messages.sublist(messages.length - most));
    final picked = <Message>[];
    const count = most ~/ 2;
    for (var n = 0; n < count && n < asked.length; n++) {
      final i = asked.length <= count
          ? asked[n]
          : asked[n * (asked.length - 1) ~/ (count - 1)];
      picked.addAll([messages[i], messages[i + 1]]);
    }
    return _split(picked);
  }

  static List<List<Message>> _split(List<Message> messages) {
    final talks = <List<Message>>[];
    for (final m in messages) {
      if (talks.isEmpty ||
          m.timestamp.difference(talks.last.last.timestamp) >= _talkGap) {
        talks.add([]);
      }
      talks.last.add(m);
    }
    return talks;
  }

  /// 请语言模型猜几个当时可能用的词（你问“那部片子”，当时说的是片名）。
  static Future<Set<String>> _guess(String text, JsonCompleter complete) async {
    try {
      final raw = await complete(
          '你帮忙在聊天记录里做关键词搜索。只输出 JSON。',
          '用户问：「$text」\n'
              '答案在以前的聊天原话里。猜当时的原话里可能出现哪些词：换个说法、更具体的词、相关的词，'
              '每个 2 到 4 个字，最多 8 个，不要写问句里已经有的词，不要写“推荐、喜欢、聊天”这种到处都有的词。'
              '输出 {"words": ["…"]}').timeout(const Duration(milliseconds: 2500));
      final start = raw.indexOf('{'), end = raw.lastIndexOf('}');
      if (start < 0 || end <= start) return const {};
      final parsed = jsonDecode(raw.substring(start, end + 1));
      final words = parsed is Map ? parsed['words'] : null;
      return {
        if (words is List)
          for (final word in words.whereType<String>().take(8))
            if (word.trim().length >= 2) word.trim().toLowerCase()
      };
    } catch (error) {
      debugPrint('[Recall] guess failed: $error');
      return const {};
    }
  }

  // ---------------------------------------------------------------- 写给她看

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _when(DateTime t, DateTime now) {
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(t.year, t.month, t.day))
        .inDays;
    final ago = switch (days) { 0 => '今天', 1 => '昨天', _ => '$days天前' };
    return '${t.year == now.year ? '' : '${t.year}年'}${t.month}月${t.day}日 '
        '${_two(t.hour)}:${_two(t.minute)}，$ago';
  }

  static String _line(Message m) {
    final text = m.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    return '${m.isUser ? '我' : '你'}：'
        '${text.length > _maxLine ? '${text.substring(0, _maxLine)}…' : text}';
  }

  static String _found(List<List<Message>> talks, DateTime now,
      {String? about, bool sure = true}) {
    final ordered = [...talks]
      ..sort((a, b) => a.first.timestamp.compareTo(b.first.timestamp));
    final body = [
      for (final talk in ordered)
        '【${_when(talk.first.timestamp, now)}】\n${talk.map(_line).join('\n')}'
    ].join('\n');
    return '=== 以前聊天的原话 ===\n'
        '${about == null ? '' : '（$about聊的）\n'}$body\n'
        '${sure ? '我在问以前的事：以这些原话为准，像自己想起来的一样直接说出具体内容，'
            '别说“我翻了记录”。原话里没有答案的那部分就说记不太清了，别编。'
            : '我提到的可能是这件事：对得上就自然接着说，对不上就当没看见。'}';
  }

  static String _note(String text) => '=== 以前的聊天 ===\n$text';

  static String _missing(RecallRange? range) =>
      _note('我好像在问以前说过的事，更早的聊天里没找到。上面的聊天和你记得的事里有就照那个说；'
          '也没有就老实说想不起来了，让我提醒一句，别编。要是我其实没在问以前的事，就不用管这段。');
}
