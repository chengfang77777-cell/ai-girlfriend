/// 游戏实时状态来源。
enum GameSource {
  none,
  apexHud,
  lolLiveApi,
  cs2Gsi,
  dota2Gsi,
}

/// 可立即触发女友即时点评的高信号战况事件。
enum GameEventKind {
  shieldBroken,
  lowHp,
  knocked,
  kill,
  damageSpike,
  finalRing,
  matchWin,
  matchEliminated,
  objective,
  death,
  roundWin,
  roundLoss,
}

/// 一条由实时游戏状态机产出的高价值战况事件。
class GameLiveEvent {
  const GameLiveEvent({
    required this.kind,
    required this.gameName,
    required this.summary,
    required this.urgentPrompt,
    required this.timestamp,
    this.worthSpeaking = true,
  });

  final GameEventKind kind;
  final String gameName;
  final String summary;

  /// 直接写给主动开口提示词的精准事件说明（不等倒计时，1 秒内反应）。
  final String urgentPrompt;
  final DateTime timestamp;

  /// 值不值得打断你专门说一句。普通的一个击杀不值得：你正在交火。
  final bool worthSpeaking;
}

/// 统一的游戏实时结构化战况快照（用于注入提示词与设置页实时预览）。
class GameLiveState {
  const GameLiveState({
    required this.source,
    required this.gameName,
    required this.updatedAt,
    this.active = true,
    this.hpPercent,
    this.shieldPercent,
    this.shieldTier,
    this.knocked = false,
    this.squadsLeft,
    this.playersLeft,
    this.kills,
    this.assists,
    this.deaths,
    this.damage,
    this.phaseLabel = '',
    this.extraLines = const [],
    this.fighting = false,
  });

  final GameSource source;
  final String gameName;
  final DateTime updatedAt;
  final bool active;
  final int? hpPercent;
  final int? shieldPercent;
  final String? shieldTier;
  final bool knocked;
  final int? squadsLeft;
  final int? playersLeft;
  final int? kills;
  final int? assists;
  final int? deaths;
  final int? damage;
  final String phaseLabel;
  final List<String> extraLines;

  /// 回合正在打、你还活着：这时候别找话说
  final bool fighting;

  /// 数值是认图认出来的，可能认错；其余来源是游戏官方接口给的
  bool get guessed => source == GameSource.apexHud;

  static String shieldTierCn(String? tier) => switch (tier) {
        'white' => '白甲',
        'blue' => '蓝甲',
        'purple' => '紫甲',
        'red' => '红甲',
        'gold' => '金甲',
        _ => '无甲/空甲',
      };

  /// 用于设置页展示的一行简洁状态预览。
  String toPreviewLine() {
    final parts = <String>[gameName];
    if (knocked) {
      parts.add('已倒地');
    } else if (hpPercent != null) {
      parts.add('血量 $hpPercent%');
    }
    if (shieldPercent != null && (shieldTier != null && shieldTier != 'none')) {
      parts.add('${shieldTierCn(shieldTier)} $shieldPercent%');
    } else if (shieldPercent == 0 && source == GameSource.apexHud) {
      parts.add('护甲空');
    }
    if (squadsLeft != null) parts.add('剩 $squadsLeft 队');
    if (kills != null) {
      final kda = deaths != null
          ? '$kills/$deaths/${assists ?? 0}'
          : (assists != null ? '$kills杀/$assists助' : '$kills杀');
      parts.add(kda);
    }
    if (damage != null) parts.add('伤害 $damage');
    if (phaseLabel.isNotEmpty) parts.add(phaseLabel);
    return parts.join(' · ');
  }

  /// 渲染成给语言模型的精准结构化战况区块。
  String renderForPrompt(DateTime now) {
    final ageSec = now.difference(updatedAt).inSeconds.clamp(0, 999);
    final ageLabel = ageSec <= 2 ? '实时' : '$ageSec秒前';
    final buffer = StringBuffer()
      ..writeln(guessed
          ? '=== 从画面上认出来的战况（$gameName，$ageLabel，可能认错：和截图对不上时以截图为准）==='
          : '=== 游戏官方接口给的战况（$gameName，$ageLabel，数值准确）===');
    if (knocked) {
      buffer.writeln('- 当前状态：已被击倒（Knocked Down），血量危急');
    } else if (hpPercent != null) {
      final sh = shieldPercent != null
          ? '，护甲：${shieldTierCn(shieldTier)}（$shieldPercent%）'
          : '';
      buffer.writeln('- 自身状态：血量 $hpPercent%$sh');
    }
    final scoreParts = <String>[];
    if (squadsLeft != null) scoreParts.add('剩余小队 $squadsLeft');
    if (playersLeft != null) scoreParts.add('剩余人数 $playersLeft');
    if (kills != null) scoreParts.add('击杀 $kills');
    if (deaths != null) scoreParts.add('阵亡 $deaths');
    if (assists != null) scoreParts.add('助攻 $assists');
    if (damage != null) scoreParts.add('伤害 $damage');
    if (scoreParts.isNotEmpty) {
      buffer.writeln('- 本局战绩：${scoreParts.join('，')}');
    }
    if (phaseLabel.isNotEmpty) {
      buffer.writeln('- 当前阶段/提示：$phaseLabel');
    }
    for (final line in extraLines) {
      if (line.trim().isNotEmpty) buffer.writeln('- $line');
    }
    return buffer.toString().trim();
  }
}
