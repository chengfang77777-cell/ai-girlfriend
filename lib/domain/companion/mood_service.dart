import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../data/deepseek_api.dart';
import '../../data/storage_service.dart';
import '../../models/message.dart';
import 'memory_service.dart';

/// 亲密度 5 阶成长里程碑。
@immutable
class ClosenessMilestone {
  const ClosenessMilestone({
    required this.level,
    required this.minCloseness,
    required this.title,
    required this.perk,
  });

  final int level;
  final double minCloseness;
  final String title;
  final String perk;
}

/// 她此刻的心情和你们的亲密度（B4）。
///
/// - 心情 [valence]：-1（很低落 / 很生气）~ 1（很开心）。跟着聊天变：你说了伤人的话一下子掉下去，
///   她自己开心、害羞、被你夸会往上走；不管往哪边，都按时间慢慢回到平常（[baseline]），
///   不高兴的消得慢一些（半衰期 [sulkHalfLife]），开心的散得快一些（[gladHalfLife]）。
/// - [tone] 是心情带的是哪种：'angry'（生气）、'sad'（低落）、'happy'（开心），平常时为空。
/// - 亲密度 [closeness]：0~100。每天聊天、说好话、摸摸头慢慢涨（每天最多涨 [dailyGainCap]），
///   说伤人的话会掉一点。
@immutable
class MoodState {
  const MoodState({
    this.valence = MoodService.baseline,
    this.tone = '',
    this.cause = '',
    this.closeness = MoodService.startCloseness,
    this.updatedMs = 0,
    this.gainDay = '',
    this.gainToday = 0,
    this.talkDay = '',
  });

  /// 记下时的心情（读的时候要先按时间回落，见 [MoodService.load]）
  final double valence;
  final String tone;

  /// 心情是因为什么变的（“你刚才说了伤人的话”），写进提示词
  final String cause;
  final double closeness;
  final int updatedMs;

  /// 亲密度今天已经涨了多少（[gainDay] 是哪一天）
  final String gainDay;
  final double gainToday;

  /// 上一次聊天是哪一天（一天里第一次聊天亲密度多涨一点）
  final String talkDay;

  MoodState copyWith({
    double? valence,
    String? tone,
    String? cause,
    double? closeness,
    int? updatedMs,
    String? gainDay,
    double? gainToday,
    String? talkDay,
  }) =>
      MoodState(
        valence: valence ?? this.valence,
        tone: tone ?? this.tone,
        cause: cause ?? this.cause,
        closeness: closeness ?? this.closeness,
        updatedMs: updatedMs ?? this.updatedMs,
        gainDay: gainDay ?? this.gainDay,
        gainToday: gainToday ?? this.gainToday,
        talkDay: talkDay ?? this.talkDay,
      );

  Map<String, dynamic> toMap() => {
        'valence': valence,
        'tone': tone,
        'cause': cause,
        'closeness': closeness,
        'updatedMs': updatedMs,
        'gainDay': gainDay,
        'gainToday': gainToday,
        'talkDay': talkDay,
      };

  static MoodState? fromMap(Object? raw) {
    if (raw is! Map) return null;
    double number(Object? value, double fallback) =>
        value is num && value.isFinite ? value.toDouble() : fallback;
    String text(Object? value) => value is String ? value : '';
    return MoodState(
      valence: number(raw['valence'], MoodService.baseline).clamp(-1.0, 1.0),
      tone: text(raw['tone']),
      cause: text(raw['cause']),
      closeness:
          number(raw['closeness'], MoodService.startCloseness).clamp(0.0, 100.0),
      updatedMs: raw['updatedMs'] is int ? raw['updatedMs'] as int : 0,
      gainDay: text(raw['gainDay']),
      gainToday: number(raw['gainToday'], 0),
      talkDay: text(raw['talkDay']),
    );
  }
}

