import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../data/storage_service.dart';
import '../../models/character_names.dart';
import '../../models/message.dart';

/// 她记得的关于你的一件事。
class MemoryFact {
  const MemoryFact({
    required this.id,
    required this.text,
    this.category = MemoryCategories.other,
    this.createdMs = 0,
    this.pinned = false,
  });

  final String id;
  final String text;

  /// [MemoryCategories.all] 里的一个
  final String category;

  /// 记下这件事的时间（毫秒）；旧数据没有，是 0
  final int createdMs;

  /// 你亲口让她记的、或者你在设置里改过的：整理记忆时不会被删掉或改写
  final bool pinned;

  MemoryFact copyWith(
          {String? text, String? category, bool? pinned, int? createdMs}) =>
      MemoryFact(
        id: id,
        text: text ?? this.text,
        category: category ?? this.category,
        createdMs: createdMs ?? this.createdMs,
        pinned: pinned ?? this.pinned,
      );

  /// 旧数据里事实只是一句话；新数据是带分类和时间的一条记录。
  static MemoryFact? fromRaw(Object? raw, int index) {
    if (raw is String) {
      final text = raw.trim();
      return text.isEmpty ? null : MemoryFact(id: 'old$index', text: text);
    }
    if (raw is! Map) return null;
    final text = raw['text'];
    if (text is! String || text.trim().isEmpty) return null;
    final id = raw['id'];
    final created = raw['created'];
    return MemoryFact(
      id: id is String && id.isNotEmpty ? id : 'f$index',
      text: text.trim(),
      category: MemoryCategories.normalize(raw['category']),
      createdMs: created is int ? created : 0,
      pinned: raw['pinned'] == true,
    );
  }

  Map<String, Object> toMap() => {
        'id': id,
        'text': text,
        'category': category,
        'created': createdMs,
        'pinned': pinned,
      };
}

/// 事实的分类。存的是中文名本身：模型整理记忆时直接写这些词。
class MemoryCategories {
  MemoryCategories._();

  static const basic = '基本情况';
  static const preference = '喜好';
  static const habit = '习惯';
  static const people = '重要的人';
  static const ongoing = '正在做的事';
  static const other = '其他';

  static const all = [basic, preference, habit, people, ongoing, other];

  static final _basic = RegExp(r'^(?:我|本人)?(?:的)?(?:名字|叫|姓|今年|属|身高|体重|血型|星座|生日|家在|老家|住在?|住的|来自'
      r'|在读|读大|上大|是.{0,8}(?:人|学生|专业|老师|程序员|工程师)|学的?是?.{0,8}专业|专业|学校|工作是|职业)|大[一二三四]|研[一二三]');
  static final _preference = RegExp(r'喜欢|最爱|爱吃|爱喝|爱看|爱听|爱玩|不吃|不喝|讨厌|受不了|过敏|忌口|口味|偏爱|吃不了|喝不了|怕(?:辣|黑|冷|热|吵)');

  /// 你说“记住我不吃香菜”时没说是哪一类：按字面分一下，分不出的是“其他”。
  static String guess(String text) => _preference.hasMatch(text)
      ? preference
      : _basic.hasMatch(text)
          ? basic
          : other;

  static String normalize(Object? value) =>
      value is String && all.contains(value.trim()) ? value.trim() : other;
}

/// 你说过将来要发生的一件事（面试、考试、出差……）。
class MemoryEvent {
  const MemoryEvent({
    required this.id,
    required this.text,
    required this.date,
    this.part = '',
    this.createdMs = 0,
    this.cheeredMs = 0,
    this.askedMs = 0,
  });

  final String id;

  /// 是什么事，例如“面试”
  final String text;

  /// 哪一天，`yyyy-MM-dd`
  final String date;

  /// 一天里的什么时候：`morning` / `afternoon` / `evening`，不知道就是空串
  final String part;
  final int createdMs;

  /// 事前关心过的时间（毫秒），没有是 0
  final int cheeredMs;

  /// 事后问过结果的时间（毫秒），没有是 0
  final int askedMs;

  static const parts = ['morning', 'afternoon', 'evening'];

  DateTime? get day {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(date);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final dayOfMonth = int.parse(match.group(3)!);
    final value = DateTime(year, month, dayOfMonth);
    // 2 月 30 日这种会被进位成别的日子，算无效
    return value.month == month && value.day == dayOfMonth ? value : null;
  }

  /// 这件事大概几点开始、几点算结束（不知道时段就按一整个白天算）。
  ({DateTime start, DateTime end})? get window {
    final base = day;
    if (base == null) return null;
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(base.year, base.month, base.day, hour, minute);
    return switch (part) {
      'morning' => (start: at(9), end: at(12, 30)),
      'afternoon' => (start: at(14), end: at(18, 30)),
      'evening' => (start: at(19), end: at(22)),
      _ => (start: at(12), end: at(19)),
    };
  }

  MemoryEvent copyWith({int? cheeredMs, int? askedMs}) => MemoryEvent(
        id: id,
        text: text,
        date: date,
        part: part,
        createdMs: createdMs,
        cheeredMs: cheeredMs ?? this.cheeredMs,
        askedMs: askedMs ?? this.askedMs,
      );

  static MemoryEvent? fromRaw(Object? raw, int index) {
    if (raw is! Map) return null;
    final text = raw['text'];
    final date = raw['date'];
    if (text is! String || text.trim().isEmpty || date is! String) return null;
    final id = raw['id'];
    final part = raw['part'];
    int number(String key) => raw[key] is int ? raw[key] as int : 0;
    final event = MemoryEvent(
      id: id is String && id.isNotEmpty ? id : 'e$index',
      text: text.trim(),
      date: date.trim(),
      part: part is String && parts.contains(part) ? part : '',
      createdMs: number('created'),
      cheeredMs: number('cheered'),
      askedMs: number('asked'),
    );
    return event.day == null ? null : event;
  }

