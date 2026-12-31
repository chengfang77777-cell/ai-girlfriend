import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen4_tts.dart';
import 'package:ai_girlfriend/data/qwen_realtime_tts.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late List<Map<String, dynamic>> calls;
  late List<String> samples;
  late QwenRealtimeTts realtime;
  late Qwen4Tts tts;
  late int status;
  final preset = PresetCharacters.getPresets().first;

  setUp(() {
    storage = MemoryStorage();
    calls = [];
    samples = [];
    status = 200;
    final client = MockClient((request) async {
      final input =
          (jsonDecode(request.body) as Map)['input'] as Map<String, dynamic>;
      calls.add(input);
      final Object output = switch (input) {
        {'action': 'list_voice'} => {'voice_list': []},
        {'voice_prompt': _} => {
            'voice_id': 'designed',
            'preview_audio': {'data': base64Encode(Uint8List(100))}
          },
        {'audio': _} => {
            'voice_id':
                '${Qwen4Tts.model}-x-${calls.where((c) => c['audio'] != null).length}'
          },
        _ => const {},
      };
      return http.Response(jsonEncode({'output': output}), status);
    });
    realtime =
        QwenRealtimeTts(storage: storage, apiKey: () => 'k', client: client);
    tts = Qwen4Tts(
      storage: storage,
      apiKey: () => 'k',
      realtime: realtime,
      client: client,
      loadSample: (asset) async {
        samples.add(asset);
        return Uint8List(10);
      },
    );
    addTearDown(realtime.dispose);
    addTearDown(tts.dispose);
  });

  Iterable<Map<String, dynamic>> clones() =>
      calls.where((c) => c['audio'] != null);

  test('用的是实时语音里挑中的那段录音，做一次就记住', () async {
    expect(await tts.ensureVoice(preset), '${Qwen4Tts.model}-x-1');
    expect(samples, ['assets/voices/preset_01_1.mp3']);
    expect(clones().single['target_model'], Qwen4Tts.model);
    expect((clones().single['prefix'] as String).length, lessThanOrEqualTo(10));
    expect(await tts.ensureVoice(preset), '${Qwen4Tts.model}-x-1');
    expect(clones(), hasLength(1));
    expect(tts.id, 'qwen4');
  });

  test('那边换了声音，这边跟着换；“换一个”轮到下一段', () async {
    await tts.ensureVoice(preset);
    await realtime.useNextSample(preset);
    expect(tts.cachedVoice(preset), isNull);
    await tts.ensureVoice(preset);
    await tts.regenerateVoice(preset);
    expect(samples, [
      for (final n in [1, 2, 3]) 'assets/voices/preset_01_$n.mp3'
    ]);
    expect(realtime.choiceOf(preset), 2);
  });

  test('没做成时用系统音色，一分钟内不再试', () async {
    status = 500;
    expect(await tts.ensureVoice(preset), Qwen4Tts.fallbackVoice);
    final tried = calls.length;
    expect(await tts.ensureVoice(preset), Qwen4Tts.fallbackVoice);
    expect(calls, hasLength(tried));
  });

  test('自定义角色：先用系统音色，后台设计好录音再复刻', () async {
    const custom = Character(
      id: 'custom_1',
      name: '阿月',
      age: 22,
      personalityTags: ['安静'],
      speakingStyle: '',
      avatarModelPath: '',
      voiceDescription: '20岁女生，声音清澈',
    );
    expect(await tts.ensureVoice(custom), Qwen4Tts.fallbackVoice);
    await pumpEventQueue();
    // 官方不支持给 4.0 直接设计音色
    expect(calls.firstWhere((c) => c['voice_prompt'] != null)['target_model'],
        isNot(Qwen4Tts.model));
    expect(clones().single['target_model'], Qwen4Tts.model);
    expect(tts.cachedVoice(custom), '${Qwen4Tts.model}-x-1');
  });

  test('提前把预设角色都做好', () async {
    final presets = PresetCharacters.getPresets();
    await tts.prepareAll(presets);
    expect(presets.every((c) => tts.cachedVoice(c) != null), isTrue);
    expect(clones(), hasLength(presets.length));
  });
}
