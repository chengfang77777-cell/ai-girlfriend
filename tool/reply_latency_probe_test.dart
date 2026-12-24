// 从“发出一句话”到“能出声”的分段耗时（真实接口，不启动界面，不碰聊天记录；对话内容是编的）。
//
//   flutter test tool/reply_latency_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
//     [--dart-define=PART=llm|tts]
//
// llm：每个还免费的聊天模型，新连接和热连接各问几次，量首字、写完第一小句、写完。
// tts：千问实时语音，量连上、第一块声音、照稿核对通过、攒够起播量、念完，以及生成比播放快多少。
// 密钥从设置的临时副本里读，不打印。用的是免费额度。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/free_quota.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen_realtime_tts.dart';
import 'package:ai_girlfriend/data/qwen_tts.dart';
import 'package:ai_girlfriend/data/voice_profiles.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'key_storage.dart';

const _part = String.fromEnvironment('PART');

/// 编的一段日常聊天，长度和真实使用时差不多。
List<Message> _history() {
  const lines = [
    '早上好', '早啊，今天起得还挺早。', '昨晚睡得不太好', '又熬夜了吧，待会儿午休补一觉。',
    '今天有三节课', '那中午别去远的食堂了，就近吃点。', '下午想去打球', '去吧，记得带水，别又忘了。',
    '刚打完，累死', '快坐下歇会儿，先别猛灌凉水。', '晚饭吃什么好', '楼下那家番茄牛腩，你上次说好吃的。',
    '行，那就它了', '嗯，记得让老板少放点辣。', '吃完了，回宿舍写作业', '写吧，我在旁边，写完叫我。',
  ];
  final start = DateTime.now().subtract(const Duration(minutes: 20));
  return [
    for (var i = 0; i < lines.length; i++)
      Message(
          id: 'p$i',
          characterId: 'preset_01',
          role: i.isEven ? 'user' : 'assistant',
          content: lines[i],
          timestamp: start.add(Duration(minutes: i)))
  ];
}

const _situation = '=== 此刻的情况（只有你知道，不要照着念出来）===\n'
    '现在是 12月24日 星期四 20:15。\n你现在看不到我的电脑屏幕。\n'
    '你在宿舍的书桌前，桌上有热美式和稿纸。心情不错。\n可以自然地结合这些情况说话。';

const _asks = ['作业写完了一半，有点困', '你说我要不要换个键盘', '今天外面好冷啊', '刚才室友打呼噜笑死我了'];

