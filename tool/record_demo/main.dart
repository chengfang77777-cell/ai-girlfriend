// Records the demo for the README: the real app, on its own empty store.
//
//   flutter build windows --release -t tool/record_demo/main.dart
//   python tool/record_demo/record.py <out folder>
//
// The documents folder is replaced by DEMO_DOCS. Only the API keys, the chosen models
// and the made voices are copied from the settings (DEMO_SETTINGS); no chat, memory or
// profile is. The companion stays off: nothing looks at the screen or the microphone.
// The replies and the voices are real. Rebuild the normal app afterwards.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/core/rooms.dart';
import 'package:ai_girlfriend/data/ambient_audio_mixer.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/background_provider.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';
import 'package:ai_girlfriend/presentation/widgets/chat_input.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../key_storage.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

const _copied = [
  'apikey.', 'tts_engine', 'asr_engine', 'llm_provider', 'vision_model', //
  'auto_models_v1', 'free_quota_usage_v1', 'qwen4_voice_v1', 'qwen_realtime_',
  'qwen_voice_v1', 'doubao3_voice_v1', 'tts_voice_reference_v1',
];

Element? _find<T extends Widget>() {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (e.widget is T) {
      found = e;
    } else {
      e.visitChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> _wait(num seconds) =>
    Future<void>.delayed(Duration(milliseconds: (seconds * 1000).round()));

Future<void> _until(FutureOr<bool> Function() ready, {int seconds = 90}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!await ready()) {
    if (DateTime.now().isAfter(end)) throw StateError('timed out');
    await _wait(.1);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = Platform.environment['DEMO_DOCS']!;
  final log = File('$docs/demo.log');
  // One line per moment: unix ms, name. The cut is made from these.
  void mark(String name) => log.writeAsStringSync(
      '${DateTime.now().millisecondsSinceEpoch} $name\n',
      mode: FileMode.append, flush: true);
  try {
    final source =
        await CopiedSettings.open(Platform.environment['DEMO_SETTINGS']!);
    final kept = {
      for (final key in source.keys)
        if (_copied.any(key.startsWith)) key: source.getSetting<dynamic>(key),
    };
    await source.dispose();

    PathProviderPlatform.instance = _Paths(docs);
    final bridge = createDesktopBridge();
    Hive.init(docs);
    final storage = app.globalStorageService = StorageService();
    await storage.init(bridge: bridge);
    for (final MapEntry(:key, :value) in kept.entries) {
      await storage.setSetting(key, value);
    }
    await storage.setSetting(AppConstants.onboardedKey, true);
    await storage.setSetting(AppConstants.roomIntroducedKey, true);
    app.companionAutoStart = false;
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
      roomLightChoiceProvider.overrideWith((ref) => RoomLight.dusk),
      roomWeatherChoiceProvider.overrideWith((ref) => RoomWeather.clear),
    ], child: const app.AiGirlfriendApp()));

    await _until(() => _find<AvatarDisplay>() != null);
    final ref = ProviderScope.containerOf(_find<HomePage>()!, listen: false);
    final dynamic avatar = (_find<AvatarDisplay>()! as StatefulElement).state;
    Future<dynamic> js(String code) async {
      try {
        return await avatar.windowsController.executeScript(code);
      } catch (_) {
        return null;
      }
    }

    Future<void> seated(String room) async {
      await _until(() async {
        final s = await js('window.roomStatus ? JSON.stringify(roomStatus()) : ""');
        if (s is! String || s.isEmpty) return false;
        final status = jsonDecode(s) as Map;
        return status['id'] == room &&
            status['active'] == true &&
            await js('!!currentVrm?.expressionManager') == true;
      });
      await _wait(1.2);
    }

    // Typed into the real input box, sent the way the button sends it.
    Future<void> say(String text) async {
      final input = _find<ChatInput>()!.widget as ChatInput;
      final box = input.controller!;
      for (var i = 1; i <= text.length; i++) {
        box.value = TextEditingValue(
            text: text.substring(0, i),
            selection: TextSelection.collapsed(offset: i));
        await _wait(.09);
      }
      await _wait(.4);
      mark('sent');
      box.clear();
      (input.onSendWithImage != null)
          ? input.onSendWithImage!(text, null)
          : input.onSend!(text);
      await _wait(.5);
      await _until(() => ref.read(voiceNotifierProvider), seconds: 40);
      mark('speaking');
      // Between two sentences it can go quiet for a moment
      var quiet = 0;
      await _until(() {
        quiet = ref.read(voiceNotifierProvider) || ref.read(isSendingProvider)
            ? 0
            : quiet + 1;
        return quiet > 12;
      });
      mark('spoken');
    }

    // The same events a real click on the thing sends.
    Future<bool> click(String thing) async => await js('''(() => {
      for (let y = 4; y < innerHeight; y += 8) for (let x = 4; x < innerWidth; x += 8) {
        if (window.roomThingAt(x, y)?.name !== '$thing') continue;
        for (const type of ['pointerdown', 'pointerup']) document.elementFromPoint(x, y).dispatchEvent(
          new PointerEvent(type, {bubbles: true, isPrimary: true, button: 0, pointerId: 1, clientX: x, clientY: y}));
        return true;
      }
      return false;
    })()''') == true;

    // What Ctrl + wheel does, spread over about a second. Negative comes closer.
    Future<void> zoom(int wheel) => js('''(() => { let i = 0; const step = () => {
      window.zoomModelByWheel($wheel * (Math.cos(Math.PI * i / 60) - Math.cos(Math.PI * (i + 1) / 60)) / 2);
      if (++i < 60) requestAnimationFrame(step); }; step(); })()''');

    Future<void> meet(String id, String room) async {
      mark('switch $room');
      ref.read(currentCharacterIdProvider.notifier).state = id;
      await _wait(.5);
      await seated(room);
      mark('room $room');
      await zoom(-330);
    }

    await seated('suwan');
    await _until(() async => await js('window._prebuildLeft === 0') == true,
        seconds: 180);
    mark('ready');
    await _until(() => File('$docs/go').existsSync(), seconds: 120);

    // The app's own fireplace sound, as the ambient panel plays it
    unawaited(AmbientAudioMixer().setTrack('fireplace', true, .5));
    mark('room suwan');
    await _wait(2);
    await zoom(-330);
    await _wait(1.5);
    await say('今年最后一天了，刚下班，好累呀');
    await _wait(1);
    mark('cat ${await click('cat')}');
    await _wait(7);
    mark('snow');
    ref.read(roomWeatherChoiceProvider.notifier).state = RoomWeather.snow;
    await _wait(4);
    mark('night');
    ref.read(roomWeatherChoiceProvider.notifier).state = RoomWeather.clear;
    ref.read(roomLightChoiceProvider.notifier).state = RoomLight.night;
    await _wait(6);

    await meet('preset_04', 'zhiyi');
    await _wait(2);
    await say('陪我跨年吧，窗外好像有烟花');
    await _wait(1);

    ref.read(roomLightChoiceProvider.notifier).state = RoomLight.day;
    for (final (id, room, action) in [
      ('preset_02', 'xiaoman', 'shuttle'),
      ('preset_03', 'xianing', 'read'),
      ('preset_05', 'wennian', 'cookie'),
      ('preset_06', 'ram', 'sip'),
      ('preset_07', 'rem', 'knead'),
    ]) {
      await meet(id, room);
      await js('window.askHerTo({clips: ["sit_$action.vrma"]})');
      mark('act $action');
      await _wait(5);
    }
    mark('done');
    await _wait(3);
  } catch (error, stack) {
    mark('FAIL $error $stack');
  }
  await Hive.close();
  exit(0);
}
