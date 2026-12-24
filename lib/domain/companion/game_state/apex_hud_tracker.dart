import '../../../data/desktop_bridge.dart';
import 'game_state_models.dart';

/// 从 Apex Legends 英文（兼顾中文）局部 OCR 提取出的结构化字段。
class ApexOcrStats {
  const ApexOcrStats({
    this.squadsLeft,
    this.playersLeft,
    this.kills,
    this.assists,
    this.damage,
    this.killFeedLine = '',
    this.bannerKind = ApexBannerKind.none,
    this.bannerText = '',
  });

  final int? squadsLeft;
  final int? playersLeft;
  final int? kills;
  final int? assists;
  final int? damage;
  final String killFeedLine;
  final ApexBannerKind bannerKind;
  final String bannerText;
}

enum ApexBannerKind {
  none,
  champion,
  squadEliminated,
  knockedDown,
  killLeader,
  ringClosing,
}

/// 纯函数解析器：适配 1920x1200 (16:10) 及 16:9 英文 Apex Legends HUD OCR 文本。
class ApexHudParser {
  ApexHudParser._();

  static final _squadsRe = RegExp(
    r'(?:(\d{1,2})\s*(?:SQUADS?\s*LEFT|SQUADS?|剩余小队|小队)|(?:SQUADS?\s*LEFT|SQUADS?|剩余小队)\s*[:：]?\s*(\d{1,2}))',
    caseSensitive: false,
  );
  static final _playersRe = RegExp(
    r'(?:(\d{1,2})\s*(?:PLAYERS?\s*LEFT|PLAYERS?|剩余人数)|(?:PLAYERS?\s*LEFT|PLAYERS?|剩余人数)\s*[:：]?\s*(\d{1,2}))',
    caseSensitive: false,
  );
  static final _killsRe = RegExp(
    r'(?:KILLS?|击杀)\s*[:：]?\s*(\d{1,2})\b',
    caseSensitive: false,
  );
  static final _assistsRe = RegExp(
    r'(?:ASSISTS?|助攻)\s*[:：]?\s*(\d{1,2})\b',
    caseSensitive: false,
  );
  static final _damageRe = RegExp(
    r'(?:DAMAGE|DMG|伤害)\s*[:：]?\s*(\d{1,2},?\d{3}|\d{1,4})\b',
    caseSensitive: false,
  );
  static final _killFeedRe = RegExp(
    r'(?:KNOCKED\s*DOWN|ELIMINATED|SQUAD\s*WIPED|KILL\s*LEADER|BLEEDING\s*OUT|击倒|淘汰|全灭)',
    caseSensitive: false,
  );

  // 英文版顶部紧凑状态行：图标往往被 OCR 忽略，直接留下形如 "7  19  3  1  845" 或 "7 19 | 3 1 1,240" 的数字序列
  static final _compactStatsRowRe = RegExp(
    r'^\s*(\d{1,2})\s+(\d{1,2})\s+(\d{1,2})(?:\s+(\d{1,2}))?(?:\s+(\d{1,2},?\d{3}|\d{2,4}))?\s*$',
  );

  static int? _parseInt(String? s) {
    if (s == null || s.isEmpty) return null;
    return int.tryParse(s.replaceAll(',', '').trim());
  }

