import 'dart:convert';

import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  group('自适应能量 VAD 语音采集（已移除 Silero VAD 避免吞字）', () {
    test('持续底噪不误触发，忽略广播的外部 VAD 概率干扰，纯人声正常采集', () async {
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

      // 1. 平稳环境底噪（小于 floorRms=500）不触发录音
      for (var i = 0; i < 6; i++) {
        bridge.mic.add(pcmChunk(250));
      }
      await pumpEventQueue();
      expect(starts, 0);
      expect(voice.state, VoiceInputState.listening);
      expect(heard, isEmpty);

      // 2. 即使外部残留事件发出低概率，也不再屏蔽真实高能量人声采集
      for (var i = 0; i < 6; i++) {
        bridge.micVad.add(0.02);
        bridge.mic.add(pcmChunk(2400));
      }
      for (var i = 0; i < 9; i++) {
        bridge.mic.add(pcmChunk(50));
      }
      await pumpEventQueue();

      expect(starts, 1);
      expect(heard, ['你好呀']);
    });

    test('按键说话全程近乎静音（如耳机物理静音）时，明确提示检查麦克风或录音设备', () async {
      final bridge = FakeBridge();
      final errors = <String>[];
      final asr = AsrService(
        apiKey: () => 'key',
        clientFactory: () async => MockClient(
          (_) async => http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {'content': ''}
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
        onText: (_) async {},
        onError: errors.add,
      );
      addTearDown(voice.dispose);

      await voice.pushStart();
      for (var i = 0; i < 8; i++) {
        bridge.mic.add(pcmChunk(1));
      }
      await voice.pushEnd();
      await pumpEventQueue();

      expect(errors, hasLength(1));
      expect(errors.single, contains('没有收到麦克风的声音'));
    });
  });
}