  Map<String, Object> toMap() => {
        'id': id,
        'text': text,
        'date': date,
        'part': part,
        'created': createdMs,
        'cheered': cheeredMs,
        'asked': askedMs,
      };
}

/// 现在该对一件事做什么：事前关心一句，还是事后问问结果。
enum EventPhase { cheer, ask }

/// 她对某个角色下这段关系的长期记忆。
class CompanionMemory {
  const CompanionMemory({
    this.summary = '',
    this.facts = const [],
    this.events = const [],
    this.diary = const {},
    this.cursorMs = 0,
  });

  /// 关系与近况的摘要
  final String summary;

  /// 关于用户的稳定事实
  final List<MemoryFact> facts;

  /// 你说过将来要发生的事
  final List<MemoryEvent> events;

  /// 每天一句的日记，键为 `yyyy-MM-dd`
  final Map<String, String> diary;

  /// 已经整理进记忆的最后一条消息的时间戳（毫秒）
  final int cursorMs;

  bool get isEmpty =>
      summary.isEmpty && facts.isEmpty && events.isEmpty && diary.isEmpty;

  /// 只要事实的文字（不带分类、时间）
  List<String> get factTexts => [for (final fact in facts) fact.text];

  CompanionMemory copyWith({
    String? summary,
    List<MemoryFact>? facts,
    List<MemoryEvent>? events,
    Map<String, String>? diary,
    int? cursorMs,
  }) =>
      CompanionMemory(
        summary: summary ?? this.summary,
        facts: facts ?? this.facts,
        events: events ?? this.events,
        diary: diary ?? this.diary,
        cursorMs: cursorMs ?? this.cursorMs,
      );

  factory CompanionMemory.fromMap(Object? raw) {
    if (raw is! Map) return const CompanionMemory();
    final diary = <String, String>{};
    final rawDiary = raw['diary'];
    if (rawDiary is Map) {
      rawDiary.forEach((key, value) {
        if (key is String && value is String) diary[key] = value;
      });
    }
    final rawFacts = raw['facts'];
    final rawEvents = raw['events'];
    return CompanionMemory(
      summary: raw['summary'] is String ? raw['summary'] as String : '',
      facts: rawFacts is List
          ? [
              for (var i = 0; i < rawFacts.length; i++)
                if (MemoryFact.fromRaw(rawFacts[i], i) case final fact?) fact,
            ]
          : const [],
      events: rawEvents is List
          ? [
              for (var i = 0; i < rawEvents.length; i++)
                if (MemoryEvent.fromRaw(rawEvents[i], i) case final event?)
                  event,
            ]
          : const [],
      diary: diary,
      cursorMs: raw['cursor'] is int ? raw['cursor'] as int : 0,
    );
  }

  Map<String, Object> toMap() => {
        'summary': summary,
        'facts': [for (final fact in facts) fact.toMap()],
        'events': [for (final event in events) event.toMap()],
        'diary': diary,
        'cursor': cursorMs,
      };
}

/// 别的角色知道的一件事：[from] 是记着它的角色。
typedef SharedFact = ({MemoryFact fact, String from});

/// 把一段提示词交给模型、拿回 JSON 文本。由调用方接到当前的对话模型上。
typedef JsonCompleter = Future<String> Function(String system, String user);

