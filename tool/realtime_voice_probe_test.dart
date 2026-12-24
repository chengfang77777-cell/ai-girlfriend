// 给千问实时语音试音色：按几种声音描述各做一个音色，用实时模型念同一句台词，存成 WAV 来比较。
//
//   flutter test tool/realtime_voice_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
//     --dart-define=PROMPTS=<JSON：{"preset_01/A": "声音描述", …；"preset_01/now": ""}>
//     --dart-define=OUT=<输出目录>
//
// 描述留空表示用应用里现在的专属音色（只读，不动它）；写成 `sample:<录音路径>` 表示拿这段录音复刻。
// 台词默认是角色自己会说的几句，加 --dart-define=LINES=<用 / 隔开的几句> 换成别的：同一句平常话
// --dart-define=DESIGN=<用 / 隔开的几句> 换设计音色时的试读台词：它会带偏嗓子，“哼，才不是”这类
// 冲的话做出来的声音又紧又粗，用平和的话做出来才柔滑。
// 平常话最能听出七个人的声音分不分得开（角色台词本身就带性格，会让人觉得声音也不一样）。
// 密钥从设置的临时副本里读，不打印；
// 试出来的音色用完就删，只删这里自己建的。设计和复刻音色官方不收费，念台词走实时模型的免费额度。
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen_realtime_tts.dart';
import 'package:ai_girlfriend/data/qwen_tts.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:flutter_test/flutter_test.dart';

import 'key_storage.dart';

const _out = String.fromEnvironment('OUT');
const _lines = String.fromEnvironment('LINES');
const _design = String.fromEnvironment('DESIGN');

Uint8List _wav(List<int> pcm, int rate) {
  final head = ByteData(44);
  void tag(int at, String text) {
    for (var i = 0; i < 4; i++) {
      head.setUint8(at + i, text.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  head.setUint32(4, 36 + pcm.length, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  head.setUint32(16, 16, Endian.little);
  head.setUint16(20, 1, Endian.little);
  head.setUint16(22, 1, Endian.little);
  head.setUint32(24, rate, Endian.little);
  head.setUint32(28, rate * 2, Endian.little);
  head.setUint16(32, 2, Endian.little);
  head.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  head.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...head.buffer.asUint8List(), ...pcm]);
}

void main() {
  test('voices', () async {
    HttpOverrides.global = null;
    final jobs = (jsonDecode(File(const String.fromEnvironment('PROMPTS'))
            .readAsStringSync()) as Map)
        .cast<String, String>();
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final key = ApiKeys(storage).read(ModelRole.tts, 'dashscope');
    expect(key, isNotEmpty, reason: '没有填百炼的密钥');
    final voices = QwenTts(storage: storage, apiKey: () => key);
    final made = <String>[];
    Future<void> one(String name, String prompt) async {
      final character = PresetCharacters.getPresets()
          .firstWhere((c) => c.id == name.split('/').first);
      final profile = VoiceProfiles.forRealtime(character);
      final file = '$_out/${name.replaceAll('/', '_')}';
      final tts = QwenRealtimeTts(storage: storage, apiKey: () => key);
      try {
        String voice;
        if (prompt.isEmpty) {
          voice = tts.cachedVoice(character) ?? '';
          if (voice.isEmpty) {
            print('$name 还没有专属音色');
            return;
          }
        } else if (prompt.startsWith('sample:')) {
          final path = prompt.substring(7);
          voice = await voices.cloneVoice(
              File(path).readAsBytesSync(), QwenRealtimeTts.model, 'probe',
              mime: path.endsWith('.mp3') ? 'audio/mpeg' : 'audio/wav');
          made.add(voice);
        } else {
          final tried = VoiceProfile(
              prompt: prompt,
              lines: _design.isEmpty ? profile.lines : _design.split('/'));
          final sample = await voices.designSample(tried, 'probe');
          File('${file}_design.wav').writeAsBytesSync(sample);
          voice = await voices.cloneVoice(sample, QwenRealtimeTts.model, 'probe');
          made.add(voice);
        }
        final pcm = <int>[];
        final session = await tts.start(character: character, voice: voice);
        final done = Completer<void>();
        session.audio.listen(pcm.addAll,
            onDone: done.complete, onError: done.completeError);
        (_lines.isEmpty ? profile.lines : _lines.split('/'))
            .forEach(session.addText);
        session.finish();
        await session.ready; // 第一声之前的错误只在这里报
        await done.future.timeout(const Duration(seconds: 60));
        File('$file.wav').writeAsBytesSync(_wav(pcm, tts.audioSampleRate));
        print('$name ${(pcm.length / 48000).toStringAsFixed(1)} 秒');
      } catch (error) {
        print('$name 失败：${'$error'.replaceAll(key, '***')}');
      } finally {
        tts.dispose();
      }
    }

    try {
      final queue = jobs.entries.toList();
      await Future.wait([
        for (var worker = 0; worker < 4; worker++)
          () async {
            while (queue.isNotEmpty) {
              final job = queue.removeAt(0);
              await one(job.key, job.value);
            }
          }()
      ]);
    } finally {
      await voices.deleteVoices(made);
      voices.dispose();
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 9)));
}