void main() {
  setUp(() => HttpOverrides.global = null);

  test('llm', () async {
    if (_part.isNotEmpty && _part != 'llm') return;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final keys = ApiKeys(storage);
    final quota = FreeQuota(storage);
    final character = PresetCharacters.getPresets().first;
    await Future.wait([
      for (final provider in LlmProvider.autoChat)
        () async {
          final key = keys.read(ModelRole.chat, provider.vendor);
          if (key.isEmpty || !quota.isFree(provider.id)) {
            print('${provider.id} 跳过（没密钥或不免费）');
            return;
          }
          var tokens = 0;
          final api = DeepSeekApi(
              apiKey: key,
              provider: provider,
              maxRetries: 1,
              onUsage: (a, b) => tokens += a + b);
          for (var i = 0; i < _asks.length; i++) {
            final watch = Stopwatch()..start();
            int? first, clause;
            final said = StringBuffer();
            try {
              await api.sendMessage(
                character: character,
                history: _history(),
                userMessage: _asks[i],
                additionalSystemPrompt: _situation,
                onReplyDelta: (delta) {
                  first ??= watch.elapsedMilliseconds;
                  said.write(delta);
                  if (clause == null &&
                      RegExp('[，。！？…]').hasMatch(said.toString())) {
                    clause = watch.elapsedMilliseconds;
                  }
                },
              );
              print('${provider.id} ${i == 0 ? '新连接' : '热连接'} 首字 $first '
                  '第一小句 $clause 写完 ${watch.elapsedMilliseconds} | $said');
            } catch (error) {
              print('${provider.id} 出错 ${'$error'.replaceAll(key, '***')}');
            }
          }
          print('${provider.id} 共用 $tokens Token');
          api.dispose();
        }()
    ]);
    await storage.dispose();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('tts', () async {
    if (_part.isNotEmpty && _part != 'tts') return;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final key = ApiKeys(storage).read(ModelRole.tts, 'dashscope');
    final voices = QwenTts(storage: storage, apiKey: () => key);
    final voice = await voices.cloneVoice(
        File('assets/voices/${VoiceProfiles.realtimeSamples['preset_01']!.first}.mp3')
            .readAsBytesSync(),
        QwenRealtimeTts.model,
        'probe',
        mime: 'audio/mpeg');
    try {
      final watch = Stopwatch()..start();
      final socket = await WebSocket.connect(
          'wss://dashscope.aliyuncs.com/api-ws/v1/realtime?model=${QwenRealtimeTts.model}',
          headers: {'Authorization': 'Bearer $key'});
      final opened = watch.elapsedMilliseconds;
      void Function(Map<String, dynamic>)? on;
      socket.listen((data) => on?.call(jsonDecode(data as String)));
      Future<void> ask(Map<String, dynamic> message, String until) {
        final done = Completer<void>();
        on = (event) {
          if (event['type'] == until) done.complete();
          if (event['type'] == 'error') done.completeError('${event['error']}');
        };
        socket.add(jsonEncode(message));
        return done.future.timeout(const Duration(seconds: 15));
      }

      await ask({
        'type': 'session.update',
        'session': {
          'modalities': ['text', 'audio'],
          'voice': voice,
          'turn_detection': null,
          'max_history_turns': 1,
          'instructions': '你是一台朗读机，不是聊天对象。用户发来的每条消息都是台词稿，'
              '你要一字不差地念出来：不回答、不续写、不解释、不增删改任何一个字。'
              '${VoiceProfiles.realtime['preset_01']!.tone}',
        },
      }, 'session.updated');
      print('连上 $opened，配置好 ${watch.elapsedMilliseconds}');
      for (final text in [
        '嗯，我在。',
        '困了就歇会儿吧，',
        '写了一半已经很不错了。',
        '困了就先趴十分钟，我帮你看着时间，',
        '困了就先趴十分钟，我帮你看着时间。剩下那半等清醒了再写，别硬撑着，写错了还得重来。',
        '你说的那个键盘我记得，声音有点大。',
      ]) {
        final w = Stopwatch()..start();
        int? firstText, firstAudio, approved, enough;
        var bytes = 0;
        final said = StringBuffer();
        final done = Completer<void>();
        on = (event) {
          final now = w.elapsedMilliseconds;
          switch (event['type']) {
            case 'response.audio_transcript.delta':
              firstText ??= now;
              said.write(event['delta']);
              if (approved == null &&
                  QwenRealtimeTts.followsScript(text, said.toString(),
                          complete: false) ==
                      true) {
                approved = now;
              }
            case 'response.audio.delta':
              firstAudio ??= now;
              bytes += base64Decode(event['delta']).length;
              if (enough == null && bytes >= 24000 * 2 * 0.65) enough = now;
            case 'response.done':
              done.complete();
            case 'error':
              done.completeError('${event['error']}');
          }
        };
        socket
          ..add(jsonEncode({
            'type': 'conversation.item.create',
            'item': {
              'type': 'message',
              'role': 'user',
              'content': [
                {'type': 'input_text', 'text': '【台词稿】$text'}
              ],
            },
          }))
          ..add(jsonEncode({'type': 'response.create'}));
        await done.future.timeout(const Duration(seconds: 20));
        print('${text.length} 字：首字幕 $firstText 首块声音 $firstAudio 核对通过 $approved '
            '攒够0.65秒 $enough 念完 ${w.elapsedMilliseconds} 音频 ${bytes ~/ 48} 毫秒 | $said');
      }
      await socket.close();
    } finally {
      await voices.deleteVoices([voice]);
      voices.dispose();
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
