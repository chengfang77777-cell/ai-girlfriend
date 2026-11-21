import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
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
      await keys.save(ModelRole.vision, 'zhipu', 'glm-key');
      expect(keys.own(ModelRole.chat, 'deepseek'), 'ds-key');
      expect(keys.own(ModelRole.chat, 'ark'), 'ark-chat');
      expect(keys.own(ModelRole.vision, 'zhipu'), 'glm-key');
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
      expect(keys.has('zhipu'), isFalse);
      expect(keys.resolve(ModelRole.vision, 'zhipu').isEmpty, isTrue);
    });
  });

  group('模型目录', () {
    test('语言模型和识图模型各有各的清单，模型名与官方文档一致', () {
      expect(LlmProvider.chatModels.map((p) => p.id),
          ['deepseek', 'ark_evolving', 'mimo']);
      expect(LlmProvider.visionModels.map((p) => p.model), [
        'doubao-seed-2-1-lite-260915',
        'deepseek-flash',
        'doubao-seed-2-1-turbo-260628',
        'doubao-seed-evolving',
        'glm-4.6v-flash',
        'mimo-v2.6-flash',
      ]);
      for (final provider in LlmProvider.visionModels) {
        expect(provider.supportsVision, isTrue, reason: provider.name);
        // 这些模型默认都开思考，看屏幕和闲聊都要关掉
        expect(provider.disableThinking, isTrue, reason: provider.name);
      }
      expect(LlmProvider.chatModels.every((p) => p.supportsChat), isTrue);
      expect(LlmProvider.arkLite.baseUrl,
          'https://ark.cn-beijing.volces.com/api/v3');
      expect(LlmProvider.glmFlash.baseUrl,
          'https://open.bigmodel.cn/api/paas/v4');
      expect(LlmProvider.arkLite.vendor, LlmProvider.arkEvolving.vendor);
      expect(LlmProvider.visionFromId('ark_turbo'), LlmProvider.arkTurbo);
      expect(LlmProvider.visionFromId(null), isNull);
      // 只能看图的模型不会被当成语言模型
      expect(LlmProvider.fromId('ark_lite').id, 'deepseek');
    });

    test('没选过识图模型时：挑推荐顺序里第一个有密钥的', () {
      LlmProvider pick(Set<String> vendors) =>
          LlmProvider.defaultVision(vendors.contains);
      expect(pick({'ark', 'deepseek', 'mimo'}), LlmProvider.arkLite);
      expect(pick({'deepseek', 'mimo'}), LlmProvider.deepseek);
      expect(pick({'zhipu', 'mimo'}), LlmProvider.glmFlash);
      expect(pick({'mimo'}), LlmProvider.mimo);
      expect(pick({}), LlmProvider.arkLite);
    });
  });
}
