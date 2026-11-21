// 预设角色音色的实测工具（纯 Dart，不启动应用）：
//   * 按 lib/data/voice_profiles.dart 里的声音描述，为每个预设角色准备专属音色
//     （账号里已有同一描述生成的音色就直接用，和应用里的规则一致）；
//   * 把每个角色会说的话合成出来，量语速和停顿；
//   * 台词先按应用里的规则柔化（感叹号换成句号或“～”）再合成；
//     加 --ab 时，同一句话再按原样合成一遍，对比柔化的效果。
//
// 百炼 API Key 从应用自己的设置里读（读的是设置文件的临时副本，不会改动原文件），
// 不会打印出来。应用正在运行时也可以用。
//
//   dart run tool/voice_tune_probe.dart <输出目录> [--ab] [--only=preset_01,preset_02]
//
// 输出：每句话一个 WAV、每个新建音色一个试听 WAV，以及 report.json。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/spoken_text.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:hive/hive.dart';

const host = 'dashscope.aliyuncs.com';
const model = 'qwen-audio-3.1-tts-flash';
const sampleRate = 24000;

late final String apiKey;

/// 对话模型常写出来的那种带感叹号的话：用来听柔化前后的差别。
const exclaimLines = [
  '你终于回来啦！今天怎么这么晚！我等了你好久！',
  '太好了！我就知道你一定可以的！',
];

/// 与 QwenTts.voicePrefix 一致：'ag' + FNV-1a(角色ID|声音描述) 的 8 位十六进制。
String voicePrefix(String characterId, String prompt) {
  var hash = 0x811c9dc5;
  for (final byte in utf8.encode('$characterId|$prompt')) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return 'ag${hash.toRadixString(16).padLeft(8, '0')}';
}

String uuid() {
  final random = Random.secure();
  String hex(int n) =>
      List.generate(n, (_) => random.nextInt(16).toRadixString(16)).join();
  return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
}

/// 从应用设置的副本里读出百炼 API Key。
Future<String> readApiKey() async {
  final documents = '${Platform.environment['USERPROFILE']}\\Documents';
  final source = File('$documents\\settings.hive');
  if (!source.existsSync()) {
    throw StateError('找不到应用的设置文件：${source.path}');
  }
  final temp = await Directory.systemTemp.createTemp('voice_tune_');
  try {
    await source.copy('${temp.path}\\settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    final key = (box.get('dashscope_api_key') as String? ?? '').trim();
    await box.close();
    await Hive.close();
    if (key.isEmpty) throw StateError('应用设置里还没有填阿里云百炼 API Key');
    return key;
  } finally {
    await temp.delete(recursive: true);
  }
}

Future<Map<String, dynamic>> customization(Map<String, dynamic> body) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
        Uri.parse('https://$host/api/v1/services/audio/tts/customization'));
    request.headers.set('Authorization', 'Bearer $apiKey');
    request.headers.contentType = ContentType.json;
    request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close();
    final data = jsonDecode(await utf8.decodeStream(response))
        as Map<String, dynamic>;
    data['_status'] = response.statusCode;
    return data;
  } finally {
    client.close();
  }
}

Uint8List wav(Uint8List pcm) {
  final header = ByteData(44);
  void tag(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      header.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder()
        ..add(header.buffer.asUint8List())
        ..add(pcm))
      .toBytes();
}

/// 语速（每秒汉字数）与停顿（毫秒）。首尾静音不算；连续 120 毫秒以上的安静算一次停顿。
Map<String, dynamic> analyze(Uint8List pcm, String text) {
  final samples = pcm.buffer.asInt16List(pcm.offsetInBytes, pcm.length ~/ 2);
  const frame = sampleRate ~/ 100; // 10 毫秒
  final frames = samples.length ~/ frame;
  final rms = List<double>.filled(frames, 0);
  var peak = 0.0;
  for (var f = 0; f < frames; f++) {
    var sum = 0.0;
    for (var i = 0; i < frame; i++) {
      final value = samples[f * frame + i] / 32768.0;
      sum += value * value;
    }
    rms[f] = sqrt(sum / frame);
    if (rms[f] > peak) peak = rms[f];
  }
  final threshold = max(peak * 0.04, 0.004);
  var first = 0, last = frames - 1;
  while (first < frames && rms[first] < threshold) {
    first++;
  }
  while (last > first && rms[last] < threshold) {
    last--;
  }
  final pauses = <int>[];
  var run = 0;
  for (var f = first; f <= last; f++) {
    if (rms[f] < threshold) {
      run++;
    } else {
      if (run >= 12) pauses.add(run * 10);
      run = 0;
    }
  }
  final chars = RegExp(r'[一-鿿]').allMatches(text).length;
  final total = (last - first + 1) * 10;
  final voiced = total - pauses.fold<int>(0, (a, b) => a + b);
  return {
    'speechMs': total,
    'chars': chars,
    'overall': total == 0 ? 0.0 : chars * 1000 / total,
    'articulation': voiced <= 0 ? 0.0 : chars * 1000 / voiced,
    'pausesMs': pauses,
  };
}