/// 长期记忆：对话攒够一批后，在后台让模型把旧对话压成“摘要 + 事实 + 日记”，
/// 之后每次聊天都把它放进提示词，她就能记得窗口之外的事。
///
/// 另外两条不用等攒够一批的路：你说“记住……”时当场记下；你提到将来要发生的事
/// （“周五面试”）时当场记进日程，到时候她会关心、会问结果。
class MemoryService {
  MemoryService(this._storage, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final StorageService _storage;
  final DateTime Function() _clock;
  final Set<String> _running = {};

  /// 上一次整理失败的时间：隔 [retryAfter] 再试，别每说一句话都白问一次模型
  final Map<String, DateTime> _failedAt = {};
  static const retryAfter = Duration(minutes: 5);

  /// 清除过几次（见 [maybeConsolidate]）
  final Map<String, int> _clears = {};
  int _serial = 0;

  /// 攒够多少条未整理的消息才整理一次
  static const batchThreshold = 24;

  /// 最近这么多条留在对话窗口里，不急着整理
  static const keepRecent = 8;

  /// 模型整理出来的事实最多留这么多条（你让她记的不占这个数）
  static const maxAutoFacts = 200;

  /// 你让她记的事最多留这么多条，再多就把最早的挤掉
  static const maxPinnedFacts = 200;
  static const _fullRenderLimit = 24;
  static const _maxEvents = 20;
  static const _maxDiaryDays = 14;

  static String _key(String characterId) => 'companion_memory_v1:$characterId';

  CompanionMemory load(String characterId) =>
      CompanionMemory.fromMap(_storage.getSetting<dynamic>(_key(characterId)));

  Future<void> _save(String characterId, CompanionMemory memory) =>
      _storage.setSetting(_key(characterId), memory.toMap());

  Future<void> clear(String characterId) {
    _clears.update(characterId, (n) => n + 1, ifAbsent: () => 1);
    return _storage.setSetting(_key(characterId), const <String, Object>{});
  }

  String _newId(String prefix) =>
      '$prefix${_clock().millisecondsSinceEpoch}_${_serial++}';

  static String dateKey(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  static String _monthDay(int ms) {
    final time = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${time.month}月${time.day}日';
  }

  /// 比较两句话是不是同一件事时用：去掉标点和空白。
  static String _plain(String text) =>
      text.replaceAll(RegExp(r'[\s，。！？、,.!?~～…“”"：:；;]'), '');

  // ---------------------------------------------------------------- 角色之间共用的

  static const _shareKey = 'companion_share_profile';

  /// 你的基本情况和喜好，告诉一个角色，别的角色也知道。只共用这两类，聊过什么各记各的。
  bool get sharing => _storage.getSetting<dynamic>(_shareKey) != false;
  Future<void> setSharing(bool on) => _storage.setSetting(_shareKey, on);

  /// 只有这两类会共用
  static const sharedCategories = {
    MemoryCategories.basic,
    MemoryCategories.preference
  };
  static const _maxShared = 60;

  /// 说的是你和某个角色之间的事：别的角色不该知道。
  static final _between =
      RegExp(r'[你她]|女友|女朋友|对象|情侣|恋爱|恋人|在一起|表白|暧昧|亲密|吃醋');

  /// 以前说“记住……”记下的都在“其他”里：按字面看是基本情况、喜好的也算
  static bool _shareable(MemoryFact fact) =>
      sharedCategories.contains(fact.category) ||
      fact.category == MemoryCategories.other &&
          sharedCategories.contains(MemoryCategories.guess(fact.text));

  List<String> _characterIds() =>
      [for (final character in _storage.getAllCharacters()) character.id];

  /// 别的角色知道、[characterId] 自己没记过的那些事，新的在前。
  /// 只在用的时候现取，不会抄一份过去：在哪边改了、删了，这边马上跟着变。
  List<SharedFact> sharedFacts(String characterId) {
    if (!sharing) return const [];
    try {
      final characters = _storage.getAllCharacters();
      final names = {
        for (final character in characters) ...[
          character.name.trim(),
          ...CharacterNames.callsOf(character)
        ]
      }..removeWhere((name) => name.length < 2);
      final seen = {
        for (final fact in load(characterId).facts) _plain(fact.text)
      };
      final all = <SharedFact>[
        for (final character in characters)
          if (character.id != characterId)
            for (final fact in load(character.id).facts)
              if (_shareable(fact) &&
                  !_between.hasMatch(fact.text) &&
                  !names.any(fact.text.contains))
                (fact: fact, from: character.id),
      ]..sort((a, b) => b.fact.createdMs.compareTo(a.fact.createdMs));
      return [
        for (final item in all)
          if (seen.add(_plain(item.fact.text))) item
      ].take(_maxShared).toList();
    } catch (error) {
      debugPrint('[Memory] shared facts unavailable: $error');
      return const [];
    }
  }

  /// 你改了、删了一件共用的事：别的角色记着一模一样的，也跟着改、跟着删。
  Future<void> _changeElsewhere(
      String characterId, MemoryFact? old, String? text) async {
    if (old == null ||
        !sharing ||
        !_shareable(old) ||
        text != null && _plain(text) == _plain(old.text)) {
      return;
    }
    final plain = _plain(old.text);
    for (final id in _characterIds()) {
      if (id == characterId) continue;
      final memory = load(id);
      bool same(MemoryFact fact) =>
          _shareable(fact) && _plain(fact.text) == plain;
      if (!memory.facts.any(same)) continue;
      await _save(
          id,
          memory.copyWith(facts: [
            for (final fact in memory.facts)
              if (!same(fact))
                fact
              else if (text != null)
                fact.copyWith(
                    text: text, createdMs: _clock().millisecondsSinceEpoch)
          ]));
    }
  }

  // ---------------------------------------------------------------- 看和改

  /// 记下一件事（你说“记住……”或在设置里手动加）。已经记过同一句就不重复记。
  Future<MemoryFact?> remember(String characterId, String text,
      {String category = MemoryCategories.other}) async {
    final clean = text.trim();
    if (clean.isEmpty) return null;
    final memory = load(characterId);
    final plain = _plain(clean);
    for (final fact in memory.facts) {
      if (_plain(fact.text) == plain) {
        if (!fact.pinned) {
          await _save(
              characterId,
              memory.copyWith(facts: [
                for (final other in memory.facts)
                  identical(other, fact) ? fact.copyWith(pinned: true) : other,
              ]));
        }
        return fact;
      }
    }
    final fact = MemoryFact(
      id: _newId('f'),
      text: clean,
      category: MemoryCategories.normalize(category),
      createdMs: _clock().millisecondsSinceEpoch,
      pinned: true,
    );
    final facts = [...memory.facts, fact];
    // 你让她记的太多时，挤掉最早的那条
    final pinned = facts.where((f) => f.pinned).toList();
    if (pinned.length > maxPinnedFacts) facts.remove(pinned.first);
    await _save(characterId, memory.copyWith(facts: facts));
    return fact;
  }

  /// 改一条事实的文字或分类。改过的算你认可的，整理时不会再被改写。
  Future<void> updateFact(String characterId, String id,
      {String? text, String? category}) async {
    final memory = load(characterId);
    final clean = text?.trim();
    if (clean != null && clean.isEmpty) return deleteFact(characterId, id);
    final old = memory.facts.where((fact) => fact.id == id).firstOrNull;
    // 说法变了，记下的时间也跟着变：和别处旧的说法对不上时，以新的为准
    final changed =
        old != null && clean != null && _plain(clean) != _plain(old.text);
    await _save(
        characterId,
        memory.copyWith(facts: [
          for (final fact in memory.facts)
            fact.id == id
                ? fact.copyWith(
                    text: clean,
                    category:
                        category == null ? null : MemoryCategories.normalize(category),
                    createdMs:
                        changed ? _clock().millisecondsSinceEpoch : null,
                    pinned: true)
                : fact,
        ]));
    if (changed) await _changeElsewhere(characterId, old, clean);
  }

  Future<void> deleteFact(String characterId, String id) async {
    final memory = load(characterId);
    await _save(characterId,
        memory.copyWith(facts: [
          for (final fact in memory.facts)
            if (fact.id != id) fact,
        ]));
    await _changeElsewhere(characterId,
        memory.facts.where((fact) => fact.id == id).firstOrNull, null);
  }

  Future<void> updateSummary(String characterId, String summary) async {
    await _save(
        characterId, load(characterId).copyWith(summary: summary.trim()));
  }

  Future<void> deleteEvent(String characterId, String id) async {
    final memory = load(characterId);
    await _save(characterId,
        memory.copyWith(events: [
          for (final event in memory.events)
            if (event.id != id) event,
        ]));
  }

  /// 添加一条提醒/日程事项。
  Future<void> addEvent(
    String characterId, {
    required String text,
    String? date,
    String part = '',
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final now = _clock();
    final targetDate = (date != null && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date))
        ? date
        : dateKey(now);
    final validPart = MemoryEvent.parts.contains(part) ? part : '';
    final memory = load(characterId);
    final event = MemoryEvent(
      id: 'ev_${now.millisecondsSinceEpoch}',
      text: trimmed,
      date: targetDate,
      part: validPart,
      createdMs: now.millisecondsSinceEpoch,
    );
    await _save(characterId, memory.copyWith(events: [...memory.events, event]));
  }

  /// 在今天写入或更新一句日记随笔。
  Future<void> writeDiaryNote(String characterId, String note) async {
    final trimmed = note.trim();
    if (trimmed.isEmpty) return;
    final memory = load(characterId);
    final today = dateKey(_clock());
    final nextDiary = Map<String, String>.from(memory.diary);
    nextDiary[today] = trimmed;
    await _save(characterId, memory.copyWith(diary: nextDiary));
  }

  // ---------------------------------------------------------------- “记住……”

  /// “记住 / 记一下 / 别忘了”后面跟着要记的内容。后面是“了、吗、啦”这些就不是在让她记
  /// （“我记住了”“你记住了吗”）。
  static final _rememberAsk = RegExp(
      r'(?<![没不])(?:记住|记好|记着|记一下|记下来|记下|要记得|别忘了|不要忘了|别忘记|不要忘记)'
      // “记好了，……”是在交代事情；“记住了吗”“我记住了”不是
      r'(?:了(?=[，,：:\s]))?(?![了吗啦哦呀嘛过得的])[：:，,\s]*(.+)$');

  /// 这句话是不是在让她记住什么；是的话返回要记的内容，否则返回 null。
  static String? rememberRequest(String userText) {
    final text = userText.trim();
    if (text.length > 120) return null;
    final match = _rememberAsk.firstMatch(text);
    if (match == null) return null;
    // “记住”前面这半句的主语是“我”、又没提到“你”：是你自己要记（“我会记住你的”），不是让她记
    final clause =
        text.substring(0, match.start).split(RegExp(r'[，,。！!？?\s]')).last;
    if (clause.contains('我') &&
        !RegExp(r'你|帮我|给我|替我').hasMatch(clause)) {
      return null;
    }
    var content = match.group(1)!.trim();
    content = content.replaceAll(RegExp(r'[。！!～~\s]+$'), '');
    // “记住哦”“记住啊”这种后面没有内容
    if (_plain(content).length < 2) return null;
    // 在问她记不记得，不是让她记
    if (RegExp(r'[吗么][？?]?$|没有[？?]?$').hasMatch(content)) return null;
    return content;
  }

  /// 你让她记住一件事之后，补给她的说明（放进这一轮的提示词）。
  static String rememberedNote(String content) => '=== 我让你记住一件事 ===\n'
      '我刚才让你记住：「$content」。你已经记下了，以后都会记得。'
      '自然地答应一声就好，不要把内容原样复述一遍。';

  // ---------------------------------------------------------------- 要发生的事

  /// 提到将来某个时间的说法。只用来判断“要不要让模型看一眼这句话里有没有日程”。
  static final _futureWords = RegExp(
      r'明天|明早|明晚|后天|大后天|今晚|今天下午|今天晚上'
      r'|周[一二三四五六日天末]|星期[一二三四五六日天]|礼拜[一二三四五六日天]|下周|下星期|下礼拜|这周|本周'
      r'|下个月|月底|月初|过几天|过两天|\d{1,2}\s*月\s*\d{1,2}|\d{1,2}\s*[号日]');

  /// 这句话里有没有提到将来的时间。
  static bool mentionsFuture(String text) => _futureWords.hasMatch(text);

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  /// 让模型看看你这句话里有没有“将来要发生在你身上的事”，有就记进日程。
  /// 只在这句话提到了将来的时间时才问模型。返回新记下的事。
  Future<List<MemoryEvent>> noteEvents({
    required String characterId,
    required String userText,
    String previousLine = '',
    required JsonCompleter complete,
  }) async {
    final text = userText.trim();
    if (text.isEmpty || text.length > 300 || !mentionsFuture(text)) {
      return const [];
    }
    final now = _clock();
    final prompt = StringBuffer()
      ..writeln('今天是 ${dateKey(now)}，星期${_weekdays[now.weekday - 1]}，'
          '现在 ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}。');
    if (previousLine.trim().isNotEmpty) {
      prompt.writeln('上一句对方说的是：${previousLine.trim()}');
    }
    prompt
      ..writeln('我说：$text')
      ..writeln()
      ..writeln('从“我说”的这句话里找出将来要发生在我身上、到时候值得关心一句或问问结果的事'
          '（面试、考试、出差、旅行、约会、看病、体检、比赛、演出、搬家、交付、答辩、见重要的人这类）。')
      ..writeln('不算：要交的作业、报告、论文（另外记着）；已经发生过的事；每天都做的日常（吃饭、睡觉、上班、下班）；没说哪天的；只是随口的设想。')
      ..writeln('只输出 JSON：{"events": [{"what": "不超过12个字，说清是什么事", '
          '"date": "YYYY-MM-DD", "part": "morning / afternoon / evening，没说就留空"}]}')
      ..writeln('没有就输出 {"events": []}。日期要换算成具体的年月日。');
    try {
      final raw = await complete(
          '你在帮一个陪伴角色记下用户接下来的日程。只根据原话，不要编造。只输出 JSON。',
          prompt.toString());
      final parsed = _parseJson(raw);
      final list = parsed?['events'];
      if (list is! List) return const [];
      final today = DateTime(now.year, now.month, now.day);
      final memory = load(characterId);
      final events = [...memory.events];
      final added = <MemoryEvent>[];
      for (final item in list) {
        if (item is! Map) continue;
        final what = item['what'];
        final date = item['date'];
        if (what is! String || date is! String) continue;
        final part = item['part'];
        final event = MemoryEvent(
          id: _newId('e'),
          text: what.trim(),
          date: date.trim(),
          part: part is String && MemoryEvent.parts.contains(part.trim())
              ? part.trim()
              : '',
          createdMs: now.millisecondsSinceEpoch,
        );
        final day = event.day;
        // 只记今天到一年之内的事
        if (event.text.isEmpty ||
            day == null ||
            day.isBefore(today) ||
            day.difference(today).inDays > 366) {
          continue;
        }
        // 同一天的同一件事不重复记
        final plain = _plain(event.text);
        if (events.any((e) =>
            e.date == event.date &&
            (_plain(e.text).contains(plain) || plain.contains(_plain(e.text))))) {
          continue;
        }
        events.add(event);
        added.add(event);
      }
      if (added.isEmpty) return const [];
      events.sort((a, b) => a.date.compareTo(b.date));
      while (events.length > _maxEvents) {
        events.removeAt(0);
      }
      await _save(characterId, memory.copyWith(events: events));
      return added;
    } catch (error) {
      debugPrint('[Memory] note events failed: $error');
      return const [];
    }
  }

  /// 这件事现在该做什么：事前关心（前一晚到开始之前）、事后问结果（结束后三天内），
  /// 都做过或者不在这两段时间里返回 null。
  static EventPhase? phaseOf(MemoryEvent event, DateTime now) {
    final window = event.window;
    if (window == null) return null;
    final dayBefore = window.start.subtract(const Duration(days: 1));
    final cheerFrom =
        DateTime(dayBefore.year, dayBefore.month, dayBefore.day, 20);
    if (event.askedMs == 0 &&
        !now.isBefore(window.end) &&
        now.difference(window.end) <= const Duration(days: 3)) {
      return EventPhase.ask;
    }
    if (event.cheeredMs == 0 &&
        event.askedMs == 0 &&
        !now.isBefore(cheerFrom) &&
        now.isBefore(window.start)) {
      return EventPhase.cheer;
    }
    return null;
  }

  /// 现在最该提的那件事：先问已经过去的，再关心快到的。没有返回 null。
  ({MemoryEvent event, EventPhase phase})? dueEvent(String characterId,
      [DateTime? at]) {
    final now = at ?? _clock();
    ({MemoryEvent event, EventPhase phase})? cheer;
    for (final event in load(characterId).events) {
      final phase = phaseOf(event, now);
      if (phase == EventPhase.ask) {
        return (event: event, phase: EventPhase.ask);
      }
      if (phase == EventPhase.cheer) {
        cheer ??= (event: event, phase: EventPhase.cheer);
      }
    }
    return cheer;
  }

  /// 记下“这件事已经关心过 / 问过了”。
  Future<void> markEvent(String characterId, String id, EventPhase phase) async {
    final memory = load(characterId);
    final stamp = _clock().millisecondsSinceEpoch;
    await _save(
        characterId,
        memory.copyWith(events: [
          for (final event in memory.events)
            event.id == id
                ? (phase == EventPhase.ask
                    ? event.copyWith(askedMs: stamp)
                    : event.copyWith(cheeredMs: stamp))
                : event,
        ]));
  }

  /// 她刚说的这句话里提到了哪件该提的事，就记成已经提过，免得之后再主动问一遍。
  Future<void> markMentioned(String characterId, String reply) async {
    final now = _clock();
    final plainReply = _plain(reply);
    if (plainReply.isEmpty) return;
    for (final event in load(characterId).events) {
      final phase = phaseOf(event, now);
      if (phase == null) continue;
      final words = _plain(event.text);
      var hit = words.length <= 2 && plainReply.contains(words);
      for (var i = 0; !hit && i + 2 <= words.length; i++) {
        hit = plainReply.contains(words.substring(i, i + 2));
      }
      if (hit) await markEvent(characterId, event.id, phase);
    }
  }

  /// 清掉过期的事：问过结果的过一天就清，没问过的过四天也清。
  Future<void> pruneEvents(String characterId) async {
    final memory = load(characterId);
    final now = _clock();
    final kept = [
      for (final event in memory.events)
        if (event.window case final window?
            when now.difference(window.end) <=
                Duration(days: event.askedMs > 0 ? 1 : 4))
          event,
    ];
    if (kept.length != memory.events.length) {
      await _save(characterId, memory.copyWith(events: kept));
    }
  }

  /// “今天下午”“后天（11月17日 周二）”这样的说法。
  static String whenText(MemoryEvent event, DateTime now) {
    final day = event.day;
    if (day == null) return event.date;
    final today = DateTime(now.year, now.month, now.day);
    final diff = day.difference(today).inDays;
    final part = switch (event.part) {
      'morning' => '上午',
      'afternoon' => '下午',
      'evening' => '晚上',
      _ => '',
    };
    final relative = switch (diff) {
      0 => '今天',
      1 => '明天',
      2 => '后天',
      -1 => '昨天',
      -2 => '前天',
      _ => diff < 0 ? '${-diff}天前' : '',
    };
    final exact = '${day.month}月${day.day}日 周${_weekdays[day.weekday - 1]}';
    if (relative.isEmpty) return '$exact$part';
    return diff.abs() <= 1 ? '$relative$part' : '$relative$part（$exact）';
  }

  /// “我说过要发生的事”这一段提示词；没有要提的事时返回空串。
  String renderEvents(String characterId, [DateTime? at]) {
    final now = at ?? _clock();
    final today = DateTime(now.year, now.month, now.day);
    final lines = <String>[];
    for (final event in load(characterId).events) {
      final window = event.window;
      final day = event.day;
      if (window == null || day == null) continue;
      final ahead = day.difference(today).inDays;
      if (ahead > 7) continue;
      final over = !now.isBefore(window.end);
      if (over && now.difference(window.end) > const Duration(days: 3)) continue;
      final note = over
          ? (event.askedMs > 0 ? '（已经过去了，你问过了）' : '（已经过去了，你还没问过我结果）')
          : '';
      lines.add('- ${whenText(event, now)}：${event.text}$note');
    }
    if (lines.isEmpty) return '';
    return '=== 我说过要发生的事 ===\n${lines.join('\n')}\n'
        '快到的事可以提前关心一句；已经过去、你还没问过的，找个合适的时机问问结果。'
        '问过了、关心过了就别反复提。';
  }

  // ---------------------------------------------------------------- 提示词

  /// 将文本切成中文 2-gram 与英文词/数字 token，供轻量相关性召回使用。
  static Set<String> _tokenize(String text) {
    final lower = text.toLowerCase();
    final tokens = <String>{};
    for (final m in RegExp(r'[a-z0-9_]{2,}').allMatches(lower)) {
      tokens.add(m.group(0)!);
    }
    final cjkOnly = lower.replaceAll(RegExp(r'[^\u4e00-\u9fff]'), '');
    for (var i = 0; i < cjkOnly.length; i++) {
      if (i + 1 < cjkOnly.length) {
        tokens.add(cjkOnly.substring(i, i + 2));
      } else if (cjkOnly.length == 1) {
        tokens.add(cjkOnly[i]);
      }
    }
    return tokens;
  }

  /// 在事实超过 [_fullRenderLimit] 条时执行“常驻画像 + 按需召回”分层筛选：
  /// 1. 常驻层：全部 [MemoryCategories.basic] + 最近 6 条 [MemoryFact.pinned]。
  /// 2. 召回层：对其余事实用当前对话 [query] 做中文 2-gram + 英文词 IDF 相似度打分取 Top-K，
  ///    外加最近记下的 4 条事实作为近期上下文。
  List<MemoryFact> selectFactsForPrompt(
    List<MemoryFact> facts, {
    String query = '',
    int maxRecall = 16,
  }) {
    if (facts.length <= _fullRenderLimit) return facts;

    final selectedIds = <String>{};
    final result = <MemoryFact>[];

    void addFact(MemoryFact fact) {
      if (selectedIds.add(fact.id)) result.add(fact);
    }

    // 常驻：基本情况全部保留
    for (final fact in facts) {
      if (fact.category == MemoryCategories.basic) addFact(fact);
    }
    // 常驻：最近 6 条你亲口让她记住的事
    final pinnedList = facts.where((f) => f.pinned).toList()
      ..sort((a, b) => b.createdMs.compareTo(a.createdMs));
    for (final fact in pinnedList.take(6)) {
      addFact(fact);
    }

    final remaining = facts.where((f) => !selectedIds.contains(f.id)).toList();
    if (remaining.isEmpty || maxRecall <= 0) return result;

    final recentReserve = math.min(4, maxRecall);
    final relevanceSlots = math.max(0, maxRecall - recentReserve);

    final queryTokens = _tokenize(query);
    if (queryTokens.isNotEmpty && relevanceSlots > 0) {
      // 计算候选文档频率，抑制“喜欢 / 平时 / 工作”等高频词干扰
      final df = <String, int>{};
      final docTokensList = <Set<String>>[];
      for (final fact in remaining) {
        final docTokens = _tokenize('${fact.category} ${fact.text}');
        docTokensList.add(docTokens);
        for (final t in docTokens) {
          df[t] = (df[t] ?? 0) + 1;
        }
      }
      final n = remaining.length;
      final scored = <({MemoryFact fact, double score})>[];
      for (var i = 0; i < remaining.length; i++) {
        final fact = remaining[i];
        final docTokens = docTokensList[i];
        var score = 0.0;
        for (final t in queryTokens) {
          if (docTokens.contains(t)) {
            final idf = math.log((n + 1) / ((df[t] ?? 0) + 1)) + 1.0;
            score += idf;
          }
        }
        if (score > 0) {
          if (fact.pinned) score *= 1.15;
          scored.add((fact: fact, score: score));
        }
      }
      scored.sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        return cmp != 0 ? cmp : b.fact.createdMs.compareTo(a.fact.createdMs);
      });
      for (final entry in scored.take(relevanceSlots)) {
        addFact(entry.fact);
      }
    }

    // 补充最近记下的事实直到占满召回预算
    final byRecency = remaining.where((f) => !selectedIds.contains(f.id)).toList()
      ..sort((a, b) => b.createdMs.compareTo(a.createdMs));
    final budgetLeft = math.max(recentReserve, maxRecall - (result.length - (facts.length - remaining.length)));
    for (final fact in byRecency.take(budgetLeft)) {
      addFact(fact);
    }
    return result;
  }

