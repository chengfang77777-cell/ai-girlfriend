import 'character.dart';

/// 每个角色的名字：你喊她时用的称呼。
///
/// 预设角色的 [Character.name] 是“温柔学姐”这类备注（模型文件、默认背景都按它对应，不能改），
/// 她自己的名字写在人设里（苏晚、林小满……）。这里把名字单独拿出来：界面上显示、语音识别当热词、
/// 游戏陪伴里判断你是不是在叫她。
class CharacterNames {
  CharacterNames._();

  /// 预设角色：名字，和你喊她时可能说出来、或者语音识别可能听成的写法（同音字）。
  /// 别的意思也常用的词（“满满的”“念念不忘”）不收，免得你跟队友说话时被当成在叫她。
  static const _presets = <String, ({String name, List<String> calls})>{
    'preset_01': (name: '苏晚', calls: ['苏晚', '苏婉', '苏菀', '苏皖', '苏碗', '苏万', '晚晚', '学姐']),
    'preset_02': (name: '林小满', calls: ['林小满', '小满', '小曼', '小蛮', '筱满', '晓满', '林晓满']),
    'preset_03': (name: '夏柠', calls: ['夏柠', '夏宁', '夏凝', '夏咛', '柠柠', '小柠']),
    'preset_04': (name: '沈知意', calls: ['沈知意', '知意', '沈之意', '沈芝意', '沈智意']),
    'preset_05': (name: '温念', calls: ['温念', '文念', '闻念', '温年', '小念']),
    'preset_06': (name: '拉姆', calls: ['拉姆', '拉母', '拉木', '啦姆']),
    'preset_07': (name: '蕾姆', calls: ['蕾姆', '雷姆', '蕾母', '雷母', '镭姆']),
  };

  /// 她的名字（预设角色是人设里的名字，自定义角色就是你起的名字）。
  static String nameOf(Character character) =>
      _presets[character.id]?.name ?? character.name.trim();

  /// 名字下面那行小字：预设角色的备注（“温柔学姐”）；自定义角色没有。
  static String? roleOf(Character character) {
    final role = character.name.trim();
    return _presets.containsKey(character.id) && role != nameOf(character)
        ? role
        : null;
  }

  /// 你喊她时会说的写法（含语音识别常听成的同音字）。
  static List<String> callsOf(Character character) {
    final preset = _presets[character.id];
    if (preset != null) return preset.calls;
    final name = _plain(character.name);
    if (name.isEmpty) return const [];
    return [
      name,
      // 三个字的名字常只喊后两个字（林小满 → 小满）
      if (name.length == 3) name.substring(1),
    ];
  }

  /// 交给语音识别当热词的写法：名字本身和常用的叫法，不放同音字（那是识别错了的样子）。
  static List<String> hotwordsOf(Character character) {
    final preset = _presets[character.id];
    if (preset == null) return callsOf(character);
    final calls = preset.calls;
    return [
      preset.name,
      // 每个预设角色列表里排在名字后面、和名字不同音的叫法（学姐、小满、知意……）
      for (final call in calls.skip(1))
        if (_shortForms.contains(call)) call,
    ];
  }

  static const _shortForms = {'学姐', '晚晚', '小满', '柠柠', '小柠', '知意', '小念'};

  /// 这句话里有没有在喊她（名字、叫法，或者识别成了同音字）。
  static bool isCalledIn(Character character, String text) {
    final plain = _plain(text);
    if (plain.isEmpty) return false;
    return callsOf(character).any((call) => call.length >= 2 && plain.contains(call));
  }

  /// 去掉空格和标点：识别结果里名字中间偶尔会被插进逗号、空格。
  static String _plain(String text) =>
      text.replaceAll(RegExp(r'[\s，。！？、,.!?~～…·:：；;"“”‘’\-—]+'), '');
}
