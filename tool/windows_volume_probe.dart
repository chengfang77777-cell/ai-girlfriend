// Opt-in real-machine probe (Windows): does the volume of a looping recording
// really reach the speakers, and does one loop leave the volume of another one
// alone? Prints "STEP name" and waits; an outside script reads the level meters.
//
//   flutter run --profile -d windows -t tool/windows_volume_probe.dart
import 'dart:io';

import 'package:ai_girlfriend/data/loop_player.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-volume-probe.log');
  await output.writeAsString('');
  Future<void> step(String name) async {
    await Future<void>.delayed(const Duration(seconds: 2));
    await output.writeAsString('STEP $name\n',
        mode: FileMode.append, flush: true);
    await Future<void>.delayed(const Duration(seconds: 4));
  }

  const rain = 'ambience/heavy_rain.mp3', wind = 'ambience/breeze.mp3';
  await step('silence');
  final a = CrossfadeLoopPlayer(), b = CrossfadeLoopPlayer();
  await a.playLoopAsset(rain, 1);
  await step('rain at 1.0');
  await a.setVolume(.2);
  await step('rain at 0.2');
  await b.playLoopAsset(wind, 0);
  await step('rain at 0.2 with a silent wind');
  await a.setVolume(1);
  await step('rain at 1.0 with a silent wind');
  await a.dispose();
  await b.dispose();
  exit(0);
}