  /// 解析右上角区域（Squads Left / Players / Kills / Assists / Damage / Kill Feed）。
  static ApexOcrStats parseTopRight(String raw) {
    if (raw.trim().isEmpty) return const ApexOcrStats();
    final normalized = raw.replaceAll('|', ' ').replaceAll('\r', '');
    final lines = normalized
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    int? squads;
    int? players;
    int? kills;
    int? assists;
    int? damage;
    var killFeed = '';

    final mSquads = _squadsRe.firstMatch(normalized);
    if (mSquads != null) {
      final v = _parseInt(mSquads.group(1) ?? mSquads.group(2));
      if (v != null && v >= 1 && v <= 20) squads = v;
    }

    final mPlayers = _playersRe.firstMatch(normalized);
    if (mPlayers != null) {
      final v = _parseInt(mPlayers.group(1) ?? mPlayers.group(2));
      if (v != null && v >= 1 && v <= 60) players = v;
    }

    final mKills = _killsRe.firstMatch(normalized);
    if (mKills != null) {
      final v = _parseInt(mKills.group(1));
      if (v != null && v >= 0 && v <= 35) kills = v;
    }

    final mAssists = _assistsRe.firstMatch(normalized);
    if (mAssists != null) {
      final v = _parseInt(mAssists.group(1));
      if (v != null && v >= 0 && v <= 35) assists = v;
    }

    final mDamage = _damageRe.firstMatch(normalized);
    if (mDamage != null) {
      final v = _parseInt(mDamage.group(1));
      if (v != null && v >= 0 && v <= 15000) damage = v;
    }

    // 针对英文 Apex 顶部纯数字图标栏（头两行）兜底解析：
    // 典型排列：SquadsLeft(1..20), PlayersLeft(1..60), Kills(0..35), [Assists(0..35)], [Damage(0..12000)]
    if (squads == null && kills == null && lines.isNotEmpty) {
      for (final line in lines.take(2)) {
        final compact = _compactStatsRowRe.firstMatch(line);
        if (compact == null) continue;
        final n1 = _parseInt(compact.group(1));
        final n2 = _parseInt(compact.group(2));
        final n3 = _parseInt(compact.group(3));
        final n4 = _parseInt(compact.group(4));
        final n5 = _parseInt(compact.group(5));
        if (n1 != null &&
            n2 != null &&
            n1 >= 1 &&
            n1 <= 20 &&
            n2 >= n1 &&
            n2 <= 60) {
          squads = n1;
          players = n2;
          if (n3 != null && n3 <= 35) kills = n3;
          if (n4 != null && n4 <= 35) assists = n4;
          if (n5 != null && n5 <= 15000) damage = n5;
          break;
        }
      }
    }

    for (final line in lines) {
      if (_killFeedRe.hasMatch(line)) {
        killFeed = line.length > 72 ? '${line.substring(0, 72)}…' : line;
        break;
      }
    }

    return ApexOcrStats(
      squadsLeft: squads,
      playersLeft: players,
      kills: kills,
      assists: assists,
      damage: damage,
      killFeedLine: killFeed,
    );
  }

  /// 解析屏幕中上方横幅（Champion / Squad Eliminated / Knocked Down / Ring Closing）。
  static ({ApexBannerKind kind, String text}) parseCenter(String raw) {
    final text = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return (kind: ApexBannerKind.none, text: '');
    final upper = text.toUpperCase();

    // 开局会介绍上一局的“冠军小队”，不能见到“冠军”就当成我们赢了
    if (upper.contains('YOU ARE THE APEX CHAMPION') ||
        text.contains('你是捍卫者') ||
        RegExp(r'你们?[是已]\S{0,4}冠军').hasMatch(text)) {
      return (kind: ApexBannerKind.champion, text: 'YOU ARE THE APEX CHAMPIONS');
    }
    if (upper.contains('SQUAD ELIMINATED') ||
        upper.contains('MATCH SUMMARY') ||
        text.contains('小队已被淘汰')) {
      return (kind: ApexBannerKind.squadEliminated, text: 'SQUAD ELIMINATED');
    }
    // 单独的“KNOCKED DOWN 某某”是我击倒了别人
    if (upper.contains('YOU WERE KNOCKED') ||
        upper.contains('YOU HAVE BEEN KNOCKED') ||
        text.contains('你已被击倒')) {
      return (kind: ApexBannerKind.knockedDown, text: 'KNOCKED DOWN');
    }
    if (upper.contains('NEW KILL LEADER') ||
        upper.contains('YOU ARE THE NEW KILL LEADER')) {
      return (kind: ApexBannerKind.killLeader, text: 'NEW KILL LEADER');
    }
    final roundMatch = RegExp(
      r'(ROUND\s*\d+\s*(?:RING\s*CLOSING|BEGINS)?|FINAL\s*RING|RING\s*CLOSING)',
      caseSensitive: false,
    ).firstMatch(upper);
    if (roundMatch != null) {
      return (
        kind: ApexBannerKind.ringClosing,
        text: roundMatch.group(0)!.trim(),
      );
    }
    return (kind: ApexBannerKind.none, text: '');
  }
}