  /// 渲染成提示词片段；没有记忆时返回空串。
  String render(String characterId, {String query = '', int maxRecall = 16}) {
    final memory = load(characterId);
    final shared = selectFactsForPrompt(
        [for (final item in sharedFacts(characterId)) item.fact],
        query: query,
        maxRecall: 8);
    if (memory.summary.isEmpty &&
        memory.facts.isEmpty &&
        memory.diary.isEmpty &&
        shared.isEmpty) {
      return '';
    }
    final buffer = StringBuffer('=== 你记得的事（长期记忆）===\n');
    if (memory.summary.isNotEmpty) buffer.writeln(memory.summary);
    if (memory.facts.isNotEmpty) {
      final selected = selectFactsForPrompt(
        memory.facts,
        query: query,
        maxRecall: maxRecall,
      );
      buffer.writeln('关于我：');
      for (final category in MemoryCategories.all) {
        final group =
            selected.where((fact) => fact.category == category).toList();
        if (group.isEmpty) continue;
        // 旧数据没有分类，全在“其他”里：这时不必写小标题
        final onlyOther = category == MemoryCategories.other &&
            group.length == selected.length;
        if (!onlyOther) buffer.writeln('【$category】');
        for (final fact in group) {
          final notes = [
            if (fact.createdMs > 0) '${_monthDay(fact.createdMs)}记下',
            if (fact.pinned) '我特意让你记的',
          ];
          buffer.writeln(
              '- ${fact.text}${notes.isEmpty ? '' : '（${notes.join('，')}）'}');
        }
      }
    }
    if (shared.isNotEmpty) {
      buffer.writeln('我的基本情况和喜好，你也知道（不是我在你们的聊天里说的，别说“你上次跟我说过”）：');
      for (final fact in shared) {
        buffer.writeln('- ${fact.text}'
            '${fact.createdMs > 0 ? '（${_monthDay(fact.createdMs)}记下）' : ''}');
      }
      if (memory.facts.isNotEmpty) {
        buffer.writeln('和上面对不上的，以记下日期晚的为准。');
      }
    }
    if (memory.diary.isNotEmpty) {
      final days = memory.diary.keys.toList()..sort();
      final recent = days.length > 5 ? days.sublist(days.length - 5) : days;
      buffer.writeln('最近几天你的日记：');
      for (final day in recent) {
        buffer.writeln('- ${day.substring(5)}：${memory.diary[day]}');
      }
    }
    buffer.write('这些是你本来就记得的事，聊到相关话题时自然地用上，不要刻意背诵。');
    return buffer.toString();
  }

