// Opt-in native probe for the desktop companion bridge (Windows only).
//
// Uses a temporary store and never contacts a model. It exercises the real
// runner: foreground window, idle time, screen capture, pet window mode,
// hide / show, speech playback while hidden, tray, push-to-talk key and the
// microphone. The screenshot and the microphone audio are checked in memory
// and thrown away; nothing is written to disk except the result log.
//
//   flutter run -d windows -t tool/windows_companion_probe.dart
//
// Result: <Documents>/windows-companion-probe.log, exit code 0 on PASS.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';

Element findElement(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (match(e)) {
      found = e;
      return;
    }
    e.visitChildren(visit);
  }

  visit(WidgetsBinding.instance.rootElement!);
  if (found == null) throw StateError('Widget not mounted');
  return found!;
}

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> until(Future<bool> Function() ready,
    {Duration timeout = const Duration(seconds: 40)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('Probe timed out');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// A very quiet 0.6 s tone: enough for the viewer to report start and end.
Uint8List quietTone() {
  const sampleRate = 16000;
  final samples = (sampleRate * 0.6).round();
  final pcm = ByteData(samples * 2);
  for (var i = 0; i < samples; i++) {
    final value = (math.sin(2 * math.pi * 440 * i / sampleRate) * 400).round();
    pcm.setInt16(i * 2, value, Endian.little);
  }
  return wavFromPcm16(pcm.buffer.asUint8List());
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-companion-probe.log');
  await output.writeAsString('Desktop companion native bridge\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  final temp = await Directory.systemTemp.createTemp('companion_probe_');
  Hive.init(temp.path);
  var exitCode = 0;
  final storage = StorageService();
  final bridge = WindowsDesktopBridge();
  try {
    await storage.init(keyDirectoryProvider: () async => temp);
    await storage.setSetting(AppConstants.autoPlayKey, false);
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      currentCharacterIdProvider.overrideWith((ref) => 'preset_01'),
      llmApiProvider.overrideWithValue(null),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const MaterialApp(home: HomePage())));
    await Future<void>.delayed(const Duration(seconds: 1));
    final dynamic avatar =
        (findElement((e) => e.widget is AvatarDisplay) as StatefulElement)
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
    await log('model ready');

    // 1. Foreground window and idle time.
    final foreground = await bridge.foregroundInfo();
    check(foreground.process.endsWith('.exe'),
        'Foreground process missing: "${foreground.process}"');
    final idle = await bridge.idleSeconds();
    check(idle >= 0 && idle < 86400, 'Idle seconds out of range: $idle');
    await log('foreground: process=${foreground.process} '
        'titleLength=${foreground.title.length} '
        'fullscreen=${foreground.fullscreen} self=${foreground.isSelf}; '
        'idle=${idle}s');

    // 2. Screen capture (checked in memory, never saved).
    final shot = await bridge.captureScreen();
    check(shot != null, 'captureScreen returned nothing');
    final jpeg = shot!.jpeg;
    check(jpeg.length > 4000, 'JPEG suspiciously small: ${jpeg.length}');
    check(jpeg[0] == 0xFF && jpeg[1] == 0xD8, 'Missing JPEG start marker');
    check(jpeg[jpeg.length - 2] == 0xFF && jpeg[jpeg.length - 1] == 0xD9,
        'Missing JPEG end marker');
    check(shot.width > 0 && shot.width <= 1280 && shot.height > 0,
        'Unexpected size ${shot.width}x${shot.height}');
    check(shot.thumb.length == 256, 'Thumbnail size ${shot.thumb.length}');
    final lowest = shot.thumb.reduce(math.min);
    final highest = shot.thumb.reduce(math.max);
    check(highest - lowest > 8, 'Screenshot looks blank ($lowest..$highest)');
    final again = await bridge.captureScreen(maxWidth: 640, quality: 50);
    check(again != null && again.width <= 640 && again.jpeg.length < jpeg.length,
        'Smaller capture was not smaller');
    await log('capture: ${shot.width}x${shot.height}, ${jpeg.length} bytes; '
        '640px: ${again!.jpeg.length} bytes; '
        'thumb difference between two captures: '
        '${ScreenSense.thumbDifference(shot.thumb, again.thumb).toStringAsFixed(1)}');

    // 3. Pet window mode and back.
    final normal = await bridge.windowRect();
    check(normal != null && normal.visible, 'Window should start visible');
    await bridge.setPetMode(true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final pet = await bridge.windowRect();
    check(pet != null && pet.visible, 'Pet window not visible');
    check(pet!.width < normal!.width && pet.height < normal.height,
        'Pet window did not shrink: ${pet.width}x${pet.height}');
    check((pet.width / pet.height - 340 / 500).abs() < 0.02,
        'Pet window has the wrong shape: ${pet.width}x${pet.height}');
    check(
        await avatar.windowsController
                ?.executeScript('!!currentVrm?.expressionManager') ==
            true,
        'Model was lost when entering pet mode');
    await log('pet mode: ${pet.width}x${pet.height} at (${pet.x}, ${pet.y})');
    await bridge.setPetMode(false);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    final restored = await bridge.windowRect();
    check(
        restored != null &&
            restored.visible &&
            restored.width == normal.width &&
            restored.height == normal.height &&
            restored.x == normal.x &&
            restored.y == normal.y,
        'Window was not restored: $restored vs $normal');
    await log('pet mode off: restored to ${restored!.width}x${restored.height}');

    // 4. Hidden window keeps talking: speech must start and finish while the
    //    window is hidden (that is all she has during a full-screen game).
    await bridge.setWindowVisible(false);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    check((await bridge.windowRect())?.visible == false, 'Window did not hide');
    final watch = Stopwatch()..start();
    await (avatar.playAudio(quietTone()) as Future<void>)
        .timeout(const Duration(seconds: 20));
    await log('speech while hidden: played to the end in '
        '${watch.elapsedMilliseconds} ms');
    await bridge.setWindowVisible(true);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    check((await bridge.windowRect())?.visible == true, 'Window did not return');
    await log('hide / show: ok');

    // 5. Tray icon and push-to-talk polling can be switched on and off.
    await bridge.setTray(enabled: true, tooltip: 'probe', items: const [
      TrayItem('toggle', '显示 / 隐藏她'),
      TrayItem('sep', '-'),
      TrayItem('quit', '退出', checked: true),
    ]);
    await bridge.setPushToTalkKey(0xA3);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await bridge.setPushToTalkKey(0);
    await bridge.setTray(enabled: false);
    await log('tray and push-to-talk key: ok');

    // 6. Microphone: 0.8 s of audio, measured and discarded.
    final chunks = <Uint8List>[];
    final subscription = bridge.micChunks.listen(chunks.add);
    final micOn = await bridge.micStart();
    if (micOn) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      await bridge.micStop();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final bytes = chunks.fold<int>(0, (sum, chunk) => sum + chunk.length);
      check(chunks.length >= 4 && bytes >= 3200 * 4,
          'Too little microphone audio: ${chunks.length} chunks, $bytes bytes');
      check(chunks.every((chunk) => chunk.length.isEven),
          'Microphone chunk is not whole 16-bit samples');
      final levels = chunks.map(pcm16Rms).toList();
      await log('microphone: ${chunks.length} chunks, $bytes bytes, '
          'level ${levels.reduce(math.min).toStringAsFixed(0)}'
          '..${levels.reduce(math.max).toStringAsFixed(0)}');
      final before = chunks.length;
      await Future<void>.delayed(const Duration(milliseconds: 400));
      check(chunks.length == before, 'Microphone kept running after stop');
    } else {
      await log('microphone: WARNING no usable recording device, skipped');
    }
    await subscription.cancel();

    await log('PASS: desktop bridge works on this machine');
  } catch (e, stack) {
    exitCode = 1;
    await log('FAIL: $e\n$stack');
  } finally {
    try {
      await bridge.setWindowVisible(true);
      await bridge.setTray(enabled: false);
      await bridge.micStop();
    } catch (_) {}
    runApp(const SizedBox.shrink());
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await Hive.close();
    await temp.delete(recursive: true);
    exit(exitCode);
  }
}
