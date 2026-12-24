import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/core/rooms.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:ai_girlfriend/domain/companion/daily_life.dart';
import 'package:ai_girlfriend/domain/companion/room_sense.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 24, 20);
  final all = PresetCharacters.getPresets();
  Character named(String name) => all.firstWhere((c) => c.name == name);

  test('知道猫在旁边、此刻在做什么、屋里什么光', () {
    final room = RoomSense()..report('suwan|night|sit_pet', now);
    final text = room.describe(named('温柔学姐'), now);
    expect(text, contains('橘猫'));
    expect(text, contains('正在摸猫'));
    expect(text, contains('外面天黑了'));
    expect(text, contains('pet_cat 伸手摸摸猫'));

    // 你发消息过来她停了手：还记得刚刚在做什么，过一会儿就不提了
    room.report('suwan|night|sit_idle', now);
    expect(room.describe(named('温柔学姐'), now.add(const Duration(seconds: 5))),
        contains('刚刚在摸猫'));
    expect(room.describe(named('温柔学姐'), now.add(const Duration(minutes: 2))),
        isNot(contains('摸猫，现在')));
  });

  test('知道窗外什么天、屋里为什么节日布置；老格式的消息照样认', () {
    final room = RoomSense()..report('suwan|day|sit_idle|rain|christmas', now);
    final text = room.describe(named('温柔学姐'), now);
    expect(text, contains('外面在下雨'));
    expect(text, isNot(contains('白天的光')));
    expect(text, contains('大圣诞树'));
    room.report('suwan|night|sit_idle|clear|', now);
    expect(room.describe(named('温柔学姐'), now),
        allOf(contains('外面天黑了'), isNot(contains('圣诞')), isNot(contains('下雨'))));
  });

  test('天气、节日、点东西的动作：页面有的这边都认得', () {
    String js(String name) =>
        File('assets/web/js/$name').readAsStringSync();
    Iterable<String> keys(String text, String from) {
      final start = text.indexOf(from);
      final body = text.substring(start, text.indexOf('});', start));
      return RegExp(r'^    (\w+): \{', multiLine: true)
          .allMatches(body)
          .map((m) => m[1]!);
    }

    expect(keys(js('room-weather.js'), 'const KINDS'),
        RoomWeather.values.map((w) => w.name));
    final festivals = keys(js('room-decor.js'), 'const SETS').toList();
    expect(festivals, RoomFestival.values.map((f) => f.name));
    final her = named('温柔学姐');
    for (final festival in festivals) {
      final room = RoomSense()..report('suwan|day|sit_idle|clear|$festival', now);
      expect(room.describe(her, now), contains('是你自己布置的'), reason: festival);
    }
    // 每间房里拿着东西做的动作，点那样东西时都有话说
    for (final id in ['suwan', 'xiaoman', 'xianing', 'zhiyi', 'wennian', 'ram', 'rem']) {
      final motion = jsonDecode(
          File('assets/scenes/$id/motion.json').readAsStringSync()) as Map;
      (motion['clips'] as Map).forEach((clip, data) {
        final holds = (data as Map).keys.any((k) => const {'props', 'cup', 'pen', 'cat'}.contains(k));
        if (holds) expect(RoomSense.askedTo('$clip'), isNotNull, reason: '$id $clip');
      });
    }
    expect(RoomSense.askedTo('sit_window'), isNotNull);
    expect(RoomSense.askedTo('sit_idle'), isNull);
  });

  test('作息写着在上课、上班，人却在房间里：以画面为准', () {
    final room = RoomSense()..report('suwan|day|sit_idle', now);
    final her = named('温柔学姐');
    final noon = DateTime(2026, 12, 24, 15, 20);
    expect(DailyLife.describe(her, noon, place: room.placeOf(her)),
        contains('你此刻人就在自己宿舍的木桌前'));
    final genki = named('活泼青梅');
    final inClass = DateTime(2026, 12, 24, 9, 20);
    expect(DailyLife.describe(genki, inClass), contains('上课'));
    expect(DailyLife.describe(genki, inClass, place: '自己宿舍的书桌前'),
        allOf(contains('今天这个点没有课'), isNot(contains('你正在忙'))));
    expect(room.placeOf(named('知性御姐')), isNull);
    expect(DailyLife.describe(her, noon), contains('现在你在：'));
  });

  test('画面里不是她的房间就什么都不说：2D 背景、桌宠、别人的房间', () {
    final room = RoomSense();
    expect(room.describe(named('温柔学姐'), now), isEmpty);
    room.report('suwan|day|sit_idle', now);
    expect(room.describe(named('知性御姐'), now), isEmpty);
    room.report('', now);
    expect(room.describe(named('温柔学姐'), now), isEmpty);
  });

  test('每间房都写了；列出来的动作这间房真的有，页面和回复解析也都认得', () {
    final page = File('assets/web/vrm_viewer.html').readAsStringSync();
    final clipOf = {
      for (final m in RegExp(r"(\w+): '(sit_\w+)'").allMatches(page.substring(
          page.indexOf('for (const [name, clip] of Object.entries({pet_cat'),
          page.indexOf('ACTION_MAP[name] = {anim: clip'))))
        m[1]!: m[2]!
    };
    expect(clipOf.keys.toSet(), RoomSense.actionNames);
    expect(DeepSeekApi.roomActions, RoomSense.actionNames);
    for (final character in all) {
      final id = Rooms.of(character)!.id;
      final text = (RoomSense()..report('$id|day|sit_idle', now))
          .describe(character, now);
      expect(text, contains('桌上：'), reason: id);
      final clips = (jsonDecode(File('assets/scenes/$id/motion.json')
              .readAsStringSync())['clips'] as Map)
          .keys;
      final used = clipOf.keys.where((a) => text.contains('$a '));
      expect(used, isNotEmpty);
      for (final action in used) {
        expect(clips, contains(clipOf[action]), reason: '$id $action');
      }
      expect(text.contains('猫，') || text.contains('英短猫'),
          id == 'suwan' || id == 'zhiyi',
          reason: '只有苏晚和沈知意身边有猫：$id');
    }
  });

  test('实时语音有自己的一套声音描述：都是成年人，不压低，也不写会变成小孩的词；会说的话不变', () {
    for (final character in all) {
      final own = VoiceProfiles.forRealtime(character);
      final usual = VoiceProfiles.forCharacter(character);
      expect(own.prompt, isNot(usual.prompt));
      expect(own.lines, usual.lines);
      expect(own.tone, isNotEmpty);
      expect(own.prompt, isNot(matches('低柔|女中音|胸腔|半气声|醇厚|音量偏低')));
      expect(own.prompt, isNot(matches('妹妹|幼儿|软糯|可爱')));
      expect(int.parse(RegExp(r'^\d+').stringMatch(own.prompt)!),
          greaterThanOrEqualTo(18));
    }
  });
}
