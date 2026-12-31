// 千问 4 代语音（百炼 2026-12-30 上线）的真实接口探针：
//   * 识别：几句喊名字、打游戏的话，千问 4 和豆包 2.5 各认一遍（可叠噪声：NOISE=1.2），比名字认得准不准、说完多久出字；
//   * 合成：拿应用自带的录音给 qwen-audio-4-tts 复刻音色，量第一块声音要多久，存成 WAV 试听。
// 走应用自己的类，不启动界面、不写聊天记录。密钥从设置的临时副本里读，不打印。
//
//   flutter test tool/qwen4_speech_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
//     --dart-define=OUT=<存录音的目录> [--dart-define=PART=asr|tts|app]
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/doubao_asr.dart';
import 'package:ai_girlfriend/data/doubao_tts.dart' show JsonObjectSplitter;
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen4_tts.dart';
import 'package:ai_girlfriend/data/qwen_asr.dart';
import 'package:ai_girlfriend/data/qwen_realtime_tts.dart';
import 'package:ai_girlfriend/data/qwen_tts.dart';
import 'package:ai_girlfriend/data/speech_recognizer.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:ai_girlfriend/models/character_names.dart';
import 'package:flutter_test/flutter_test.dart';

import 'key_storage.dart';

Future<Uint8List> _speechPcm(String key, String text) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
        Uri.parse('https://openspeech.bytedance.com/api/v3/tts/unidirectional'));
    request.headers
      ..set('Content-Type', 'application/json')
      ..set('X-Api-Key', key)
      ..set('X-Api-Resource-Id', 'seed-tts-2.0');
    request.add(utf8.encode(jsonEncode({
      'user': {'uid': 'probe'},
      'req_params': {
        'text': text,
        'speaker': 'zh_female_xiaohe_uranus_bigtts',
        'audio_params': {'format': 'pcm', 'sample_rate': 16000},
      },
    })));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    final out = BytesBuilder();
    for (final object in JsonObjectSplitter().add(body)) {
      final data = jsonDecode(object)['data'];
      if (data is String) out.add(base64Decode(data));
    }
    return out.toBytes();
  } finally {
    client.close();
  }
}

Future<(String, int, int)> _recognize(
    SpeechRecognizer recognizer, Uint8List pcm) async {
  var partials = 0;
  final session = recognizer.start(onPartial: (_) => partials++);
  for (var offset = 0; offset < pcm.length; offset += 3200) {
    final end = offset + 3200 > pcm.length ? pcm.length : offset + 3200;
    session.addAudio(Uint8List.sublistView(pcm, offset, end));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  final watch = Stopwatch()..start();
  try {
    return (await session.finish(), watch.elapsedMilliseconds, partials);
  } catch (error) {
    return ('出错：$error', watch.elapsedMilliseconds, partials);
  }
}

/// 叠上一层低沉的嗡嗡声加一点白噪声（像风扇、游戏音效），[level] 是相对说话声的响度。
Uint8List _noisy(Uint8List pcm, double level) {
  if (level <= 0) return pcm;
  final random = Random(7);
  final view = ByteData.sublistView(Uint8List.fromList(pcm));
  final count = pcm.length ~/ 2;
  var power = 0.0;
  for (var i = 0; i < count; i++) {
    power += pow(view.getInt16(i * 2, Endian.little), 2);
  }
  final loud = sqrt(power / count) * level;
  var low = 0.0;
  for (var i = 0; i < count; i++) {
    final white = random.nextDouble() * 2 - 1;
    low = low * .95 + white * .05;
    final noise = loud * (low * 7 + white * .6);
    final value = view.getInt16(i * 2, Endian.little) + noise.round();
    view.setInt16(i * 2, value.clamp(-32768, 32767), Endian.little);
  }
  return view.buffer.asUint8List();
}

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
  head
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tag(36, 'data');
  head.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...head.buffer.asUint8List(), ...pcm]);
}

