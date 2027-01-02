import 'dart:async';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter/painting.dart' show EdgeInsets, Rect, Size;

/// 只实现陪伴功能用到的那部分存储接口。
class MemoryStorage implements StorageService {
  final values = <String, dynamic>{};
  final messages = <Message>[];

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      values[key] as T? ?? defaultValue;

  @override
  Future<void> setSetting(String key, dynamic value) async {
    values[key] = value;
  }

  @override
  String? get mimoApiKey => values['mimo_api_key'] as String?;

  @override
  List<Message> getMessages(String characterId) =>
      messages.where((m) => m.characterId == characterId).toList();

  @override
  Future<void> addMessage(Message message) async {
    messages.add(message);
  }

  @override
  Future<void> addMessages(List<Message> list) async {
    messages.addAll(list);
  }

  @override
  Future<void> clearAllMessages() async {
    messages.clear();
  }

  final characters = <String, Character>{testCharacter.id: testCharacter};

  @override
  Character? getCharacter(String id) => characters[id];

  @override
  List<Character> getAllCharacters() => characters.values.toList();

  @override
  List<Character> getCustomCharacters() =>
      characters.values.where((c) => !c.isPreset).toList();

  @override
  Future<void> addCharacter(Character character) async {
    characters[character.id] = character;
  }

  @override
  Future<void> deleteCharacter(String id) async {
    characters.remove(id);
    messages.removeWhere((m) => m.characterId == id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 可以摆布的系统桥：前台窗口、空闲时间、截图都由测试指定。
class FakeBridge extends NoopDesktopBridge {
  ForegroundInfo foreground = const ForegroundInfo(
      title: 'main.dart - project', process: 'code.exe');
  int idle = 0;
  Uint8List thumb = Uint8List(256);
  int captures = 0;
  final captureRequests = <({int maxWidth, int? maxPixels})>[];
  WorkContextSnapshot? workContext;
  int workContextReads = 0;
  ApexHudSnapshot? apexHud;
  int apexHudReads = 0;
  bool micAvailable = true;
  final visibility = <bool>[];
  final petModes = <bool>[];
  final seeThrough = <bool>[];
  List<Rect> hitRegions = const [];
  final hover = StreamController<bool>.broadcast(sync: true);
  final pttKeys = <int>[];
  final ptt = StreamController<bool>.broadcast(sync: true);
  final pttCancelled = StreamController<void>.broadcast(sync: true);
  final covered = StreamController<bool>.broadcast(sync: true);
  final tray = StreamController<String>.broadcast(sync: true);
  final closeToTray = <bool>[];
  bool fullscreen = false;
  int micStarts = 0;
  int micStops = 0;
  final mic = StreamController<Uint8List>.broadcast(sync: true);
  final micVad = StreamController<double>.broadcast(sync: true);

  @override
  bool get isSupported => true;
  @override
  Future<ForegroundInfo> foregroundInfo() async => foreground;
  @override
  Future<int> idleSeconds() async => idle;
  @override
  Future<ScreenShot?> captureScreen(
      {int maxWidth = 1280, int quality = 70, int? maxPixels}) async {
    captures++;
    captureRequests.add((maxWidth: maxWidth, maxPixels: maxPixels));
    return ScreenShot(
        jpeg: Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
        thumb: thumb,
        width: 1280,
        height: 720);
  }

  /// 每次要游戏画面时指定的放大区域
  final gameCrops = <List<int>>[];

  @override
  Future<ScreenShot?> captureGame(
      {required List<int> crops, int maxWidth = 1600, int quality = 80}) async {
    captures++;
    gameCrops.add(crops);
    return ScreenShot(
        jpeg: Uint8List.fromList([0xFF, 0xD8, 1, 0xFF, 0xD9]),
        thumb: thumb,
        width: 1600,
        height: 900,
        detail: Uint8List.fromList([0xFF, 0xD8, 2, 0xFF, 0xD9]));
  }

  @override
  Future<WorkContextSnapshot?> readWorkContext({
    String process = '',
    bool ocrFallback = true,
    int maxChars = 1400,
  }) async {
    workContextReads++;
    return workContext;
  }

  @override
  Future<ApexHudSnapshot?> captureApexHud({
    bool runTopRightOcr = true,
    bool runCenterOcr = true,
    bool forceOcr = false,
  }) async {
    apexHudReads++;
    return apexHud;
  }

  @override
  Future<void> setWindowVisible(bool visible) async => visibility.add(visible);
  @override
  Future<void> setPetMode(bool enabled,
          {int width = 340,
          int height = 500,
          Rect? figure,
          bool seeThrough = false}) async {
    petModes.add(enabled);
    petFigure = figure;
    petWindow = Size(width.toDouble(), height.toDouble());
    this.seeThrough.add(seeThrough);
  }

  /// 最近一次小窗的大小，和她在里面站的位置
  Rect? petFigure;
  Size? petWindow;
  final drags = <String>[];
  int menus = 0, homecomings = 0;
  final placed = StreamController<EdgeInsets>.broadcast();
  @override
  Future<void> petDrag(String phase) async => drags.add(phase);
  @override
  Future<void> showMenu() async => menus++;
  @override
  Future<void> resetPetPosition() async => homecomings++;
  @override
  Future<double> pixelsPerCm() async => 50;
  @override
  Stream<EdgeInsets> get petPlaced => placed.stream;

  @override
  Future<void> setHitRegions(List<Rect> regions) async => hitRegions = regions;
  @override
  Stream<bool> get petHover => hover.stream;
  @override
  Future<void> setPushToTalkKey(int virtualKey) async =>
      pttKeys.add(virtualKey);
  @override
  Future<List<MicDevice>> micDevices() async => mics;
  List<MicDevice> mics = const [];
  final micsOpened = <String>[];
  @override
  Future<bool> micStart({String device = ''}) async {
    micStarts++;
    micsOpened.add(device);
    return micAvailable;
  }

  @override
  Future<void> micStop() async {
    micStops++;
  }

  @override
  Stream<bool> get pttKey => ptt.stream;
  @override
  Stream<void> get pttCancel => pttCancelled.stream;
  @override
  Stream<bool> get windowCovered => covered.stream;
  @override
  Stream<String> get trayCommands => tray.stream;
  @override
  Future<bool> setFullscreen(bool enabled) async => fullscreen = enabled;
  @override
  Future<void> setCloseToTray(bool enabled) async => closeToTray.add(enabled);

  @override
  Stream<Uint8List> get micChunks => mic.stream;
  @override
  Stream<double> get micVadProb => micVad.stream;
}

const testCharacter = Character(
    id: 'c1',
    name: '小夏',
    personalityTags: ['温柔'],
    speakingStyle: '自然',
    avatarModelPath: 'unused');

/// 一块 100 毫秒、指定振幅的方波 PCM（16 kHz 单声道 16 位）。
Uint8List pcmChunk(int amplitude, {int samples = 1600}) {
  final data = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    data.setInt16(i * 2, i.isEven ? amplitude : -amplitude, Endian.little);
  }
  return data.buffer.asUint8List();
}
