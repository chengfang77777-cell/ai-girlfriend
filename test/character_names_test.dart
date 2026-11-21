import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/character_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final presets = {for (final c in PresetCharacters.getPresets()) c.id: c};

  test('每个预设角色都有名字，和人设里写的一致；备注（温柔学姐）放在名字下面', () {
    expect(presets, hasLength(7));
    for (final character in presets.values) {
      final name = CharacterNames.nameOf(character);
      expect(name, isNotEmpty);
      expect(character.speakingStyle, contains(name), reason: character.id);
    }
    expect(CharacterNames.nameOf(presets['preset_01']!), '苏晚');
    expect(CharacterNames.roleOf(presets['preset_01']!), '温柔学姐');
    expect(CharacterNames.nameOf(presets['preset_06']!), '拉姆');
    expect(CharacterNames.roleOf(presets['preset_06']!), isNull,
        reason: '名字就是备注时不重复显示');
    // 名字互不相同，喊谁就是谁
    final names = presets.values.map(CharacterNames.nameOf).toSet();
    expect(names, hasLength(7));
  });

  test('认得出在喊她：名字、叫法、识别成的同音字；中间夹了标点也算', () {
    final xia = presets['preset_03']!;
    for (final text in ['夏柠你看这个', '夏宁，快来', '柠柠，帮我看下', '夏，柠，你说呢']) {
      expect(CharacterNames.isCalledIn(xia, text), isTrue, reason: text);
    }
    for (final text in ['这把我们打野', '下一个', '夏天好热', '柠檬水']) {
      expect(CharacterNames.isCalledIn(xia, text), isFalse, reason: text);
    }
    final man = presets['preset_02']!;
    expect(CharacterNames.isCalledIn(man, '小满你听我说'), isTrue);
    expect(CharacterNames.isCalledIn(man, '血条满满的'), isFalse,
        reason: '“满满”平时也常说，不当名字');
    final nian = presets['preset_05']!;
    expect(CharacterNames.isCalledIn(nian, '这个我念念不忘'), isFalse);
    expect(CharacterNames.isCalledIn(nian, '温念，晚安'), isTrue);
  });

  test('自定义角色就用你起的名字；三个字的名字只喊后两个字也算', () {
    const custom = Character(
        id: 'u1',
        name: '林晚晴',
        personalityTags: [],
        speakingStyle: '',
        avatarModelPath: '');
    expect(CharacterNames.nameOf(custom), '林晚晴');
    expect(CharacterNames.roleOf(custom), isNull);
    expect(CharacterNames.isCalledIn(custom, '晚晴你看'), isTrue);
    expect(CharacterNames.hotwordsOf(custom), ['林晚晴', '晚晴']);
  });

  test('语音识别的热词：名字和常用叫法，不放识别错的同音字', () {
    expect(CharacterNames.hotwordsOf(presets['preset_01']!), ['苏晚', '晚晚', '学姐']);
    expect(CharacterNames.hotwordsOf(presets['preset_03']!), ['夏柠', '柠柠', '小柠']);
    expect(CharacterNames.hotwordsOf(presets['preset_07']!), ['蕾姆']);
  });
}
