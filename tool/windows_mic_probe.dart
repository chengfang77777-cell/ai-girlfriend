// 实机检查麦克风列表和按设备打开（不录音、不保存声音，只看有没有数据和音量）。
//
//   flutter build windows --profile -t tool/windows_mic_probe.dart
//   PROBE_OUT=<目录> PROBE_MIC=<设备名里的几个字> build/windows/x64/runner/Profile/ai_girlfriend.exe
//
// 结果写在 <目录>/mic.txt。PROBE_MIC 不填就只列设备。
import 'dart:io';
import 'dart:math' as math;

import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/mimo_asr.dart';
import 'package:flutter/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final out = File('${Platform.environment['PROBE_OUT'] ?? '.'}/mic.txt');
  final lines = StringBuffer();
  final bridge = WindowsDesktopBridge();
  await bridge.setWindowVisible(false);
  final watch = Stopwatch()..start();
  final devices = await bridge.micDevices();
  lines.writeln('列设备用了 ${watch.elapsedMilliseconds} 毫秒');
  for (final d in devices) {
    lines.writeln('${d.name} · 默认=${d.isDefault} 静音=${d.muted} '
        '音量=${d.volume.toStringAsFixed(2)} 编号长度=${d.id.length}');
  }
  final wanted = Platform.environment['PROBE_MIC'] ?? '';
  final device = wanted.isEmpty
      ? null
      : devices.where((d) => d.name.contains(wanted)).firstOrNull;
  if (device != null) {
    var chunks = 0, bytes = 0;
    var peak = 0.0;
    final listening = bridge.micChunks.listen((chunk) {
      chunks++;
      bytes += chunk.length;
      peak = math.max(peak, pcm16Rms(chunk));
    });
    final ok = await bridge.micStart(device: device.id);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await bridge.micStop();
    await listening.cancel();
    lines.writeln('打开「${device.name}」=$ok，1.5 秒收到 $chunks 块、$bytes 字节，'
        '峰值音量 ${peak.round()}');
  }
  await out.writeAsString(lines.toString());
  exit(0);
}
