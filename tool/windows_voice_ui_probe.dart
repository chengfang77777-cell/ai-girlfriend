// Opt-in real-machine probe for streaming speech and the glass UI (Windows).
//
// Unlike windows_companion_probe.dart this one runs the real app on the real
// store, because it has to hear the real voice service:
//   * Qwen speech: time from "speak" to the first sound, cold and warm;
//   * chat stream -> speech: time from sending a message to her first sound
//     (the reply is NOT written to the chat history);
//   * vision: one description of a generated test picture (never the screen);
//   * UI states held for a moment so an outside script can take screenshots
//     (lines starting with "SHOT name x y w h"); PROBE_UI_ONLY=1 does only this;
//   * PROBE_BACKGROUNDS=1: every chat background in turn, with how smoothly the
//     page and Flutter keep up (frame intervals, raster time) and a screenshot.
//     Run with --release for meaningful timings.
//
// Keys are read from the app's own settings. An optional DASHSCOPE_KEY define
// is stored only when the setting is still empty; keys are never logged.
//
//   flutter run -d windows -t tool/windows_voice_ui_probe.dart \
//     --dart-define-from-file=<json with DASHSCOPE_KEY / PROBE_IMAGE>
//
// Result: <Documents>/windows-voice-ui-probe.log, exit code 0 on PASS.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/core/backgrounds.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:ai_girlfriend/domain/background_provider.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/pages/settings_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';
import 'package:ai_girlfriend/presentation/widgets/glass.dart';

