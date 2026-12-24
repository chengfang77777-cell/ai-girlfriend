// 真实截图探针（仅 Windows）：检查游戏陪伴要的“整张 + 放大图”。
// 截图只在内存里检查，不存盘、不上传；只写下尺寸、大小和耗时。
//
//   flutter build windows --profile -t tool/windows_game_capture_probe.dart
//   PROBE_OUT=<目录> ai_girlfriend.exe
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/domain/companion/game_profile.dart';
import 'package:flutter/widgets.dart';

Future<ui.Image> _decode(List<int> jpeg) async =>
    (await (await ui.instantiateImageCodec(Uint8List.fromList(jpeg)))
            .getNextFrame())
        .image;

/// 放大图第一块和整张图同一位置的平均色差（0~255）；位置取错了会很大。
Future<double> _firstCropError(
    ui.Image full, ui.Image detail, HudRegion r) async {
  final a = (await full.toByteData())!, b = (await detail.toByteData())!;
  final w = full.width * r.width / 1000, h = full.height * r.height / 1000;
  final scale = detail.width / w;
  final height = (h * scale).floor();
  var total = 0.0, count = 0;
  for (var y = 8; y < height - 8; y += 5) {
    for (var x = 8; x < detail.width - 8; x += 5) {
      final fx = (full.width * r.x / 1000 + x / scale).floor();
      final fy = (full.height * r.y / 1000 + y / scale).floor();
      for (var c = 0; c < 3; c++) {
        total += (a.getUint8((fy * full.width + fx) * 4 + c) -
                b.getUint8((y * detail.width + x) * 4 + c))
            .abs();
        count++;
      }
    }
  }
  return total / count;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox());
  final log =
      File('${Platform.environment['PROBE_OUT']}/game_capture.log').openWrite();
  var code = 0;
  try {
    await Future<void>.delayed(const Duration(seconds: 1));
    final bridge = WindowsDesktopBridge();
    for (final profile in GameProfile.all) {
      final times = <int>[];
      late ScreenShot shot;
      for (var i = 0; i < 5; i++) {
        final watch = Stopwatch()..start();
        final next = await bridge.captureGame(crops: profile.crops);
        if (next == null || next.detail == null) {
          throw StateError('${profile.id}: 没截到');
        }
        times.add(watch.elapsedMilliseconds);
        shot = next;
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
      final full = await _decode(shot.jpeg);
      final detail = await _decode(shot.detail!);
      if (full.width != shot.width || full.width > 1600) {
        throw StateError('${profile.id}: 整张尺寸不对 ${full.width}');
      }
      if (detail.width != 960 || detail.height > 1600) {
        throw StateError('${profile.id}: 放大图尺寸不对');
      }
      // 每块都核对一遍：单独截这一块，和整张图比
      final errors = <String>[];
      for (final r in profile.regions) {
        final one = await bridge
            .captureGame(crops: [r.x, r.y, r.width, r.height]);
        final error = await _firstCropError(
            await _decode(one!.jpeg), await _decode(one.detail!), r);
        errors.add(error.toStringAsFixed(1));
        if (error > 20) throw StateError('${profile.id}: ${r.label} 位置不对 $error');
      }
      times.sort();
      log.writeln('${profile.id}: 整张 ${full.width}x${full.height} '
          '${shot.jpeg.length ~/ 1024}KB，放大图 ${detail.width}x${detail.height} '
          '${shot.detail!.length ~/ 1024}KB，中位 ${times[2]}ms，'
          '各块色差 ${errors.join(' ')}');
    }
    log.writeln('PASS');
  } catch (error) {
    code = 1;
    log.writeln('FAIL $error');
  }
  await log.close();
  exit(code);
}
