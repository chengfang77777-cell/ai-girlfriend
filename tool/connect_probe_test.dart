// 用应用里的“测试连接”，把填过密钥的模型都连一遍（密钥从设置的临时副本里读，不打印）。
//
//   flutter test tool/connect_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/speech_recognizer.dart';
import 'package:ai_girlfriend/domain/model_check.dart';
import 'package:ai_girlfriend/domain/speech_check.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart' show TtsEngines;
import 'package:flutter_test/flutter_test.dart';

import 'key_storage.dart';

void main() {
  test('connect', () async {
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final keys = ApiKeys(storage);
    try {
      for (final role in ModelRole.values) {
        for (final vendor in LlmProvider.vendorNames.keys) {
          if (keys.own(role, vendor).isNotEmpty) {
            print('已填：${role.label} / ${LlmProvider.vendorNames[vendor]}');
          }
        }
      }
      for (final key in storage.keys) {
        if (key.contains('provider') ||
            key.contains('engine') ||
            key.contains('vision_model')) {
          print('$key = ${storage.getSetting<dynamic>(key)}');
        }
      }
      Future<void> check(ModelRole role, LlmProvider provider) async {
        final key = keys.read(role, provider.vendor);
        final result = key.isEmpty
            ? '没有密钥'
            : (await checkChatModel(provider, key))
                .message
                .replaceAll(key, '***');
        print('${role.label} | ${provider.name} | $result');
      }

      await Future.wait([
        for (final p in {...LlmProvider.autoChat, ...LlmProvider.chatModels}) check(ModelRole.chat, p),
        for (final p in {...LlmProvider.autoVision, ...LlmProvider.visionModels}) check(ModelRole.vision, p),
      ]);
      for (final id in {...TtsEngines.autoOrder, ...TtsEngines.all}) {
        final key = keys.read(ModelRole.tts, TtsEngines.vendors[id]!);
        final result = await checkTts(id, key, storage);
        print('语音模型 | ${TtsEngines.names[id]} | ${result.message}');
      }
      final clip = File(asrCheckClip).readAsBytesSync();
      for (final id in AsrEngines.all) {
        final key = keys.read(ModelRole.asr, AsrEngines.vendors[id]!);
        final result = await checkAsr(id, key, storage, clip: clip);
        print('语音输入 | ${AsrEngines.names[id]} | ${result.message}');
      }
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
