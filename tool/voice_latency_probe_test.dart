// 语音对话链路的分段耗时探针（走应用自己的代码，不启动界面、不写聊天记录）：
//   * 设置里有哪些键、各占多大（只打印键名和大小，不打印值）；
//   * 语音输入：一段合成出来的人声，按应用的写法交给 MiMo 识别，量耗时（冷 / 热）；
//   * 语言模型：当前选的模型流式回一句，量首字和总耗时；
//   * 语音模型：千问 / 豆包各合成一句，量从开始到第一块音频的时间。
//
// 密钥从应用设置文件的临时副本里读（不改动原文件、不打印）。
//
//   flutter test tool/voice_latency_probe_test.dart \
//     --dart-define=DATA_PATH=<“文档”目录> [--dart-define=DOUBAO_KEY=<豆包语音密钥>]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/doubao_asr.dart';
import 'package:ai_girlfriend/data/doubao_tts.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen_tts.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _BoxStorage implements StorageService {
  _BoxStorage(this.box);
  final Box<dynamic> box;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      box.get(key) as T? ?? defaultValue;

  @override
  Future<void> setSetting(String key, dynamic value) => box.put(key, value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _s(int ms) => (ms / 1000).toStringAsFixed(2);

/// 用豆包语音合成一段 16k PCM 当作“用户说的话”。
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

void main() {
  test('voice pipeline latency', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    const doubaoKey = String.fromEnvironment('DOUBAO_KEY');
    final temp = await Directory.systemTemp.createTemp('voice_latency_probe_');
    await File('$dataPath/settings.hive').copy('${temp.path}/settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    final storage = _BoxStorage(box);
    final keys = ApiKeys(storage);
    try {
      print('==== 设置（键名 / 大小，不含值）');
      final sizes = <String, int>{
        for (final key in box.keys)
          '$key': '${box.get(key)}'.length,
      };
      final sorted = sizes.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      for (final entry in sorted.take(15)) {
        final secret = entry.key.contains('key') || entry.key.startsWith('apikey');
        print('${entry.key} | ${secret ? '(密钥，${entry.value} 字)' : '${entry.value} 字'}');
      }
      print('共 ${box.length} 项，文件 ${File('$dataPath/settings.hive').lengthSync()} 字节');
      print('语言模型=${storage.getSetting<String>(AppConstants.llmProviderKey)} '
          '识图=${storage.getSetting<String>(AppConstants.visionModelKey)} '
          '语音=${storage.getSetting<String>(AppConstants.ttsEngineKey)}');

      if (doubaoKey.isNotEmpty) {
        print('==== 语音输入（MiMo，应用里的 AsrService）');
        final pcm = await _speechPcm(doubaoKey, '你好呀，今天下班以后我们一起去吃火锅好不好？');
        print('测试语音 ${pcm.length ~/ 32} 毫秒');
        final asr = AsrService(apiKey: () => keys.read(ModelRole.asr, 'mimo'));
        if (asr.hasApiKey) {
          for (var i = 0; i < 3; i++) {
            final watch = Stopwatch()..start();
            try {
              final text = await asr.transcribe(pcm);
              print('ASR #$i ${_s(watch.elapsedMilliseconds)}s "$text"');
            } catch (error) {
              print('ASR #$i 出错 $error');
            }
          }
        } else {
          print('没有 MiMo 密钥，跳过');
        }

        print('==== 语音输入（豆包流式识别，应用里的 DoubaoAsr，按实时节奏送音频）');
        final doubaoAsr = DoubaoAsr(apiKey: () => doubaoKey);
        for (var i = 0; i < 3; i++) {
          final watch = Stopwatch()..start();
          int? firstPartial;
          final session = doubaoAsr.start(
              onPartial: (_) => firstPartial ??= watch.elapsedMilliseconds);
          for (var offset = 0; offset < pcm.length; offset += 3200) {
            final end = offset + 3200 > pcm.length ? pcm.length : offset + 3200;
            session.addAudio(Uint8List.sublistView(pcm, offset, end));
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
          final spokenFor = watch.elapsedMilliseconds;
          try {
            final text = await session.finish();
            print('豆包识别 #$i 首个字 ${firstPartial == null ? '-' : _s(firstPartial!)}s，'
                '说完后 ${_s(watch.elapsedMilliseconds - spokenFor)}s 出最终结果 "$text"');
          } catch (error) {
            print('豆包识别 #$i 出错 $error');
          }
        }
      }

      print('==== 语言模型（当前选择，流式）');
      final character = PresetCharacters.getPresets().first;
      final providerId = storage.getSetting<String>(AppConstants.llmProviderKey);
      final provider = LlmProvider.chatModels.firstWhere(
          (p) => p.id == providerId,
          orElse: () => LlmProvider.chatModels.first);
      final resolved = keys.resolve(ModelRole.chat, provider.vendor);
      if (resolved.isEmpty) {
        print('${provider.name}: 没有密钥');
      } else {
        final api =
            DeepSeekApi(apiKey: resolved.key, provider: provider, maxRetries: 1);
        for (final text in ['你好呀，今天下班以后我们一起去吃火锅好不好？', '我刚打完一把游戏，输了，有点郁闷。']) {
          final watch = Stopwatch()..start();
          int? first;
          int? firstSentence;
          final reply = StringBuffer();
          try {
            await api.sendMessage(
              character: character,
              history: const [],
              userMessage: text,
              onReplyDelta: (delta) {
                first ??= watch.elapsedMilliseconds;
                reply.write(delta);
                if (firstSentence == null &&
                    RegExp(r'[，。！？～,!?]').hasMatch(reply.toString())) {
                  firstSentence = watch.elapsedMilliseconds;
                }
              },
            );
            print('${provider.name} | 首字 ${first == null ? '-' : _s(first!)}s | '
                '首个可读片段 ${firstSentence == null ? '-' : _s(firstSentence!)}s | '
                '共 ${_s(watch.elapsedMilliseconds)}s | $reply');
          } catch (error) {
            print('${provider.name} | 出错 | $error');
          }
        }
        api.dispose();
      }

      print('==== 语音模型（第一块音频）');
      final qwen = QwenTts(
          storage: storage, apiKey: () => keys.read(ModelRole.tts, 'dashscope'));
      if (qwen.available) {
        for (var i = 0; i < 3; i++) {
          final watch = Stopwatch()..start();
          try {
            final voice = await qwen.ensureVoice(character);
            final voiceAt = watch.elapsedMilliseconds;
            final session = await qwen.start(character: character, voice: voice);
            session
              ..addText('好呀，我也正想吃火锅呢，')
              ..finish();
            int? firstAt;
            final chunks = <List<int>>[];
            await for (final chunk
                in session.audio.timeout(const Duration(seconds: 15))) {
              firstAt ??= watch.elapsedMilliseconds;
              chunks.add(chunk);
            }
            final total = chunks.fold<int>(0, (sum, c) => sum + c.length);
            final head = chunks.isEmpty
                ? ''
                : chunks.first
                    .take(4)
                    .map((b) => b.toRadixString(16).padLeft(2, '0'))
                    .join(' ');
            print('千问 #$i（${qwen.audioFormat}）取音色 ${_s(voiceAt)}s，'
                '第一块音频 ${firstAt == null ? '-' : _s(firstAt)}s；共 $total 字节'
                '（按 24k PCM 折合 ${(total / 48000).toStringAsFixed(2)} 秒），开头 $head');
          } catch (error) {
            print('千问 #$i 出错 $error');
          }
        }
        qwen.dispose();
      } else {
        print('千问：没有密钥');
      }
      if (doubaoKey.isNotEmpty) {
        final doubao = DoubaoTts(storage: storage, apiKey: () => doubaoKey);
        for (var i = 0; i < 3; i++) {
          final watch = Stopwatch()..start();
          try {
            final voice = await doubao.ensureVoice(character);
            final session = await doubao.start(character: character, voice: voice);
            session
              ..addText('好呀，我也正想吃火锅呢，')
              ..finish();
            final first = await session.audio.first
                .timeout(const Duration(seconds: 15));
            print('豆包 #$i 第一块音频 ${_s(watch.elapsedMilliseconds)}s（${first.length} 字节）');
            await session.cancel();
          } catch (error) {
            print('豆包 #$i 出错 $error');
          }
        }
        doubao.dispose();
      }
    } finally {
      await box.close();
      await Hive.close();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