  // ---------------------------------------------------------------- 整理

  /// 未整理的消息里，这次应该整理的那一批；不够一批时返回空。
  List<Message> pendingBatch(String characterId, List<Message> messages) {
    final cursor = load(characterId).cursorMs;
    final fresh = messages
        .where((m) => m.timestamp.millisecondsSinceEpoch > cursor)
        .toList();
    if (fresh.length < batchThreshold) return const [];
    final batch = fresh.sublist(0, fresh.length - keepRecent);
    // 攒得太多（之前一直没连上网）时先整理最早的，剩下的下一轮接着来
    return batch.length > 80 ? batch.sublist(0, 80) : batch;
  }

  /// 需要时整理一次记忆。返回 true 表示记忆有更新。
  ///
  /// 只让模型写“新增、改动、删除了哪几条”，没提到的一律原样留着。原来是让它把全部
  /// 事实重写一遍：聊得久了写不下，整理从此每次都失败；写得下时它也会顺手丢掉一批。
  Future<bool> maybeConsolidate({
    required String characterId,
    required String characterName,
    required List<Message> messages,
    required JsonCompleter complete,
    String screenDigest = '',
  }) async {
    if (_running.contains(characterId)) return false;
    final failedAt = _failedAt[characterId];
    if (failedAt != null && _clock().difference(failedAt) < retryAfter) {
      return false;
    }
    final batch = pendingBatch(characterId, messages);
    if (batch.isEmpty) return false;
    final done = await _consolidate(
      characterId: characterId,
      characterName: characterName,
      batch: batch,
      complete: complete,
      screenDigest: screenDigest,
      moveCursor: true,
    );
    if (done) {
      _failedAt.remove(characterId);
    } else {
      _failedAt[characterId] = _clock();
    }
    return done;
  }

