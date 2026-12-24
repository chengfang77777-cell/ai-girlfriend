import 'dart:io';

import 'package:ai_girlfriend/core/rooms.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/background_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  final suwan = PresetCharacters.getPresets().firstWhere((c) => c.name == '温柔学姐');
  RoomLight at(int month, int hour, int minute, {bool asleep = false}) =>
      Rooms.lightAt(DateTime(2026, month, 15, hour, minute), asleep: asleep);

  test('七个角色用自带模型时都有自己的房间，换了导入的形象、自己建的角色没有', () {
    expect(Rooms.of(suwan)?.id, 'suwan');
    expect(Rooms.of(suwan.copyWith(avatarModelPath: 'assets/models/senpai.vrm'))?.id, 'suwan');
    expect(Rooms.of(suwan.copyWith(avatarModelPath: 'custom/mine.vrm')), isNull);
    expect(Rooms.of(suwan.copyWith(avatarModelPath: 'assets/models/genki.vrm')), isNull);
    final ids = [for (final c in PresetCharacters.getPresets()) Rooms.of(c)?.id];
    expect(ids, unorderedEquals(['suwan', 'xiaoman', 'xianing', 'zhiyi', 'wennian', 'ram', 'rem']));
    expect(Rooms.of(suwan.copyWith(name: '新朋友')), isNull);
    expect(Rooms.of(null), isNull);
  });

  test('每个房间的文件和设置里的预览图都打包了', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final character in PresetCharacters.getPresets()) {
      final id = Rooms.of(character)!.id;
      expect(File('assets/scenes/$id/room.glb').existsSync(), isTrue, reason: id);
      expect(File('assets/images/room_$id.webp').existsSync(), isTrue, reason: id);
      expect(pubspec, contains('- assets/scenes/$id/'));
    }
  });

  test('光线跟着季节的日出日落走，到她睡觉的点关台灯', () {
    expect(at(12, 12, 0), RoomLight.day);
    expect(at(12, 16, 30), RoomLight.dusk);
    expect(at(12, 18, 0), RoomLight.night);
    // 夏天天黑得晚
    expect(at(6, 18, 0), RoomLight.day);
    expect(at(6, 19, 0), RoomLight.dusk);
    expect(at(6, 21, 0), RoomLight.night);
    expect(at(12, 1, 0, asleep: true), RoomLight.late);
    // 冬天早上六点还没亮；天亮了就算她还在睡，屋里也是亮的
    expect(at(12, 6, 0, asleep: true), RoomLight.late);
    expect(at(12, 8, 0, asleep: true), RoomLight.day);
    expect(RoomLight.day.dark, isFalse);
    expect(RoomLight.late.dark, isTrue);
  });

  test('第一次有房间时清掉以前选的 2D 背景，只清一次', () async {
    final dir = await Directory.systemTemp.createTemp('ai_gf_rooms_');
    Hive.init(dir.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => dir);
    await storage.setSetting(AppConstants.backgroundKey, 'dreamy_starry');
    await introduceRoomOnce(storage);
    expect(storage.getSetting<String>(AppConstants.backgroundKey), isNull);
    // 之后自己再选 2D 背景，重开不会又被清掉
    await storage.setSetting(AppConstants.backgroundKey, 'ice_world');
    await introduceRoomOnce(storage);
    expect(storage.getSetting<String>(AppConstants.backgroundKey), 'ice_world');
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
