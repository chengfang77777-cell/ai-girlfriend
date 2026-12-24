/// 这类游戏该怎么陪。
enum GameStyle {
  /// 对枪的竞技游戏：交火时不插话，在局间、阵亡后、赢了输了时聊
  shooter,

  /// 剧情、冒险、动作这类单机大作：聊剧情、场景、Boss，话更少
  story,
}

/// 画面上要放大看的一块。位置和大小都是占整个画面的千分比。
typedef HudRegion = ({String label, int x, int y, int width, int height});

/// 针对具体游戏的看图和说话方式。
///
/// 只靠截图和游戏官方接口，不读游戏内存。位置按 16:9 默认界面写的，框得比实际大一圈；
/// 界面缩放改过、比例不同的，放大图里可能框不全，模型仍然看得到整张画面。
class GameProfile {
  const GameProfile({
    required this.id,
    required this.name,
    required this.style,
    this.processes = const {},
    this.regions = const [],
    this.terms = const [],
    this.notes = '',
  });

  final String id;
  final String name;
  final GameStyle style;
  final Set<String> processes;
  final List<HudRegion> regions;

  /// 这个游戏里常说的词：交给语音识别当热词，也写进提示词让她按这些词去理解你。
  final List<String> terms;

  /// 怎么看这个游戏的画面
  final String notes;

  /// 放大区域拍平成一串数字，交给原生截图。
  List<int> get crops =>
      [for (final r in regions) ...[r.x, r.y, r.width, r.height]];

  /// 主动找话说至少隔这么久（秒）。战况事件（吃鸡、阵亡、赢下回合）不受这个限制。
  int get quietSeconds => switch (style) {
        GameStyle.shooter => 90,
        GameStyle.story => 150,
      };

  static const apex = GameProfile(
    id: 'apex',
    name: 'Apex 英雄',
    style: GameStyle.shooter,
    processes: {'r5apex.exe', 'r5apex_dx12.exe'},
    regions: [
      (label: '右上角：剩余小队、击杀、伤害', x: 700, y: 0, width: 300, height: 150),
      (label: '左下角：我和队友的血量护甲', x: 0, y: 800, width: 330, height: 200),
      (label: '右下角：武器和子弹', x: 700, y: 830, width: 300, height: 170),
    ],
    terms: [
      'Apex', '残血', '碎甲', '舔包', '拉人', '重生信标', '决赛圈', '缩圈', //
      '捍卫者', '小帮手', '和平捍卫者', '三重', '传家宝', '补给箱', '跳点', '劝架',
    ],
    notes: '大逃杀，三人一队，剩一支小队就赢了。左下角最下面那条是我自己，上面是队友。'
        '“KNOCKED DOWN + 名字”是我击倒了别人，不是我倒了；开局介绍的冠军小队不是我们。',
  );

  static const cs2 = GameProfile(
    id: 'cs2',
    name: 'CS2',
    style: GameStyle.shooter,
    processes: {'cs2.exe'},
    regions: [
      (label: '正上方：比分和剩余时间', x: 330, y: 0, width: 340, height: 100),
      (label: '右上角：击杀记录', x: 680, y: 30, width: 320, height: 200),
      (label: '底部左半：血量护甲', x: 0, y: 890, width: 500, height: 110),
      (label: '底部右半：武器子弹', x: 500, y: 890, width: 500, height: 110),
    ],
    terms: [
      'CS2', '大狙', '沙鹰', '长枪局', '经济局', '残局', '下包', '拆包', //
      '闪光', '烟雾', '架枪', '中路', '香蕉道', '荒漠迷城', '炙热沙城', '殒命大厦',
    ],
    notes: '五对五攻防，打满回合分胜负。我阵亡后画面会切到队友视角，那时画面里的人和血量不是我的。'
        '击杀记录里左边的人击杀了右边的人。',
  );

  static const valorant = GameProfile(
    id: 'valorant',
    name: '无畏契约',
    style: GameStyle.shooter,
    processes: {'valorant-win64-shipping.exe', 'valorant.exe'},
    regions: [
      (label: '正上方：比分和剩余时间', x: 330, y: 0, width: 340, height: 110),
      (label: '右上角：击杀记录', x: 680, y: 60, width: 320, height: 220),
      (label: '底部：血量、技能、子弹', x: 250, y: 870, width: 500, height: 130),
    ],
    terms: [
      '无畏契约', '瓦罗兰特', '幻影', '狂徒', '冥驹', '捷风', '雷兹', '贤者', //
      '芮娜', '爆能器', '下包', '拆包', '残局', '经济局', '大招', '加时',
    ],
    notes: '五对五攻防，每个角色有技能。我阵亡后画面会切到队友视角，那时画面里的角色和血量不是我的。'
        '绝不能告诉我敌人在哪、该往哪走、现在该不该打：只陪我聊，不当指挥。',
  );

  static const all = [apex, cs2, valorant];

  /// 前台是哪个游戏。没有单独适配的按剧情类处理，名字取窗口标题。
  static GameProfile of(String process, String title) {
    final exe = process.trim().toLowerCase();
    for (final profile in all) {
      if (profile.processes.contains(exe)) return profile;
    }
    final name = title.trim();
    return GameProfile(
        id: 'other',
        name: name.isEmpty || name.length > 40 ? '这个游戏' : name,
        style: GameStyle.story);
  }

  /// 写进提示词的规则。放在离你这句话最近的地方，比人设里的话更管用。
  String get rules => [
        '=== 看着《$name》陪我 ===',
        if (notes.isNotEmpty) notes,
        '1. 我问了什么就先答什么，别绕开去说别的。',
        '2. 只说画面里看得清的。人物、数字、比分、武器看不清就说没看清，不许猜，也不要编刚才发生过什么。',
        '3. 我说的话是语音识别出来的，会认错字：读着不通时，按游戏里会说的意思去理解；还是不懂就问我一句。',
        if (terms.isNotEmpty) '   这个游戏里常说的词：${terms.join('、')}。',
        '4. 一两句话，40 字以内。我在打游戏，听不了长的。',
        style == GameStyle.shooter
            ? '5. 你是陪我玩的人，不是教练：多叫好、吐槽、安慰，别长篇分析我该怎么打。'
            : '5. 多聊剧情、人物、场景和 Boss；没打到的剧情别剧透。',
      ].join('\n');
}
