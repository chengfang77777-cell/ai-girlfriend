import 'dart:convert';

import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  group('Silero VAD 概率判定与能量回退', () {
    test('高音量机械键盘敲击（低语音概率）不触发录音，人声高概率正常触发并双滞回保持', () async {
      final bridge = FakeBridge();
      final heard = <String>[];
      var starts = 0;
      final asr = AsrService(
        apiKey: () => 'key',
        clientFactory: () async => MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {'content': '你好呀'}
                }
              ]
            })),
            200,
          ),
        ),
      );
      final voice = VoiceInput(
        bridge: bridge,
        recognizer: () => BatchRecognizer(asr),
        onText: (t) async => heard.add(t),
        onSpeechStart: () => starts++,
      );
      addTearDown(voice.dispose);

      await voice.setOpenMic(true);

      // 1. 连续高音量瞬态噪声（如 8000 RMS 键盘敲击），但 Silero VAD 判定为人声概率 0.08
      for (var i = 0; i < 6; i++) {
        bridge.micVad.add(0.08);
        bridge.mic.add(pcmChunk(8000));
      }
      await pumpEventQueue();
      expect(starts, 0, reason: '低语音概率的大音量键盘/噪声不应误触发');
      expect(voice.state, VoiceInputState.listening);
      expect(heard, isEmpty);

      // 2. 真实说话：起音 >= 0.5，中间有略低于 0.5 但 >= 0.35 的换气/弱音节保持不断句
      for (final prob in [0.72, 0.85, 0.42, 0.38, 0.79, 0.65]) {
        bridge.micVad.add(prob);
        bridge.mic.add(pcmChunk(1200));
      }
      // 连续 9 块低概率静音结束断句
      for (var i = 0; i < 9; i++) {
        bridge.micVad.add(0.05);
        bridge.mic.add(pcmChunk(50));
      }
      await pumpEventQueue();

      expect(starts, 1);
      expect(heard, ['你好呀']);
    });

    test('未收到原生 VAD 概率时无缝回退本地 EnergyVad', () async {
      final bridge = FakeBridge();
      final heard = <String>[];
      var starts = 0;
      final asr = AsrService(
        apiKey: () => 'key',
        clientFactory: () async => MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {'content': '回退正常'}
                }
              ]
            })),
            200,
          ),
        ),
      );
      final voice = VoiceInput(
        bridge: bridge,
        recognizer: () => BatchRecognizer(asr),
        onText: (t) async => heard.add(t),
        onSpeechStart: () => starts++,
      );
      addTearDown(voice.dispose);

      await voice.setOpenMic(true);
      for (var i = 0; i < 6; i++) {
        bridge.mic.add(pcmChunk(5000));
      }
      for (var i = 0; i < 9; i++) {
        bridge.mic.add(pcmChunk(50));
      }
      await pumpEventQueue();

      expect(starts, 1);
      expect(heard, ['回退正常']);
    });
  });
}
