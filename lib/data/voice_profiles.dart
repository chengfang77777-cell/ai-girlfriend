import '../models/character.dart';

/// 一个角色的声音设定。
///
/// [prompt] 是交给“声音设计”接口的整段声音描述：它在创建音色时一次性定下
/// 嗓音本身（音色、起音轻重、音量、语速这些稳定的发声习惯），不是合成时的表演指令。
/// [prefix] 是音色名前缀（接口限制 10 个字母数字）；预设角色固定，自定义角色为 null，
/// 由描述算出来。
/// [lines] 是这个角色会说的话：第一句同时用作生成音色时的预览文本，
/// 其余用于设置页试听。[rate] 是合成语速倍率（1.0 为音色自身的语速）。
class VoiceProfile {
  const VoiceProfile({
    required this.prompt,
    this.prefix,
    required this.lines,
    this.rate = 1.0,
  });

  final String prompt;
  final String? prefix;
  final List<String> lines;
  final double rate;

  /// 声音设计接口要求预览文本 15~200 个字符。
  String get previewText => lines.first;
}

/// 每个预设角色的声音设定。
///
/// 声音描述和前缀是用户在 2026-11-12 给定的原文，**单条直接用，不再拼接任何前后缀**：
/// 之前“音色 + 语气 + 通用要求”拼得太长，又混进了“不拖沓”“嘴硬”这类否定词和
/// 对抗性标签，柔和的特征被稀释，生成的声音偏硬、有压迫感。现在每条都只写稳定的
/// 发声习惯（软起音、音量偏轻、自然适中的语速）。语速倍率都是 1.0。
/// 句子里的停顿和语气靠台词的标点来带（见 SpokenTextFilter）。
class VoiceProfiles {
  VoiceProfiles._();

  static const Map<String, VoiceProfile> presets = {
    'preset_01': VoiceProfile(
      prefix: 'wenrou',
      prompt: '20岁年轻女性，温润柔和的暖色调女中音，声线圆润绵软，带有自然的贴耳半气声。'
          '发声松弛轻柔，软起音，字头轻缓，音量偏轻，采用日常面对面闲聊的自然适中语速，'
          '换气轻浅，尾音温和下沉，充满包容与善解人意的陪伴感。',
      lines: [
        '学弟，今天是不是又熬夜了？别硬撑呀，先去喝口水，剩下的我陪你慢慢弄。',
        '嗯，我在听呢。你慢慢说，不着急。',
        '好啦，别皱眉了。这点小事，学姐帮你一起想办法。',
      ],
    ),
    'preset_02': VoiceProfile(
      prefix: 'qingmei',
      prompt: '18岁年轻少女，清甜温润的少女音色，声线柔和干净，自带浅浅的微笑唇音与亲昵感。'
          '发声轻盈松弛，软起音，音量适中偏轻，语速自然连贯有弹性，语调柔和舒展，'
          '像熟人日常私下闲聊般温暖放松。',
      lines: [
        '诶诶，你终于回来啦～我跟你说，今天楼下新开了一家奶茶店，超好喝，明天一起去嘛。',
        '哈？你又把钥匙忘家里了？真是的，从小到大一点都没变。',
        '别丧着脸啦，走，我请你吃好吃的。',
      ],
    ),
    'preset_03': VoiceProfile(
      prefix: 'aojiao',
      prompt: '17岁害羞少女，细腻轻软的少女音色，声线偏细且柔和温顺，略带轻微鼻音与贴耳气声。'
          '习惯用轻声细语的小声嘟囔方式说话，软起音，音量偏小，语速平稳自然，尾音绵软微收，'
          '带有含蓄害羞的亲近感。',
      lines: [
        '哼，才不是特意等你的。只是刚好顺路而已，你别误会啊……笔记给你，快点抄完还我。',
        '谁、谁担心你了。我只是怕你感冒了传染给我。',
        '……笨蛋。下次早点说，我又不是不帮你。',
      ],
    ),
    'preset_04': VoiceProfile(
      prefix: 'yujie',
      prompt: '24岁成熟女性，醇厚温润的低柔女中音，胸腔共鸣自然，声线慵懒松弛，'
          '带有迷人的贴耳半气声。咬字圆润轻柔，软起音，音量偏轻，保持成年人私下交谈的'
          '从容适中语速，语调平缓舒缓，优雅而令人安心。',
      lines: [
        '哦？你这是在紧张吗。有趣。别急，慢慢说，我有的是时间听你讲。',
        '先把事情分成三件，最要紧的那件，今天做完就够了。',
        '嗯，做得不错。不过，别以为夸你一句，我就会放过你哦。',
      ],
    ),
    'preset_05': VoiceProfile(
      prefix: 'linjia',
      prompt: '16岁邻家少女，软糯微甜的轻柔少女音，声线蓬松温暖，带有清浅的贴耳气声与柔和鼻音。'
          '全程轻声细语，软起音，音量轻柔，语速平稳流畅，句尾自带一点软绵的微拖音，'
          '充满乖巧粘人的治愈感。',
      lines: [
        '哥哥，你回来啦。今天累不累呀？我给你留了小蛋糕，你吃一口，心情就会变好的。',
        '呜呜，哥哥今天都没怎么理我……那现在陪我说会儿话，好不好？',
        '没关系的，慢慢来就好。我会一直在这里等哥哥的。',
      ],
    ),
    'preset_06': VoiceProfile(
      prefix: 'lamu',
      prompt: '17岁少女，干净微凉的轻柔少女中音，声线清澈柔和，气息平稳克制。'
          '发声慵懒放松，软起音，弱化重音，音量偏轻，语速均匀适中，语调波澜不惊、平缓舒展，'
          '带有安静淡然的温柔陪伴感。',
      lines: [
        '哈？这种程度的事也要拉姆来教你吗，笨蛋。算了，看在你还算努力的份上，就只说一遍。',
        '这种程度的夸奖，对拉姆来说理所当然。',
        '……别误会。拉姆只是刚好路过，顺手而已。',
      ],
    ),
    'preset_07': VoiceProfile(
      prefix: 'leimu',
      prompt: '17岁温顺少女，澄澈柔顺的细腻少女音，基底温暖柔和，带有小心翼翼的轻浅气声。'
          '发声轻盈温婉，软起音，音量偏低，语速平稳适中，换气轻柔自然，尾音温和轻落，'
          '充满诚恳体贴的陪伴感。',
      lines: [
        '蕾姆一直都相信您。所以，请不要一个人硬撑，累了就靠一下，蕾姆会陪在您身边的。',
        '欢迎回来。今天也辛苦了，蕾姆已经把茶泡好了。',
        '没关系的。就算全世界都不相信您，蕾姆也会站在您这一边。',
      ],
    ),
  };