  /// 把陪学时说的话也整理进记忆。这些话不在聊天记录里，所以不挪 [CompanionMemory.cursorMs]。
  /// 正在整理别的、或者没整理成时返回 false，过一会儿再来。
  Future<bool> absorbStudyTalk({
    required String characterId,
    required String characterName,
    required List<Message> talk,
    required JsonCompleter complete,
  }) async {
    if (talk.isEmpty || _running.contains(characterId)) return false;
    return _consolidate(
      characterId: characterId,
      characterName: characterName,
      batch: talk,
      complete: complete,
      scene: '学习时',
    );
  }

  Future<bool> _consolidate({
    required String characterId,
    required String characterName,
    required List<Message> batch,
    required JsonCompleter complete,
    String screenDigest = '',
    String scene = '',
    bool moveCursor = false,
  }) async {
    _running.add(characterId);
    final clears = _clears[characterId] ?? 0;
    try {
      final memory = load(characterId);
      final pinned = memory.facts.where((fact) => fact.pinned).toList();
      final auto = memory.facts.where((fact) => !fact.pinned).toList();
      final day = dateKey(batch.last.timestamp);
      final written = memory.diary[day] ?? '';
      final transcript = batch.map((m) {
        final text = m.content.length > 200
            ? '${m.content.substring(0, 200)}…'
            : m.content;
        return '${m.isUser ? '我' : characterName}：$text';
      }).join('\n');
      final user = StringBuffer()
        ..writeln('已有的长期记忆摘要：${memory.summary.isEmpty ? '（还没有）' : memory.summary}')
        ..writeln('已知的关于我的事实：${auto.isEmpty ? '（还没有）' : ''}');
      for (var i = 0; i < auto.length; i++) {
        user.writeln('${i + 1}. [${auto[i].category}] ${auto[i].text}');
      }
      if (pinned.isNotEmpty) {
        user.writeln('我亲口让$characterName记住的（已经单独存好，不要再写和它们重复的）：'
            '${pinned.map((f) => f.text).join('；')}');
      }
      if (written.isNotEmpty) {
        user.writeln('这一天（$day）已经写过的日记：$written');
      }
      user
        ..writeln()
        ..writeln('下面是我$scene和$characterName之间新增的对话（$day）：')
        ..writeln(transcript);
      if (screenDigest.trim().isNotEmpty) {
        user
          ..writeln()
          ..writeln('今天$characterName在屏幕上看到我做的事（只当背景，最多概括成“下午在打某个游戏”这种一句话）：')
          ..writeln(screenDigest.trim());
      }
      user
        ..writeln()
        ..writeln('请更新记忆，只输出 JSON：')
        ..writeln('{"summary": "不超过300字：两个人的关系进展、最近在聊的事、我最近的状态",')
        ..writeln(' "add": [{"text": "新知道的一条关于我的稳定事实，不超过30字", '
            '"category": "${MemoryCategories.all.join(' / ')} 里选一个"}],')
        ..writeln(' "update": [{"n": 3, "text": "第 3 条现在变成了什么样", "category": "同上"}],')
        ..writeln(' "remove": [5],')
        ..writeln(' "diary": "用$characterName的口吻写一句这一天的日记，不超过60字'
            '${written.isEmpty ? '' : '；把已经写过的那句也揉进去'}"}')
        ..writeln('事实只写有变化的：没变的不用写，会原样留着。'
            '和已有的说的是同一件事就用 update，别再 add 一条；'
            'remove 只用在这次对话说明它已经不对了、或者和另一条重复的时候，拿不准就别删。没有就给空数组。')
        ..writeln('事实是喜好、习惯、长期在做的事、重要的人、基本情况。'
            '屏幕上一时看到的东西不算事实：游戏比分、余额、开着哪些窗口、画面卡顿、正在看的某个视频，'
            '这些不要写进事实，已有的这类用 remove 去掉；summary 里也只概括在做什么，不记这些细节。');

      final raw = await complete(
          '你在帮一个陪伴角色整理她的长期记忆。忠实于对话内容，不要编造没有出现过的事。只输出 JSON。',
          user.toString());
      final parsed = _parseJson(raw);
      if (parsed == null ||
          !const ['summary', 'add', 'update', 'remove', 'diary']
              .any(parsed.containsKey)) {
        return false;
      }
      // 整理期间你点了“清除长期记忆”：别把旧的又写回来
      if ((_clears[characterId] ?? 0) != clears) return false;

      // 整理期间你可能又让她记了、删了、改了几条：以存盘的最新一份为准
      final latest = load(characterId);
      final diaryLine = parsed['diary'];
      final diary = Map<String, String>.of(latest.diary);
      if (diaryLine is String && diaryLine.trim().isNotEmpty) {
        diary[day] = diaryLine.trim();
        final days = diary.keys.toList()..sort();
        for (final old in days.take(
            days.length > _maxDiaryDays ? days.length - _maxDiaryDays : 0)) {
          diary.remove(old);
        }
      }
      final summary = parsed['summary'];
      await _save(
          characterId,
          latest.copyWith(
            // 你在这期间自己改过摘要的话，留你改的
            summary: summary is String &&
                    summary.trim().isNotEmpty &&
                    latest.summary == memory.summary
                ? summary.trim()
                : latest.summary,
            facts: _applyChanges(latest.facts, auto, parsed),
            diary: diary,
            cursorMs: moveCursor
                ? batch.last.timestamp.millisecondsSinceEpoch
                : null,
          ));
      return true;
    } catch (error) {
      debugPrint('[Memory] consolidate failed: $error');
      return false;
    } finally {
      _running.remove(characterId);
    }
  }

