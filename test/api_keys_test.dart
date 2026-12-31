import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/speech_recognizer.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late ApiKeys keys;

  setUp(() {
    storage = MemoryStorage();
    keys = ApiKeys(storage);
  });

  group('ApiKeys', () {
    test('每个用途、每家平台各存一格：换模型再换回来，密钥还在', () async {
      await keys.save(ModelRole.chat, 'deepseek', ' ds-key ');
      await keys.save(ModelRole.chat, 'ark', 'ark-chat');
      await keys.save(ModelRole.vision, 'dashscope', 'bl-key');
      expect(keys.own(ModelRole.chat, 'deepseek'), 'ds-key');
      expect(keys.own(ModelRole.chat, 'ark'), 'ark-chat');
      expect(keys.own(ModelRole.vision, 'dashscope'), 'bl-key');
      expect(keys.own(ModelRole.vision, 'deepseek'), '');
      expect(storage.values['apikey.chat.deepseek'], 'ds-key');
    });

    test('这一格没填时沿用别的用途里同一家平台的密钥，并说明来源', () async {
      await keys.save(ModelRole.chat, 'ark', 'ark-chat');
      final resolved = keys.resolve(ModelRole.vision, 'ark');
      expect(resolved.key, 'ark-chat');
      expect(resolved.borrowedFrom, ModelRole.chat);
      expect(resolved.isOwn, isFalse);
      // 自己填了以后就用自己的
      await keys.save(ModelRole.vision, 'ark', 'ark-vision');
      expect(keys.resolve(ModelRole.vision, 'ark').isOwn, isTrue);
      expect(keys.read(ModelRole.vision, 'ark'), 'ark-vision');
      expect(keys.read(ModelRole.chat, 'ark'), 'ark-chat');
    });

    test('分开存放之前填的密钥继续有效', () {
      storage.values['deepseek_api_key'] = 'old-ds';
      storage.values['dashscope_api_key'] = 'old-bailian';
      storage.values['mimo_api_key'] = 'old-mimo';
      final chat = keys.resolve(ModelRole.chat, 'deepseek');
      expect(chat.key, 'old-ds');
      expect(chat.legacy, isTrue);
      expect(keys.read(ModelRole.tts, 'dashscope'), 'old-bailian');
      expect(keys.read(ModelRole.asr, 'mimo'), 'old-mimo');
      expect(keys.has('mimo'), isTrue);
      expect(keys.has('ark'), isFalse);
      expect(keys.resolve(ModelRole.vision, 'ark').isEmpty, isTrue);
    });
  });

  group('模型目录', () {
    test('语言模型和识图模型各有各的清单，模型名与官方文档一致', () {
      expect(LlmProvider.chatModels.map((p) => p.model), [
        'deepseek-v4.1-flash-1214',
        'deepseek-v4.1-flash-1017',
        'kimi-k3.1-pro',
        'qwen4-35b-a3b',
        'qwen4-max',
        'deepseek-v4-1-flash-261214',
        'deepseek-v4-1-flash-economy-261214',
        'kimi-k3-2-flash-261221',
        'doubao-seed-2-2-turbo-261215',
        'doubao-seed-2-1-turbo-260628',
        'doubao-seed-2-1-lite-260915',
        'mimo-v2.6-flash',
        'deepseek-flash',
      ]);
      // 「自动」里会用到的，手动也都能选
      for (final provider in [...LlmProvider.autoChat, ...LlmProvider.autoVision]) {
        expect(LlmProvider.fromId(provider.id), provider);
        expect(LlmProvider.visionFromId(provider.id), provider);
      }
      for (final id in TtsEngines.autoOrder) {
        expect(TtsEngines.all, contains(id));
      }
      for (final provider in LlmProvider.visionModels) {
        expect(provider.supportsVision, isTrue, reason: provider.name);
        // 这些模型默认都开思考，看屏幕和闲聊都要关掉
        expect(provider.disableThinking, isTrue, reason: provider.name);
      }
      expect(LlmProvider.chatModels.every((p) => p.supportsChat), isTrue);
      expect(LlmProvider.arkLite.baseUrl,
          'https://ark.cn-beijing.volces.com/api/v3');
      // 智谱已经去掉：以前选过它的，回到默认的识图模型
      expect(LlmProvider.visionFromId('glm_46v_flash'), isNull);
      expect(LlmProvider.vendorNames.containsKey('zhipu'), isFalse);
      // Kimi 关思考时只认 0.6，给别的 temperature 会报 400
      expect(LlmProvider.arkKimi.fixedTemperature, 0.6);
      expect(LlmProvider.bailianKimi.fixedTemperature, 0.6);
      // 百炼关思考的写法和别家不一样
      expect(LlmProvider.qwen35b.thinkingOffBody, {'enable_thinking': false});
      expect(LlmProvider.deepseek.thinkingOffBody, {
        'thinking': {'type': 'disabled'}
      });
      expect(LlmProvider.arkLite.vendor, LlmProvider.arkTurbo22.vendor);
      expect(LlmProvider.visionFromId(null), isNull);
    });

    test('去掉的智谱密钥仍然按密钥对待，不会被导出', () {
      expect(StorageService.isSecretKey('zhipu_api_key'), isTrue);
      expect(StorageService.isSecretKey('apikey.vision.zhipu'), isTrue);
    });

    test('没选过语音输入时：挑第一个填了密钥的；选过就按选的', () {
      String pick(String? saved, Set<String> vendors) =>
          AsrEngines.resolve(saved, vendors.contains, (_) => true);
      expect(pick(null, {'doubao_speech', 'dashscope'}), AsrEngines.qwen4);
      expect(pick(null, {'doubao_speech', 'mimo'}), AsrEngines.doubao);
      expect(pick(null, {'dashscope', 'mimo'}), AsrEngines.qwen4);
      expect(pick(null, {'mimo'}), AsrEngines.mimo);
      expect(pick(null, {}), AsrEngines.mimo);
      expect(pick(AsrEngines.mimo, {'doubao_speech'}), AsrEngines.mimo);
      expect(pick('gone', {'dashscope'}), AsrEngines.qwen4);
      expect(pick('paraformer', {'dashscope'}), AsrEngines.paraformer);
      // 千问 4 代、豆包的额度都用完了：还有每月重发的 Paraformer
      expect(
          AsrEngines.resolve(null, (_) => true, (id) => id == 'asr.paraformer'),
          AsrEngines.paraformer);
      // 免费额度都用完了：用 MiMo
      expect(
          AsrEngines.resolve(LlmProvider.autoId, (_) => true, (_) => false),
          AsrEngines.mimo);
    });
  });
}