  /// 自定义角色没有填声音描述时用的兜底描述。
  static const _fallbackTimbre = '20岁年轻女性，温润柔和的女中音，声线干净绵软。';

  /// 接在自定义角色声音描述后面的柔和发声习惯。措辞取自用户给预设角色写的描述，
  /// 只有正面的、稳定的发声特征，没有否定词。
  static const softBase = '发声松弛轻柔，软起音，音量偏轻，采用日常面对面闲聊的自然适中语速，'
      '换气轻浅，尾音温和轻落。';

  /// 自定义角色的声音描述最多留这么多字，给 [softBase] 留出位置
  /// （声音设计接口一共只收 500 个字符；描述太长也会稀释柔和的特征）。
  static const _maxCustomTimbre = 300;

  /// 取一个角色的声音设定：预设角色用上面写好的；自定义角色用它自己的声音描述
  /// （后面接上 [softBase]），会说的话按名字和称呼生成。
  static VoiceProfile forCharacter(Character character) {
    final preset = presets[character.id];
    if (preset != null) return preset;
    final description = character.voiceDescription?.trim() ?? '';
    var timbre = description.isEmpty
        ? _fallbackTimbre
        : (description.length > _maxCustomTimbre
            ? description.substring(0, _maxCustomTimbre)
            : description);
    // 后面还要接别的句子，描述没有以句末标点结尾时补一个句号
    if (!RegExp(r'[。！？.!?；;]$').hasMatch(timbre)) timbre = '$timbre。';
    final name = character.name.trim().isEmpty ? '我' : character.name.trim();
    return VoiceProfile(prompt: '$timbre$softBase', lines: [
      '是我呀，$name。今天过得怎么样？有什么想说的，都可以慢慢告诉我。',
      '嗯，我在听呢。你慢慢说，不着急。',
      '好啦，先去喝口水，休息一下，我在这儿陪着你。',
    ]);
  }
}