Element? findElement(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (match(e)) {
      found = e;
      return;
    }
    e.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

Future<void> until(FutureOr<bool> Function() ready,
    {Duration timeout = const Duration(seconds: 60)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('Probe timed out');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// Presses the control that carries the given tooltip. Glass icon buttons are
/// pressed through their callback (synthetic pointer events are not delivered
/// reliably in profile builds); anything else is clicked like a mouse would.
Future<void> tapTooltip(String message) async {
  final button = findElement((e) =>
      e.widget is GlassIconButton &&
      (e.widget as GlassIconButton).tooltip == message);
  if (button != null) {
    final onPressed = (button.widget as GlassIconButton).onPressed;
    if (onPressed == null) throw StateError('"$message" is disabled');
    onPressed();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    return;
  }
  final element = findElement(
      (e) => e.widget is Tooltip && (e.widget as Tooltip).message == message);
  if (element == null) throw StateError('No control with tooltip "$message"');
  final box = element.renderObject! as RenderBox;
  final position = box.localToGlobal(box.size.center(Offset.zero));
  final binding = WidgetsBinding.instance;
  binding.handlePointerEvent(
      PointerDownEvent(position: position, kind: PointerDeviceKind.mouse));
  await Future<void>.delayed(const Duration(milliseconds: 60));
  binding.handlePointerEvent(
      PointerUpEvent(position: position, kind: PointerDeviceKind.mouse));
  await Future<void>.delayed(const Duration(milliseconds: 500));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-voice-ui-probe.log');
  await output.writeAsString('Streaming speech and glass UI\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  var exitCode = 0;
  final bridge = createDesktopBridge();
  try {
    await Hive.initFlutter();
    final storage = StorageService();
    await storage.init(bridge: bridge);
    app.globalStorageService = storage;
    // PROBE_UI_ONLY=1 skips every network call and only walks the UI states.
    const uiOnly = String.fromEnvironment('PROBE_UI_ONLY') == '1';
    // The companion stays off: this probe runs on the real chat history, and
    // she must not start talking on her own (and write to it) while it runs.
    app.companionAutoStart = false;

    const providedKey = String.fromEnvironment('DASHSCOPE_KEY');
    final savedKey =
        storage.getSetting<String>(AppConstants.dashscopeApiKeyKey) ?? '';
    if (savedKey.isEmpty && providedKey.isNotEmpty) {
      await storage.setSetting(AppConstants.dashscopeApiKeyKey, providedKey);
      await log('speech key: stored in the app settings');
    } else {
      await log('speech key: ${savedKey.isEmpty ? 'MISSING' : 'already set'}');
    }

    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const app.AiGirlfriendApp()));

    await until(() => findElement((e) => e.widget is HomePage) != null);
    final home = findElement((e) => e.widget is HomePage)!;
    final container = ProviderScope.containerOf(home);
    await until(() => findElement((e) => e.widget is AvatarDisplay) != null);
    final dynamic avatar =
        (findElement((e) => e.widget is AvatarDisplay)! as StatefulElement)
            .state;
    await until(() async {
      try {
        return await avatar.windowsController
                ?.executeScript('!!currentVrm?.expressionManager') ==
            true;
      } catch (_) {
        return false;
      }
    });
    await Future<void>.delayed(const Duration(seconds: 4));
    final character = container.read(currentCharacterProvider);
    if (character == null) throw StateError('No character selected');
    await log('model ready; character=${character.id}');

    Future<void> shot(String name) async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final rect = await bridge.windowRect();
      await log('SHOT $name ${rect?.x} ${rect?.y} ${rect?.width} ${rect?.height}');
      await Future<void>.delayed(const Duration(milliseconds: 2500));
    }

    await shot('home');

    // ---- 1. Speech: time to first sound, cold then warm.
    final voice = container.read(voiceNotifierProvider.notifier);
    if (uiOnly) {
      await log('speech / chat / vision: SKIPPED (UI only)');
    } else {
    if (!voice.streamingAvailable) {
      throw StateError('Streaming speech is not available (key or player)');
    }
    final lines = VoiceProfiles.forCharacter(character).lines;
    for (var i = 0; i < 2; i++) {
      final watch = Stopwatch()..start();
      int? firstSound;
      final subscription = container.listen<String?>(voiceStatusProvider,
          (previous, next) {
        if (next == '正在说话…') firstSound ??= watch.elapsedMilliseconds;
      });
      String? error;
      voice.onTtsError = (message) => error = message;
      await voice
          .speak(lines[i % lines.length], character: character)
          .timeout(const Duration(seconds: 90));
      subscription.close();
      if (error != null) throw StateError('Speech failed: $error');
      if (firstSound == null) throw StateError('Speech never started');
      await log('speech ${i == 0 ? 'cold' : 'warm'}: first sound after '
          '$firstSound ms, finished after ${watch.elapsedMilliseconds} ms '
          '(${lines[i % lines.length].length} chars)');
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }

    // ---- 2. Chat stream -> speech, end to end (nothing saved to history).
    final api = container.read(llmApiProvider);
    if (api == null) {
      await log('chat: SKIPPED, no chat model key configured');
    } else {
      final watch = Stopwatch()..start();
      int? firstDelta, firstSound;
      SpeechFeed? feed;
      final subscription = container.listen<String?>(voiceStatusProvider,
          (previous, next) {
        if (next == '正在说话…') firstSound ??= watch.elapsedMilliseconds;
      });
      // Same order as the home page: open the speech task while the model
      // is still thinking.
      feed = voice.beginSpeech(character);
      final result = await api.sendMessage(
        character: character,
        history: const [],
        userMessage: '我回来啦，今天有点累。',
        onMeta: (emotion, action) => feed?.emotion = emotion,
        onReplyDelta: (delta) {
          firstDelta ??= watch.elapsedMilliseconds;
          feed?.add(delta);
        },
      );
      final replyDone = watch.elapsedMilliseconds;
      feed?.finish();
      await feed?.done.timeout(const Duration(seconds: 90));
      subscription.close();
      await log('chat (${container.read(llmProviderProvider).name}): '
          'first words after $firstDelta ms, whole reply after $replyDone ms, '
          'first sound after $firstSound ms, '
          'reply length ${result['reply']?.length} chars, '
          'emotion=${result['emotion']} action=${result['action']}');
      if (feed == null) throw StateError('Reply was not streamed to speech');

      // ---- 3. Vision on a generated picture (never the real screen).
      const imagePath = String.fromEnvironment('PROBE_IMAGE');
      final vision = container.read(visionApiProvider);
      if (vision == null) {
        await log('vision: SKIPPED, no vision model key');
      } else if (imagePath.isEmpty || !File(imagePath).existsSync()) {
        await log('vision: SKIPPED, no test picture given');
      } else {
        final visionWatch = Stopwatch()..start();
        await log('vision model: ${vision.provider.name}');
        final note = await vision.describeScreen(
            await File(imagePath).readAsBytes(),
            hint: '记事本 · 测试画面');
        await log('vision: ${visionWatch.elapsedMilliseconds} ms, '
            'description="${note ?? ''}"');
        if (note == null || note.trim().isEmpty) {
          throw StateError('Vision returned nothing');
        }
      }
    }
    }

    // ---- 4. UI states for screenshots.
    final companion = container.read(companionControllerProvider);
    await log('companion: started=${companion.started} '
        'mode=${companion.mode.name} watching=${companion.watchingScreen}');
    if (companion.watchingScreen) {
      throw StateError('Must not watch the screen in plain chat');
    }
    await tapTooltip('收起聊天，只看她');
    await shot('collapsed');
    await tapTooltip('展开聊天记录');
    await tapTooltip('设置');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await shot('settings');
    // 设置页往下滚，把模型卡片和截图间隔都截下来
    final settingsPage = findElement((e) => e.widget is SettingsPage);
    ScrollableState? settingsScroll;
    void findScroll(Element e) {
      // The page has several scrollables (search box, section list): take the
      // longest vertical one, which is the content of the open section.
      if (e is StatefulElement && e.state is ScrollableState) {
        final state = e.state as ScrollableState;
        if (state.position.axis == Axis.vertical &&
            state.position.maxScrollExtent >
                (settingsScroll?.position.maxScrollExtent ?? 0)) {
          settingsScroll = state;
        }
      }
      e.visitChildren(findScroll);
    }

    settingsPage?.visitChildren(findScroll);
    final scroll = settingsScroll;
    if (scroll == null) throw StateError('Settings list not found');
    for (var page = 2; page <= 6; page++) {
      final position = scroll.position;
      position.jumpTo((position.pixels + position.viewportDimension * .85)
          .clamp(0, position.maxScrollExtent));
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await shot('settings$page');
    }
    await log('settings: vision=${container.read(visionProviderProvider).name} '
        'visionReady=${container.read(visionApiProvider) != null} '
        'tts=${container.read(ttsEngineIdProvider)} '
        'chat=${container.read(llmProviderProvider).name}');
    final navigator = Navigator.of(home);
    navigator.pop();
    await Future<void>.delayed(const Duration(milliseconds: 900));
    await tapTooltip('切换角色');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await shot('characters');
    navigator.pop();
    await Future<void>.delayed(const Duration(milliseconds: 600));

    // ---- 5. Chat backgrounds: smoothness and screenshots.
    if (const String.fromEnvironment('PROBE_BACKGROUNDS') == '1') {
      Future<dynamic> js(String script) async =>
          await avatar.windowsController.executeScript(script);
      final savedBackground = container.read(backgroundIdProvider);
      final timings = <FrameTiming>[];
      void collect(List<FrameTiming> batch) => timings.addAll(batch);
      SchedulerBinding.instance.addTimingsCallback(collect);
      String ms(num value) => value.toStringAsFixed(1);
      for (final preset in PresetBackgrounds.all) {
        final bake = await js('(()=>{const t=performance.now();'
            'window.setBackground(${jsonEncode(preset.id)});'
            'return performance.now()-t;})()') as num;
        // Tell Flutter too (in memory only, nothing is saved), so the glass
        // over dark scenes is the one the user would really see.
        container.read(backgroundIdProvider.notifier).state = preset.id;
        await until(() async =>
            ((await js('window.companionBackground.getState()'))
                as Map)['transition'] ==
            1);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        timings.clear();
        await js('(()=>{const b=window.companionBackground;'
            'const p=window.__perf={t:[],last:performance.now(),paint:0,paints:0,orig:b.frame};'
            'b.frame=function(s){const f=b.getState().frames,t=performance.now();p.orig(s);'
            'if(b.getState().frames!==f){p.paint+=performance.now()-t;p.paints++;}};'
            '(function tick(now){if(window.__perf!==p)return;p.t.push(now-p.last);p.last=now;'
            'requestAnimationFrame(tick);})(performance.now());return true;})()');
        await Future<void>.delayed(const Duration(seconds: 4));
        final web = await js('(()=>{const p=window.__perf;window.__perf=null;'
            'window.companionBackground.frame=p.orig;'
            'const t=p.t.slice(3).sort((a,b)=>a-b),n=t.length;'
            'return {n,avg:t.reduce((a,b)=>a+b,0)/Math.max(1,n),p95:t[Math.floor(n*.95)]||0,'
            'max:t[n-1]||0,slow:t.filter(x=>x>25).length,'
            'paint:p.paint/Math.max(1,p.paints),paints:p.paints};})()') as Map;
        final raster = [
          for (final t in timings) t.rasterDuration.inMicroseconds / 1000
        ]..sort();
        final build = [
          for (final t in timings) t.buildDuration.inMicroseconds / 1000
        ]..sort();
        num at(List<double> list, double q) =>
            list.isEmpty ? 0 : list[(list.length * q).floor().clamp(0, list.length - 1)];
        await log('background ${preset.id}: scenery ${ms(bake)} ms; '
            'page ${web['n']} frames in 4 s, interval avg ${ms(web['avg'] as num)} '
            'p95 ${ms(web['p95'] as num)} max ${ms(web['max'] as num)} ms, '
            '${web['slow']} over 25 ms; live layer ${(web['paint'] as num).toStringAsFixed(2)} ms '
            'x ${web['paints']}; flutter ${raster.length} frames, raster p50 '
            '${ms(at(raster, .5))} p95 ${ms(at(raster, .95))} max ${ms(at(raster, 1))} ms, '
            'build p95 ${ms(at(build, .95))} ms');
        await shot('bg_${preset.id}');
      }
      SchedulerBinding.instance.removeTimingsCallback(collect);
      container.read(backgroundIdProvider.notifier).state = savedBackground;
    }

    await log('PASS');
  } catch (e, stack) {
    exitCode = 1;
    await log('FAIL: $e\n$stack');
  } finally {
    try {
      await bridge.setTray(enabled: false);
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(exitCode);
  }
}