void main() {
  const dataPath = String.fromEnvironment('DATA_PATH');
  const out = String.fromEnvironment('OUT');
  // 0 = 安静；1 = 噪声和说话声一样响
  const noiseLevel = String.fromEnvironment('NOISE', defaultValue: '0');
  final noise = double.parse(noiseLevel);
  const part = String.fromEnvironment('PART');
  const rounds = int.fromEnvironment('VOICES', defaultValue: 3);
  const repeats = int.fromEnvironment('REPEATS', defaultValue: 2);
  const settle = Duration(seconds: int.fromEnvironment('SETTLE'));
  const gap = Duration(seconds: int.fromEnvironment('GAP'));
  final presets = {for (final c in PresetCharacters.getPresets()) c.id: c};

  test('recognition', skip: part != '' && part != 'asr', () async {
    final storage = await CopiedSettings.open(dataPath);
    try {
      final keys = ApiKeys(storage);
      final doubaoKey = keys.read(ModelRole.asr, 'doubao_speech');
      final qwenKey = keys.read(ModelRole.asr, 'dashscope');
      final lines = <(String, String)>[
        ('preset_03', '夏柠，你看这个怎么样'),
        ('preset_02', '小满，快过来帮我看看'),
        ('preset_01', '苏晚，你在干嘛呢'),
        ('preset_05', '温念，我先去睡了'),
        ('preset_04', '沈知意，你觉得呢'),
        ('preset_07', '蕾姆，对面残血了，我去拆包'),
        ('preset_06', '今天复习傅里叶变换，明天早上九点有考试'),
      ];
      var qwenHits = 0, doubaoHits = 0;
      for (final (id, text) in lines) {
        final character = presets[id]!;
        final pcm = _noisy(await _speechPcm(doubaoKey, text), noise);
        List<String> hot() =>
            [...CharacterNames.hotwordsOf(character), '残血', '拆包'];
        final results = await Future.wait([
          _recognize(QwenAsr(apiKey: () => qwenKey, hotwords: hot), pcm),
          _recognize(DoubaoAsr(apiKey: () => doubaoKey, hotwords: hot), pcm),
        ]);
        if (CharacterNames.isCalledIn(character, results[0].$1)) qwenHits++;
        if (CharacterNames.isCalledIn(character, results[1].$1)) doubaoHits++;
        // ignore: avoid_print
        print('「$text」\n   千问4 ${results[0]}\n   豆包  ${results[1]}');
      }
      // ignore: avoid_print
      print('认出名字：千问4 $qwenHits/6，豆包 $doubaoHits/6');
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('synthesis', skip: part != '' && part != 'tts', () async {
    final storage = await CopiedSettings.open(dataPath);
    try {
      final key = ApiKeys(storage).read(ModelRole.tts, 'dashscope');
      const model = 'qwen-audio-4-tts';
      final tts = QwenTts(storage: storage, apiKey: () => key, modelId: model);
      const samples = {
        'preset_03': ('preset_03_10', '这道题你先自己想，想不出来再问我。'),
        'preset_04': ('preset_04_1', '回来啦？外套给我，先坐一会儿。'),
        'preset_05': ('preset_05_1', '我给你留了一盏灯，别熬太晚哦。'),
      };
      for (final MapEntry(key: id, value: (sample, line))
          in samples.entries.take(rounds)) {
        final watch = Stopwatch()..start();
        final voice = await tts.cloneVoice(
            await File('assets/voices/$sample.mp3').readAsBytes(),
            model,
            'probe',
            mime: 'audio/mpeg');
        final cloned = watch.elapsedMilliseconds;
        await Future<void>.delayed(settle);
        watch.reset();
        try {
          for (var round = 0; round < repeats; round++) {
            if (round > 0) await Future<void>.delayed(gap);
            watch.reset();
            final session = await tts.open(voice: voice);
            session
              ..addText(line)
              ..finish();
            await session.ready;
            final first = watch.elapsedMilliseconds;
            final pcm = [await for (final chunk in session.audio) ...chunk];
            // ignore: avoid_print
            print('$id 复刻 ${cloned}ms，第 ${round + 1} 句第一块 ${first}ms，'
                '${(pcm.length / 48000).toStringAsFixed(1)} 秒');
            await File('$out/${id}_$round.wav').writeAsBytes(_wav(pcm, 24000));
          }
        } catch (error) {
          // ignore: avoid_print
          print('$id 复刻 ${cloned}ms，合成出错：$error');
        } finally {
          await tts.deleteVoices([voice]);
        }
      }
      // 系统音色对照：看慢的是模型还是复刻出来的音色
      for (final line in ['你好呀，今天过得怎么样？', '我在呢，慢慢说。']) {
        final watch = Stopwatch()..start();
        final session = await tts.open(voice: 'longanlingxin_v4');
        final opened = watch.elapsedMilliseconds;
        session
          ..addText(line)
          ..finish();
        await session.ready;
        // ignore: avoid_print
        print('系统音色：连接 ${opened}ms，第一块 ${watch.elapsedMilliseconds}ms');
        await session.audio.drain<void>();
      }
      tts.dispose();
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  // 应用里真正用的那条路：七个人都做好音色，各念一句自己的台词
  test('app engine', skip: part != 'app', () async {
    final storage = await CopiedSettings.open(dataPath);
    try {
      String key() => ApiKeys(storage).read(ModelRole.tts, 'dashscope');
      final realtime = QwenRealtimeTts(storage: storage, apiKey: key);
      Future<Uint8List> load(String asset) => File(asset).readAsBytes();
      Qwen4Tts build() => Qwen4Tts(
          storage: storage,
          apiKey: key,
          realtime: realtime,
          loadSample: load);
      final tts = build();
      final watch = Stopwatch()..start();
      await tts.prepareAll(presets.values);
      // ignore: avoid_print
      print('七个人的音色 ${watch.elapsedMilliseconds}ms');
      for (final character in presets.values) {
        final voice = await tts.ensureVoice(character);
        watch.reset();
        final session = await tts.start(character: character, voice: voice);
        session
          ..addText(VoiceProfiles.forCharacter(character).lines.first)
          ..finish();
        await session.ready;
        final first = watch.elapsedMilliseconds;
        final pcm = [await for (final chunk in session.audio) ...chunk];
        // ignore: avoid_print
        print('${character.id} 专属音色 ${voice != tts.fallbackVoiceId}，第一块 ${first}ms，'
            '${(pcm.length / 48000).toStringAsFixed(1)} 秒');
        await File('$out/app_${character.id}.wav')
            .writeAsBytes(_wav(pcm, 24000));
      }
      // 换了电脑：本机没记过，也能从账号里找回同一个，不重复做
      final id = presets.keys.first;
      final before = tts.cachedVoice(presets[id]!);
      await storage.setSetting('qwen4_voice_v1:$id', null);
      final again = build();
      // ignore: avoid_print
      print('找回同一个音色：${await again.ensureVoice(presets[id]!) == before}');
      again.dispose();
      tts.dispose();
      realtime.dispose();
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