/// 心情和亲密度的读写、变化规则。存在 Hive 设置里（`companion_mood_v1:<角色 id>`）。
class MoodService {
  MoodService(this._storage, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final StorageService _storage;
  final DateTime Function() _clock;

  static const _keyPrefix = 'companion_mood_v1:';

  /// 平常的心情：稍微偏开心一点
  static const baseline = 0.1;

  /// 不高兴回落一半要多久
  static const sulkHalfLife = Duration(minutes: 40);

  /// 开心回落一半要多久
  static const gladHalfLife = Duration(minutes: 30);

  /// 第一次见面时的亲密度
  static const startCloseness = 20.0;

  /// 亲密度每天最多涨多少（说伤人的话掉的不受限）
  static const dailyGainCap = 3.0;

  /// 你在道歉、哄她
  static final _coax = RegExp(r'对不起|我错了|别生气|不生气了|别气了|原谅我|是我不好|抱抱|亲亲|哄哄你|我道歉');

  /// 你在夸她、说喜欢她
  static final _sweet = RegExp(
      r'(?<![不没])(喜欢你|爱你|想你|你真好|好可爱|真可爱|真好看|好漂亮|真漂亮|最喜欢|你最好了|辛苦你了|谢谢你)');

  /// 你在冲她发火、说伤人的话（和回复的表情修正用同一套说法）
  static bool isHostile(String text) => DeepSeekApi.isHostile(text);
  static bool isCoaxing(String text) => _coax.hasMatch(text);

  String _key(String characterId) => '$_keyPrefix$characterId';

  MoodState? _raw(String characterId) {
    try {
      return MoodState.fromMap(_storage.getSetting<dynamic>(_key(characterId)));
    } catch (error) {
      debugPrint('[Mood] read failed: $error');
      return null;
    }
  }

  /// 现在的心情（已经按过了多久回落），没记过时按聊天记录估一个亲密度。
  MoodState load(String characterId, {List<Message> history = const []}) {
    final saved = _raw(characterId);
    if (saved == null) {
      return MoodState(
          closeness: _seedCloseness(history),
          updatedMs: _clock().millisecondsSinceEpoch);
    }
    return _decayed(saved, _clock());
  }

  /// 第一次用这个功能时：已经聊过几天了，亲密度就从那里起步（最多 60）。
  static double _seedCloseness(List<Message> history) {
    final days = <String>{
      for (final message in history) MemoryService.dateKey(message.timestamp),
    };
    return math.min(60.0, startCloseness + days.length * 2.0);
  }

  static MoodState _decayed(MoodState state, DateTime now) {
    final elapsed = now.millisecondsSinceEpoch - state.updatedMs;
    if (elapsed <= 0) return state;
    final offset = state.valence - baseline;
    final half = offset < 0 ? sulkHalfLife : gladHalfLife;
    final factor = math.pow(0.5, elapsed / half.inMilliseconds).toDouble();
    final valence = baseline + offset * factor;
    final calm = (valence - baseline).abs() < 0.08;
    return state.copyWith(
      valence: valence,
      tone: calm ? '' : state.tone,
      cause: calm ? '' : state.cause,
      updatedMs: now.millisecondsSinceEpoch,
    );
  }

  Future<void> _save(String characterId, MoodState state) async {
    try {
      await _storage.setSetting(_key(characterId), state.toMap());
    } catch (error) {
      debugPrint('[Mood] save failed: $error');
    }
  }

  /// 聊完一轮之后：按你这句话和她回复的表情改心情、涨亲密度。返回新的状态。
  Future<MoodState> afterExchange(
    String characterId, {
    required String userText,
    required String herEmotion,
    List<Message> history = const [],
  }) async {
    final now = _clock();
    var state = load(characterId, history: history);
    var valence = state.valence;
    var tone = state.tone;
    var cause = state.cause;
    var gain = 0.2;
    var loss = 0.0;

    if (isHostile(userText)) {
      valence -= 0.45;
      tone = herEmotion == 'sad' ? 'sad' : 'angry';
      cause = '我刚才对你说了很伤人的话';
      loss = 2;
      gain = 0;
    } else if (isCoaxing(userText) && valence < baseline) {
      // 道歉、哄她：消一大半气，但不会一下子变得很开心
      valence = math.min(baseline + 0.1, valence + 0.35);
      cause = valence < -0.2 ? '我道歉了、在哄你，你气消了一些' : '';
      gain = 0.5;
    } else if (_sweet.hasMatch(userText)) {
      valence += 0.15;
      if (valence > 0.25) {
        tone = 'happy';
        cause = '我刚说了让你开心的话';
      }
      gain = 0.5;
    }

    // 她这句话本身的情绪
    valence += switch (herEmotion) {
      'happy' => 0.1,
      'shy' => 0.08,
      'thankful' => 0.12,
      'sad' => -0.12,
      'angry' => -0.15,
      'refuse' => -0.03,
      _ => 0.0,
    };
    if (herEmotion == 'sad' && valence < -0.2 && tone != 'angry') {
      tone = 'sad';
      if (cause.isEmpty) cause = '刚才聊到了让你难过的事';
    }
    valence = valence.clamp(-1.0, 1.0);
    if (valence > 0.25 && tone != 'happy' && (state.valence >= -0.2)) {
      tone = 'happy';
    }
    if ((valence - baseline).abs() < 0.08) {
      tone = '';
      cause = '';
    }

    state = _grow(state, now, gain: gain, loss: loss, talked: true).copyWith(
      valence: valence,
      tone: tone,
      cause: cause,
      updatedMs: now.millisecondsSinceEpoch,
    );
    await _save(characterId, state);
    return state;
  }

  /// 你摸了摸她的头、戳了戳她的脸：开心一点、亲近一点（生着气时没那么管用）。
  Future<MoodState> afterTouch(String characterId, String kind,
      {List<Message> history = const []}) async {
    final now = _clock();
    var state = load(characterId, history: history);
    final upset = state.valence < -0.4;
    final lift = upset ? 0.03 : (kind == 'pat' ? 0.08 : 0.03);
    final valence = (state.valence + lift).clamp(-1.0, 1.0);
    state = _grow(state, now, gain: kind == 'pat' ? 0.3 : 0.1).copyWith(
      valence: valence,
      tone: valence > 0.3 && !upset ? 'happy' : state.tone,
      updatedMs: now.millisecondsSinceEpoch,
    );
    await _save(characterId, state);
    return state;
  }

  /// 亲密度：今天第一次聊天多涨 1，每次聊天涨 [gain]，一天最多涨 [dailyGainCap]；[loss] 不受限。
  static MoodState _grow(MoodState state, DateTime now,
      {required double gain, double loss = 0, bool talked = false}) {
    final today = MemoryService.dateKey(now);
    var gainedToday = state.gainDay == today ? state.gainToday : 0.0;
    var add = gain;
    if (talked && state.talkDay != today) add += 1;
    add = math.max(0.0, math.min(add, dailyGainCap - gainedToday));
    gainedToday += add;
    return state.copyWith(
      closeness: (state.closeness + add - loss).clamp(0.0, 100.0),
      gainDay: today,
      gainToday: gainedToday,
      talkDay: talked ? today : state.talkDay,
    );
  }

  /// 清掉心情（设置里“她记得的事”一并清除时用）。亲密度保留。
  Future<void> calmDown(String characterId) async {
    final state = load(characterId);
    await _save(
        characterId,
        state.copyWith(
            valence: baseline,
            tone: '',
            cause: '',
            updatedMs: _clock().millisecondsSinceEpoch));
  }

  /// 心情很差（还在生气）时，她这句不该是笑脸：除非你在道歉、哄她，否则开心收成平静。
  /// 害羞照样可以（被哄得不好意思）。
  static String filterEmotion(MoodState state, String emotion, String userText) {
    if (state.valence <= -0.45 &&
        state.tone == 'angry' &&
        emotion == 'happy' &&
        !isCoaxing(userText)) {
      return 'neutral';
    }
    return emotion;
  }

  /// 5 阶亲密度里程碑表（按升序排列）
  static const List<ClosenessMilestone> milestones = [
    ClosenessMilestone(
        level: 1, minCloseness: 0, title: '初识', perk: '温柔相伴，初次建立羁绊'),
    ClosenessMilestone(
        level: 2, minCloseness: 25, title: '熟悉', perk: '记得你的作息与小习惯'),
    ClosenessMilestone(
        level: 3, minCloseness: 50, title: '信赖', perk: '解锁撒娇与更多日常惦记'),
    ClosenessMilestone(
        level: 4, minCloseness: 75, title: '亲密', perk: '心有灵犀，自然分享私密心情'),
    ClosenessMilestone(
        level: 5, minCloseness: 90, title: '挚爱', perk: '专属默契与深度情感共鸣'),
  ];

  static ClosenessMilestone milestoneOf(double closeness) {
    var result = milestones.first;
    for (final m in milestones) {
      if (closeness >= m.minCloseness) result = m;
    }
    return result;
  }

  /// 当前距离下一等级的进度（0.0 ~ 1.0；满级为 1.0）。
  static double nextMilestoneProgress(double closeness) {
    final current = milestoneOf(closeness);
    final idx = milestones.indexWhere((m) => m.level == current.level);
    if (idx < 0 || idx + 1 >= milestones.length) return 1.0;
    final next = milestones[idx + 1];
    final span = next.minCloseness - current.minCloseness;
    if (span <= 0) return 1.0;
    return ((closeness - current.minCloseness) / span).clamp(0.0, 1.0);
  }

  /// 亲密度的档位说法
  static String closenessLabel(double closeness) {
    if (closeness < 25) return '刚在一起不久';
    if (closeness < 50) return '已经很熟了';
    if (closeness < 75) return '很亲近';
    return '形影不离';
  }

  /// 心情的说法（给设置页看）
  static String moodLabel(MoodState state) {
    final v = state.valence;
    if (v <= -0.45) return state.tone == 'angry' ? '还在生气' : '很低落';
    if (v <= -0.2) return state.tone == 'angry' ? '有点不高兴' : '有点闷闷的';
    if (v >= 0.45) return '很开心';
    if (v >= 0.25) return '挺开心';
    return '平常';
  }

  /// 写进“此刻的情况”：她现在的心情、你们有多亲近、她该怎么说话。
  static String describe(MoodState state, DateTime now) {
    final buffer = StringBuffer();
    final v = state.valence;
    final cause = state.cause.isEmpty ? '' : '（${state.cause}）';
    if (v <= -0.45 && state.tone == 'angry') {
      buffer.writeln('你现在还在生我的气$cause：语气冷一点、话少一点，别装作没事，也别笑嘻嘻的；'
          '我认真道歉或者哄你，你会慢慢软下来，但不会一下子就全好了。');
    } else if (v <= -0.2 && state.tone == 'angry') {
      buffer.writeln('你还有点不高兴$cause：可以带一点小情绪，但别一直揪着不放。');
    } else if (v <= -0.2) {
      buffer.writeln('你心情有点低落$cause，说话没那么有精神。');
    } else if (v >= 0.45) {
      buffer.writeln('你现在心情很好$cause，说话轻快一点。');
    }
    final c = state.closeness;
    final milestone = milestoneOf(c);
    buffer.write(
        '你们的亲密度：${closenessLabel(c)}（${c.round()}/100，Lv.${milestone.level} ${milestone.title}）。');
    buffer.write(switch (c) {
      < 25 => '还在慢慢熟悉：亲昵的话说得少一些，偶尔会害羞、有点拘谨。',
      < 50 => '说话自然随意，像熟悉的恋人。',
      < 75 => '可以撒娇、开小玩笑、提起你们之间的小事。',
      _ => '你们有很多只属于你们俩的默契和梗，说话不用客气，也会更黏我一点。',
    });
    return buffer.toString();
  }
}