  /// 把模型给的改动落到 [facts] 上。[numbered] 是给它看时编了号的那几条。
  List<MemoryFact> _applyChanges(List<MemoryFact> facts,
      List<MemoryFact> numbered, Map<String, dynamic> parsed) {
    final now = _clock().millisecondsSinceEpoch;
    List<dynamic> listOf(String key) =>
        parsed[key] is List ? parsed[key] as List : const [];
    MemoryFact? numberedFact(Object? n) {
      final at = n is num ? n.toInt() : int.tryParse('$n');
      return at == null || at < 1 || at > numbered.length
          ? null
          : numbered[at - 1];
    }

    ({String text, Object? category})? read(Object? item) {
      final text = item is String ? item : (item is Map ? item['text'] : null);
      if (text is! String || text.trim().isEmpty) return null;
      return (
        text: text.trim(),
        category: item is Map ? item['category'] : null
      );
    }

    // 一次最多删四分之一：模型偶尔会把一大片都当成过时的
    final limit = math.max(3, numbered.length ~/ 4);
    final removed = {
      for (final n in listOf('remove').take(limit))
        if (numberedFact(n) case final fact?) fact.id,
    };
    final updated = <String, ({String text, Object? category})>{};
    for (final item in listOf('update')) {
      final fact = item is Map ? numberedFact(item['n']) : null;
      final change = read(item);
      if (fact != null && change != null) updated[fact.id] = change;
    }

    final result = <MemoryFact>[];
    final taken = {
      for (final fact in facts)
        if (fact.pinned) _plain(fact.text)
    };
    for (final fact in facts) {
      if (fact.pinned) {
        result.add(fact);
        continue;
      }
      if (removed.contains(fact.id)) continue;
      final change = updated[fact.id];
      final next = change == null || _plain(change.text) == _plain(fact.text)
          ? fact
          : MemoryFact(
              id: fact.id,
              text: change.text,
              category: change.category == null
                  ? fact.category
                  : MemoryCategories.normalize(change.category),
              createdMs: now,
            );
      if (taken.add(_plain(next.text))) result.add(next);
    }
    for (final item in listOf('add')) {
      final added = read(item);
      if (added == null || !taken.add(_plain(added.text))) continue;
      result.add(MemoryFact(
        id: _newId('f'),
        text: added.text,
        category: MemoryCategories.normalize(added.category),
        createdMs: now,
      ));
    }
    // 太多时挤掉她自己整理的里面最早的
    final auto = result.where((fact) => !fact.pinned).toList()
      ..sort((a, b) => a.createdMs.compareTo(b.createdMs));
    final extra = {
      for (final fact in auto.take(math.max(0, auto.length - maxAutoFacts)))
        fact.id
    };
    return [
      for (final fact in result)
        if (!extra.contains(fact.id)) fact
    ];
  }

  static Map<String, dynamic>? _parseJson(String raw) {
    var text = raw
        .replaceAll(RegExp(r'```json\s*'), '')
        .replaceAll('```', '')
        .trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    text = text.substring(start, end + 1);
    try {
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}