Future<Map<String, dynamic>> synthesize(String voice, String text,
    {String? instruction, double rate = 1.0}) async {
  final socket = await WebSocket.connect('wss://$host/api-ws/v1/inference',
      headers: {'Authorization': 'Bearer $apiKey'});
  final taskId = uuid();
  final audio = BytesBuilder();
  final done = Completer<void>();
  String? error;
  Map<String, dynamic> message(String action, Map<String, dynamic> payload) => {
        'header': {'action': action, 'task_id': taskId, 'streaming': 'duplex'},
        'payload': payload,
      };
  socket.listen((event) {
    if (event is List<int>) {
      audio.add(event);
      return;
    }
    final header = (jsonDecode(event as String) as Map)['header'] as Map;
    switch (header['event']) {
      case 'task-started':
        socket
          ..add(jsonEncode(message('continue-task', {
            'input': {'text': text}
          })))
          ..add(jsonEncode(
              message('finish-task', {'input': <String, dynamic>{}})));
      case 'task-finished':
        if (!done.isCompleted) done.complete();
      case 'task-failed':
        error = '${header['error_code']}: ${header['error_message']}';
        if (!done.isCompleted) done.complete();
    }
  }, onDone: () {
    if (!done.isCompleted) done.complete();
  }, onError: (Object e) {
    error = '$e';
    if (!done.isCompleted) done.complete();
  });
  socket.add(jsonEncode(message('run-task', {
    'task_group': 'audio',
    'task': 'tts',
    'function': 'SpeechSynthesizer',
    'model': model,
    'parameters': {
      'text_type': 'PlainText',
      'voice': voice,
      'format': 'pcm',
      'sample_rate': sampleRate,
      'volume': 50,
      'rate': rate,
      'pitch': 1.0,
      if (instruction != null && instruction.isNotEmpty)
        'instruction': instruction,
    },
    'input': <String, dynamic>{},
  })));
  await done.future.timeout(const Duration(seconds: 60), onTimeout: () {
    error = 'timeout';
  });
  await socket.close();
  final pcm = audio.toBytes();
  return {'error': error, 'pcm': pcm, ...analyze(pcm, text)};
}

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.startsWith('--')) {
    stderr.writeln('用法：dart run tool/voice_tune_probe.dart <输出目录> '
        '[--ab] [--only=preset_01,preset_02]');
    exit(64);
  }
  final outDir = Directory(args.first)..createSync(recursive: true);
  final ab = args.contains('--ab');
  final only = args
      .where((a) => a.startsWith('--only='))
      .expand((a) => a.substring(7).split(','))
      .toSet();
  apiKey = await readApiKey();

  final report = <Map<String, dynamic>>[];
  for (final MapEntry(key: id, value: profile)
      in VoiceProfiles.presets.entries) {
    if (only.isNotEmpty && !only.contains(id)) continue;
    // 与 QwenTts.prefixOf 一致：预设角色用写死的前缀
    final prefix = profile.prefix ?? voicePrefix(id, profile.prompt);
    final entry = <String, dynamic>{
      'id': id,
      'prefix': prefix,
      'promptChars': profile.prompt.length,
    };
    report.add(entry);

    final listed = await customization({
      'model': 'voice-enrollment',
      'input': {
        'action': 'list_voice',
        'prefix': prefix,
        'page_size': 10,
        'page_index': 0,
      },
    });
    final existing = ((listed['output'] as Map?)?['voice_list'] as List? ?? [])
        .cast<Map<String, dynamic>>()
        .where((v) =>
            (v['voice_id'] as String).startsWith('$model-vd-$prefix-') &&
            v['status'] == 'OK')
        .toList();
    String voice;
    if (existing.isNotEmpty) {
      voice = existing.first['voice_id'] as String;
      entry['voice'] = 'reused';
    } else {
      final created = await customization({
        'model': 'voice-enrollment',
        'input': {
          'action': 'create_voice',
          'target_model': model,
          'voice_prompt': profile.prompt,
          'preview_text': profile.previewText,
          'prefix': prefix,
          'language_hints': ['zh'],
        },
        'parameters': {'sample_rate': sampleRate, 'response_format': 'wav'},
      });
      final output = created['output'] as Map<String, dynamic>?;
      if (output == null || output['voice_id'] == null) {
        entry['voice'] = 'FAILED ${created['_status']} ${created['code']} '
            '${created['message']}';
        continue;
      }
      voice = output['voice_id'] as String;
      entry['voice'] = 'created';
      final data = (output['preview_audio'] as Map?)?['data'] as String?;
      if (data != null) {
        File('${outDir.path}/$id-preview.wav')
            .writeAsBytesSync(base64Decode(data));
      }
    }

    final lines = <Map<String, dynamic>>[];
    entry['lines'] = lines;
    final texts = [...profile.lines, ...exclaimLines];
    for (var i = 0; i < texts.length; i++) {
      final text = texts[i];
      final softened = SpokenTextFilter.clean(text);
      for (final withInstruction in [true, if (ab && softened != text) false]) {
        final result = await synthesize(voice, withInstruction ? softened : text,
            rate: profile.rate);
        final pcm = result.remove('pcm') as Uint8List;
        final name = '$id-$i${withInstruction ? '' : '-raw'}';
        if (pcm.isNotEmpty) {
          File('${outDir.path}/$name.wav').writeAsBytesSync(wav(pcm));
        }
        lines.add({
          'line': i,
          'instruction': withInstruction,
          'text': text,
          ...result,
        });
      }
    }
  }

  File('${outDir.path}/report.json')
      .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
  for (final entry in report) {
    stdout.writeln('== ${entry['id']} ${entry['prefix']} 音色=${entry['voice']} '
        '描述 ${entry['promptChars']} 字');
    for (final line in (entry['lines'] as List? ?? const [])) {
      final m = line as Map<String, dynamic>;
      stdout.writeln('  第 ${m['line']} 句 ${m['instruction'] ? '柔化后' : '原样'}'
          '${m['error'] == null ? '' : ' 出错=${m['error']}'}'
          ' ${m['chars']} 字 ${(m['speechMs'] as int) / 1000} 秒'
          ' 整体 ${(m['overall'] as num).toStringAsFixed(2)} 字/秒'
          ' 去停顿 ${(m['articulation'] as num).toStringAsFixed(2)} 字/秒'
          ' 停顿 ${m['pausesMs']}');
    }
  }
}
