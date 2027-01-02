import 'dart:async';
import 'dart:convert';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/auto_llm_api.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/free_quota.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/speech_engine.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  final today = DateTime(2026, 12, 24);
  FreeQuota quotaAt(MemoryStorage storage, DateTime now) =>
      FreeQuota(storage, clock: () => now);

  group('免费额度', () {
    test('火山引擎用完会扣费：用到九成就不算免费，而且只报一次', () {
      final quota = quotaAt(MemoryStorage(), today);
      expect(quota.isFree('ark_lite'), isTrue);
      expect(quota.add('ark_lite', 280000), isFalse);
      expect(quota.isFree('ark_lite'), isTrue);
      expect(quota.add('ark_lite', 10000), isTrue);
      expect(quota.isFree('ark_lite'), isFalse);
      expect(quota.add('ark_lite', 10), isFalse);
      // 别的模型不受影响
      expect(quota.isFree('ark_turbo22'), isTrue);
    });

    test('百炼用完自己会停：按服务端说的算，不按估算的数', () {
      final storage = MemoryStorage();
      final quota = quotaAt(storage, today);
      quota.add('bailian_deepseek', 5000000);
      expect(quota.isFree('bailian_deepseek'), isTrue);
      quota.markOut('bailian_deepseek');
      expect(quota.isFree('bailian_deepseek'), isFalse);
      // 重启后还记得
      expect(quotaAt(storage, today).isFree('bailian_deepseek'), isFalse);
    });

    test('到期当天起不算免费；清单里没有的一律算收费', () {
      final storage = MemoryStorage();
      expect(quotaAt(storage, DateTime(2027, 1, 25, 23)).isFree('tts.qwen_realtime'),
          isTrue);
      expect(quotaAt(storage, DateTime(2027, 1, 26)).isFree('tts.qwen_realtime'),
          isFalse);
      expect(quotaAt(storage, today).isFree('mimo'), isFalse);
      expect(quotaAt(storage, today).isFree('deepseek'), isFalse);
    });

    test('Paraformer 每月 1 号重发；千问 4 代到期就不算免费', () {
      final storage = MemoryStorage();
      quotaAt(storage, today).markOut('asr.paraformer');
      expect(quotaAt(storage, today).isFree('asr.paraformer'), isFalse);
      expect(quotaAt(storage, DateTime(2027, 1, 1)).isFree('asr.paraformer'),
          isTrue);
      expect(quotaAt(storage, DateTime(2027, 3, 30)).isFree('asr.qwen4'), isTrue);
      expect(quotaAt(storage, DateTime(2027, 3, 31)).isFree('asr.qwen4'), isFalse);
    });

    test('清单里的模型都认得出来', () {
      final ids = {
        for (final p in [...LlmProvider.autoChat, ...LlmProvider.autoVision]) p.id
      };
      for (final id in ids) {
        expect(FreeQuota.table.containsKey(id), isTrue, reason: id);
      }
      // 会扣费的那几个百炼模型不能混进来
      final models = [
        for (final p in [
          ...LlmProvider.autoChat,
          ...LlmProvider.autoVision,
          ...LlmProvider.chatModels,
          ...LlmProvider.visionModels,
        ])
          p.model
      ];
      for (final paid in [
        'deepseek-v4.1-flash',
        'kimi-k2.6',
        'qwen3.8-flash',
        'doubao-seed-evolving',
      ]) {
        expect(models, isNot(contains(paid)));
      }
    });
  });

  test('自动挑选：免费的按顺序用，都没有了才用收费的，MiMo 在前', () {
    LlmProvider pick(Set<String> vendors, Set<String> free) =>
        LlmProvider.autoPick(LlmProvider.autoChat,
            hasKey: vendors.contains, isFree: free.contains);
    const all = {'dashscope', 'ark', 'mimo', 'deepseek'};
    expect(pick(all, {'bailian_deepseek', 'ark_turbo22'}),
        LlmProvider.bailianDeepseek);
    expect(pick(all, {'ark_turbo', 'ark_turbo22'}), LlmProvider.arkTurbo22);
    expect(pick({'ark', 'mimo'}, {'bailian_deepseek'}), LlmProvider.mimo);
    expect(pick(all, {}), LlmProvider.mimo);
    expect(pick({'deepseek'}, {}), LlmProvider.deepseek);
    expect(pick({}, {}), LlmProvider.deepseek);
  });

  group('自动换模型', () {
    late MemoryStorage storage;
    late ProviderContainer container;

    setUp(() async {
      storage = MemoryStorage();
      final keys = ApiKeys(storage);
      await keys.save(ModelRole.chat, 'dashscope', 'k');
      await keys.save(ModelRole.chat, 'ark', 'k');
      await keys.save(ModelRole.chat, 'mimo', 'k');
      await keys.save(ModelRole.tts, 'doubao_speech', 'k');
      container = ProviderContainer(overrides: [
        storageServiceProvider.overrideWithValue(storage),
        freeQuotaProvider
            .overrideWithValue(FreeQuota(storage, clock: () => today)),
      ]);
      addTearDown(container.dispose);
    });

    String chat() => container.read(llmProviderProvider).id;

    test('没选过就是自动；额度用完后重新挑，手动选的不受影响', () {
      expect(chat(), 'bailian_deepseek_1017', reason: '最早到期的先用');
      expect(container.read(visionProviderProvider).id, 'bailian_deepseek_1017');
      expect(container.read(ttsEngineIdProvider), TtsEngines.qwenRealtime);
      final api = container.read(llmApiProvider)! as AutoLlmApi;
      final next = api.next(const ApiRequestException(qwenFreeTierMessage,
          statusCode: 403));
      expect(next!.provider.id, 'bailian_deepseek');
      expect(chat(), 'bailian_deepseek');
      expect(container.read(visionProviderProvider).id, 'ark_deepseek_eco',
          reason: '聊天和看图用的是同一份额度');

      container.read(chatChoiceProvider.notifier).state = 'ark_turbo22';
      expect(chat(), 'ark_turbo22');
      expect(container.read(llmApiProvider), isNot(isA<AutoLlmApi>()));
    });

    test('备用的用完了，轮到下一个当备用；重启后也不会没有备用', () {
      var api = container.read(llmApiProvider)! as AutoLlmApi;
      final spare = api.backup!()! as AutoLlmApi;
      expect(spare.provider.id, 'bailian_deepseek');
      final after = spare.next(
          const ApiRequestException(qwenFreeTierMessage, statusCode: 403));
      expect(after!.provider.id, 'bailian_kimi', reason: '这句话当场由下一个接着答');
      expect(api.backup!()!.provider.id, 'bailian_kimi');

      container.invalidate(llmApiProvider);
      api = container.read(llmApiProvider)! as AutoLlmApi;
      expect(api.backup!()!.provider.id, 'bailian_kimi');
    });

    test('方舟的用量记满九成后，下一次就换掉，不等它扣费', () {
      container.read(freeQuotaProvider).markOut('bailian_deepseek_1017');
      container.read(freeQuotaVersionProvider.notifier).state++;
      container.read(visionApiProvider)!.onUsage!(440000, 0);
      expect(container.read(visionProviderProvider).id, 'ark_deepseek');
      expect(chat(), 'bailian_deepseek');
    });

    test('语音用完：换下一个、告诉你，不打断', () {
      final notifier = container.read(voiceNotifierProvider.notifier);
      final notices = <String>[];
      notifier.onNotice = notices.add;
      notifier.onEngineUsed!(TtsEngines.qwenRealtime, 5000, null);
      expect(notices, isEmpty);
      container.read(freeQuotaProvider).markOut('tts.qwen_realtime');
      container.read(freeQuotaVersionProvider.notifier).state++;
      expect(container.read(ttsEngineIdProvider), TtsEngines.qwen4);
      // 千问 4 代用完自己会停：记的数满了也接着用，等服务端说用完才换
      notifier.onEngineUsed!(TtsEngines.qwen4, 4500, null);
      expect(container.read(ttsEngineIdProvider), TtsEngines.qwen4);
      notifier.onEngineUsed!(
          TtsEngines.qwen4, 0, const SpeechException(qwenFreeTierMessage));
      expect(container.read(ttsEngineIdProvider), TtsEngines.doubao3);
      expect(notices.single, contains('声音会有些变化'));
      notifier.onEngineUsed!(TtsEngines.doubao3, 19000, null);
      expect(container.read(ttsEngineIdProvider), TtsEngines.doubao);
      expect(notices.last, contains('豆包语音合成 2.0'));
      notifier.onEngineUsed!(TtsEngines.doubao, 19000, null);
      expect(container.read(ttsEngineIdProvider), TtsEngines.mimo);
      expect(notifier.engine, isNull);
    });

    test('升级时把以前选的换成自动，只做一次；自己填的端点不动', () async {
      await storage.setSetting(AppConstants.llmProviderKey, 'ark_evolving');
      await storage.setSetting(
          AppConstants.visionModelKey, LlmProvider.customVisionId);
      await storage.setSetting(AppConstants.asrEngineKey, 'doubao');
      await switchToAutoModels(storage);
      expect(storage.getSetting<String>(AppConstants.llmProviderKey), 'auto');
      expect(storage.getSetting<String>(AppConstants.visionModelKey),
          LlmProvider.customVisionId);
      expect(storage.getSetting<String>(AppConstants.asrEngineKey), 'auto');
      await storage.setSetting(AppConstants.asrEngineKey, 'mimo');
      await switchToAutoModels(storage);
      expect(storage.getSetting<String>(AppConstants.asrEngineKey), 'mimo');
    });
  });

  group('当场换', () {
    http.Response reply(String text) => http.Response.bytes(
        utf8.encode(jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({'reply': text, 'emotion': 'neutral'})
              }
            }
          ]
        })),
        200);

    Future<Map<String, String>> ask(DeepSeekApi api) => api.sendMessage(
        character: PresetCharacters.getPresets().first,
        history: const [],
        userMessage: '在吗');

    test('免费额度用完：同一句话由下一个模型答上', () async {
      for (final body in const [
        '{"error":{"code":"AllocationQuota.FreeTierOnly"}}',
        // 2027-01-02 百炼实际返回的
        r'{"error":{"message":"Free quota exhausted. To continue accessing the '
            r'model on a paid basis, please add funds or disable the \"use free '
            r'tier only\" mode in the management console.",'
            r'"type":"insufficient_quota","code":"insufficient_quota"}}',
      ]) {
        final reasons = <String>[];
        final second = DeepSeekApi(
            apiKey: 'k', client: MockClient((_) async => reply('在呢')));
        final api = AutoLlmApi(
          apiKey: 'k',
          provider: LlmProvider.bailianDeepseek,
          client: MockClient((_) async => http.Response(body, 403)),
          next: (error) {
            reasons.add(error.message);
            return second;
          },
        );
        expect((await ask(api))['reply'], '在呢');
        expect(reasons, [qwenFreeTierMessage]);
      }
    });

    test('密钥不对不换，直接报出来', () async {
      final api = AutoLlmApi(
        apiKey: 'k',
        provider: LlmProvider.bailianDeepseek,
        client: MockClient((_) async => http.Response('{}', 401)),
        next: (_) => fail('不该换'),
      );
      await expectLater(ask(api), throwsA(isA<ApiRequestException>()));
    });

    http.StreamedResponse streamed(String text) => http.StreamedResponse(
        Stream.fromIterable([
          for (final piece in [
            '{"emotion":"neutral","action":"talk","reply":"',
            text,
            '"}'
          ])
            utf8.encode('data: ${jsonEncode({
                  'choices': [
                    {
                      'delta': {'content': piece}
                    }
                  ]
                })}\n\n'),
          utf8.encode('data: [DONE]\n\n'),
        ]),
        200);

    AutoLlmApi racing(MockClient main, MockClient spare, List<String> used) =>
        AutoLlmApi(
          apiKey: 'k',
          provider: LlmProvider.bailianDeepseek,
          maxRetries: 1,
          client: main,
          next: (_) => null,
          backup: () => DeepSeekApi(
              apiKey: 'k',
              provider: LlmProvider.qwen35b,
              maxRetries: 1,
              client: spare),
          onBackupUsed: used.add,
          patience: const Duration(milliseconds: 60),
        );

    Future<(String, String)> stream(DeepSeekApi api) async {
      final live = StringBuffer();
      final reply = await api.sendMessage(
          character: PresetCharacters.getPresets().first,
          history: const [],
          userMessage: '在吗',
          onReplyDelta: live.write);
      return (reply['reply']!, live.toString());
    }

    test('主力按时回：不惊动备用的', () async {
      final used = <String>[];
      final api = racing(
          MockClient.streaming((_, __) async => streamed('在呢')),
          MockClient.streaming((_, __) async => fail('不该用备用的')),
          used);
      expect(await stream(api), ('在呢', '在呢'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(used, isEmpty);
    });

    test('主力卡住：备用的顶上，主力迟到的字不混进来', () async {
      final used = <String>[];
      final late = Completer<http.StreamedResponse>();
      final api = racing(MockClient.streaming((_, __) => late.future),
          MockClient.streaming((_, __) async => streamed('我在')), used);
      expect(await stream(api), ('我在', '我在'));
      expect(used, [LlmProvider.qwen35b.id]);
      late.complete(streamed('迟到的话'));
      await pumpEventQueue();
    });

    test('主力卡住、备用出错：继续等主力', () async {
      final used = <String>[];
      final slow = Completer<http.StreamedResponse>();
      Timer(const Duration(milliseconds: 200),
          () => slow.complete(streamed('来了')));
      final api = racing(MockClient.streaming((_, __) => slow.future),
          MockClient((_) async => http.Response('{}', 401)), used);
      expect(await stream(api), ('来了', '来了'));
      expect(used, isEmpty);
    });

    test('密钥不对：备用的也不试', () async {
      final api = racing(MockClient((_) async => http.Response('{}', 401)),
          MockClient((_) async => fail('不该用备用的')), []);
      await expectLater(stream(api), throwsA(isA<ApiRequestException>()));
    });
  });
}