/// Apex Legends 专属 100% EAC 安全外置状态机（纯 DXGI 像素 + 本地 en-US OCR）。
class ApexHudTracker {
  ApexHudTracker({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  static const Set<String> processes = {
    'r5apex.exe',
    'r5apex_dx12.exe',
  };

  static bool matchesProcess(String process) =>
      processes.contains(process.trim().toLowerCase());

  int? _lastHp;
  DateTime? _lastHurtAt;
  int? _lastShield;
  String _lastShieldTier = 'none';
  bool _lastKnocked = false;
  int? _squadsLeft;
  int? _playersLeft;
  int? _kills;
  int? _assists;
  int? _damage;
  String _lastKillFeed = '';
  String _phaseLabel = '';
  final Map<GameEventKind, DateTime> _cooldowns = {};
  GameLiveState? _state;

  GameLiveState? get state => _state;

  void reset() {
    _lastHp = null;
    _lastShield = null;
    _lastShieldTier = 'none';
    _lastKnocked = false;
    _squadsLeft = null;
    _playersLeft = null;
    _kills = null;
    _assists = null;
    _damage = null;
    _lastKillFeed = '';
    _phaseLabel = '';
    _state = null;
  }

  bool _canEmit(GameEventKind kind, DateTime now, Duration cooldown) {
    final prev = _cooldowns[kind];
    if (prev != null && now.difference(prev) < cooldown) return false;
    _cooldowns[kind] = now;
    return true;
  }

  /// 这一帧会不会改变战况：会的话先别信，再截一帧对一对（见 [agrees]）。
  bool suspects(ApexHudSnapshot snap) {
    final banner = ApexHudParser.parseCenter(snap.centerOcr).kind;
    if (banner == ApexBannerKind.champion ||
        banner == ApexBannerKind.squadEliminated ||
        banner == ApexBannerKind.knockedDown) {
      return true;
    }
    final tr = ApexHudParser.parseTopRight(snap.topRightOcr);
    bool changed(int? next, int? prev) =>
        next != null && prev != null && next != prev;
    if (changed(tr.kills, _kills) ||
        changed(tr.squadsLeft, _squadsLeft) ||
        changed(tr.damage, _damage)) {
      return true;
    }
    if (!snap.hudDetected) return false;
    final hp = _lastHp, shield = _lastShield;
    return snap.knocked != _lastKnocked ||
        (hp != null && (snap.hpPercent - hp).abs() >= 15) ||
        (shield != null && (snap.shieldPercent - shield).abs() >= 20);
  }

  /// 隔一小会儿截的两帧说的是不是同一件事。认错的那一帧通常对不上。
  static bool agrees(ApexHudSnapshot a, ApexHudSnapshot b) {
    if (a.hudDetected != b.hudDetected || a.knocked != b.knocked) return false;
    if (a.hudDetected &&
        ((a.hpPercent - b.hpPercent).abs() > 12 ||
            (a.shieldPercent - b.shieldPercent).abs() > 12)) {
      return false;
    }
    final x = ApexHudParser.parseTopRight(a.topRightOcr),
        y = ApexHudParser.parseTopRight(b.topRightOcr);
    return x.kills == y.kills &&
        x.squadsLeft == y.squadsLeft &&
        ApexHudParser.parseCenter(a.centerOcr).kind ==
            ApexHudParser.parseCenter(b.centerOcr).kind;
  }

  /// 输入一帧外置 HUD 分析结果，更新内部状态并返回新触发的高信号战况事件。
  ({GameLiveState? state, List<GameLiveEvent> events}) ingest(
      ApexHudSnapshot snap) {
    final now = _clock();
    final events = <GameLiveEvent>[];
    final tr = ApexHudParser.parseTopRight(snap.topRightOcr);
    final ct = ApexHudParser.parseCenter(snap.centerOcr);

    // 1. 结算横幅（即使 HUD 血条在结算页已消失也能精准捕捉）
    if (ct.kind == ApexBannerKind.champion) {
      _phaseLabel = 'Apex Champions（吃鸡夺冠）';
      if (_canEmit(GameEventKind.matchWin, now, const Duration(seconds: 60))) {
        events.add(GameLiveEvent(
          kind: GameEventKind.matchWin,
          gameName: 'Apex Legends',
          summary: '夺冠吃鸡（Apex Champions）',
          urgentPrompt: '我们刚刚在 Apex Legends 拿下冠军吃鸡了（YOU ARE THE APEX CHAMPIONS）！'
              '快按你的性格激动欢呼夸我一句！',
          timestamp: now,
        ));
      }
    } else if (ct.kind == ApexBannerKind.squadEliminated) {
      _phaseLabel = '小队被淘汰（Squad Eliminated）';
      if (_canEmit(
          GameEventKind.matchEliminated, now, const Duration(seconds: 45))) {
        events.add(GameLiveEvent(
          kind: GameEventKind.matchEliminated,
          gameName: 'Apex Legends',
          summary: '小队被淘汰',
          urgentPrompt: '这把 Apex 小队刚刚被淘汰了（SQUAD ELIMINATED）。'
              '按你的性格简短安慰/调侃一句，顺口约下一把！',
          timestamp: now,
        ));
      }
    } else if (ct.kind == ApexBannerKind.ringClosing) {
      _phaseLabel = ct.text;
    } else if (ct.kind == ApexBannerKind.killLeader) {
      _phaseLabel = '新击杀王（New Kill Leader）';
    }

    // 2. 新对局自动重置统计（例如小队数回到 >=16 且击杀归零）
    if (tr.squadsLeft != null &&
        tr.squadsLeft! >= 16 &&
        _squadsLeft != null &&
        _squadsLeft! <= 5 &&
        (tr.kills == null || tr.kills == 0)) {
      _kills = tr.kills ?? 0;
      _assists = tr.assists ?? 0;
      _damage = tr.damage ?? 0;
      _phaseLabel = '新对局开局';
    }

    // 3. 战绩增量事件（击杀 / 伤害爆发 / 进入决赛圈）
    if (tr.squadsLeft != null) {
      final prevSquads = _squadsLeft;
      _squadsLeft = tr.squadsLeft;
      if (tr.squadsLeft! <= 3 &&
          tr.squadsLeft! >= 2 &&
          (prevSquads == null || prevSquads > 3) &&
          _canEmit(GameEventKind.finalRing, now, const Duration(seconds: 60))) {
        events.add(GameLiveEvent(
          kind: GameEventKind.finalRing,
          gameName: 'Apex Legends',
          summary: '决赛圈仅剩 ${tr.squadsLeft} 支小队',
          urgentPrompt:
              'Apex 已经打到决赛圈了，场上只剩最后 ${tr.squadsLeft} 支小队！简短帮我稳住心态加油！',
          timestamp: now,
        ));
      }
    }
    if (tr.playersLeft != null) _playersLeft = tr.playersLeft;
    if (tr.assists != null) _assists = tr.assists;
    if (tr.killFeedLine.isNotEmpty) _lastKillFeed = tr.killFeedLine;

    var killEmitted = false;
    if (tr.kills != null) {
      final prevKills = _kills;
      if (prevKills != null &&
          tr.kills! > prevKills &&
          tr.kills! - prevKills <= 3) {
        _kills = tr.kills;
        if (_canEmit(GameEventKind.kill, now, const Duration(seconds: 12))) {
          killEmitted = true;
          events.add(GameLiveEvent(
            kind: GameEventKind.kill,
            gameName: 'Apex Legends',
            summary: '拿下击杀（累计 ${tr.kills} 杀）',
            urgentPrompt: '我在 Apex 里刚拿下击杀，本局已经 ${tr.kills} 杀了！'
                '${tr.damage != null ? '总伤害 ${tr.damage}。' : ''}快按你的性格简短夸一句！',
            timestamp: now,
          ));
        }
      } else {
        _kills = tr.kills;
      }
    }

    if (tr.damage != null) {
      final prevDmg = _damage;
      if (!killEmitted &&
          prevDmg != null &&
          tr.damage! - prevDmg >= 180 &&
          tr.damage! - prevDmg <= 1500) {
        if (_canEmit(
            GameEventKind.damageSpike, now, const Duration(seconds: 20))) {
          events.add(GameLiveEvent(
            kind: GameEventKind.damageSpike,
            gameName: 'Apex Legends',
            summary: '伤害暴涨 +${tr.damage! - prevDmg}（总伤 ${tr.damage}）',
            urgentPrompt:
                '我刚才在 Apex 一波直接打出 ${tr.damage! - prevDmg} 点高额伤害（总伤 ${tr.damage}），快捧场夸一句枪法！',
            timestamp: now,
          ));
        }
      }
      _damage = tr.damage;
    }

    // 4. 左下角血量与护甲像素级事件（仅在检测到真实 HUD 血条时判定，避开大厅/读条误报）
    if (snap.hudDetected && snap.hpPercent >= 0) {
      final hp = snap.hpPercent;
      final sh = snap.shieldPercent >= 0 ? snap.shieldPercent : 0;
      final tier = snap.shieldTier.isEmpty ? 'none' : snap.shieldTier;
      final knocked = snap.knocked || ct.kind == ApexBannerKind.knockedDown;

      // 倒地
      if (knocked &&
          !_lastKnocked &&
          _canEmit(GameEventKind.knocked, now, const Duration(seconds: 25))) {
        events.add(GameLiveEvent(
          kind: GameEventKind.knocked,
          gameName: 'Apex Legends',
          summary: '被击倒（Knocked Down）',
          urgentPrompt: '我在 Apex 刚被打倒地了！按你的性格紧张关心一句，提醒我爬去掩体等队友拉！',
          timestamp: now,
        ));
      } else {
        // 碎甲（上一帧还有 >= 25% 护甲，这一帧归零 <= 5%）
        if (_lastShield != null &&
            _lastShield! >= 25 &&
            sh <= 5 &&
            _lastShieldTier != 'none' &&
            _canEmit(
                GameEventKind.shieldBroken, now, const Duration(seconds: 18))) {
          final tierName = GameLiveState.shieldTierCn(_lastShieldTier);
          events.add(GameLiveEvent(
            kind: GameEventKind.shieldBroken,
            gameName: 'Apex Legends',
            summary: '$tierName刚碎（剩血 $hp%）',
            urgentPrompt: '我的$tierName刚被打碎了（现在护甲空了，血量 $hp%）！'
                '立刻短促提醒我先躲掩体拉电或换甲！',
            timestamp: now,
          ));
        } else if (!knocked &&
            hp > 0 &&
            hp <= 34 &&
            (_lastHp == null || _lastHp! >= 45) &&
            _canEmit(GameEventKind.lowHp, now, const Duration(seconds: 20))) {
          events.add(GameLiveEvent(
            kind: GameEventKind.lowHp,
            gameName: 'Apex Legends',
            summary: '残血危急（血量 $hp%）',
            urgentPrompt: '我在 Apex 血量只剩 $hp% 非常残了，赶紧提醒我打药保命！',
            timestamp: now,
          ));
        }
      }

      if ((_lastHp != null && hp < _lastHp! - 3) ||
          (_lastShield != null && sh < _lastShield! - 3)) {
        _lastHurtAt = now;
      }
      _lastHp = hp;
      _lastShield = sh;
      if (tier != 'none') {
        _lastShieldTier = tier;
      } else if (sh == 0) {
        _lastShieldTier = 'none';
      }
      _lastKnocked = knocked;
    }

    final hasAnySignal = snap.hudDetected ||
        _squadsLeft != null ||
        _kills != null ||
        _phaseLabel.isNotEmpty;
    if (!hasAnySignal) {
      return (state: _state, events: events);
    }

    _state = GameLiveState(
      source: GameSource.apexHud,
      gameName: 'Apex Legends',
      updatedAt: now,
      hpPercent: snap.hudDetected ? _lastHp : null,
      shieldPercent: snap.hudDetected ? _lastShield : null,
      shieldTier: snap.hudDetected ? _lastShieldTier : null,
      knocked: _lastKnocked,
      squadsLeft: _squadsLeft,
      playersLeft: _playersLeft,
      kills: _kills,
      assists: _assists,
      damage: _damage,
      phaseLabel: _phaseLabel,
      fighting: !_lastKnocked &&
          _lastHurtAt != null &&
          now.difference(_lastHurtAt!) < const Duration(seconds: 12),
      extraLines: [
        if (_lastKillFeed.isNotEmpty) '右上角击杀播报：$_lastKillFeed',
        if (snap.viewportWidth > 0 && snap.viewportHeight > 0)
          '画面有效区域：${snap.viewportWidth}×${snap.viewportHeight}',
      ],
    );
    return (state: _state, events: events);
  }
}
