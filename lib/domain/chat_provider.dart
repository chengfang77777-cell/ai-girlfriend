import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants.dart';
import '../models/message.dart';
import '../data/storage_service.dart';
import '../data/api_keys.dart';
import '../data/auto_llm_api.dart';
import '../data/deepseek_api.dart';
import '../data/free_quota.dart';
import '../data/llm_provider.dart';
import '../data/usage_meter.dart';
import '../data/voice_log.dart';
import '../models/character.dart';
import 'ahead_reply.dart';
import 'character_provider.dart';

/// 密钥改动计数：设置页保存密钥后 +1，依赖密钥的客户端随之重建，
/// 不用重启就能生效。
final apiKeysVersionProvider = StateProvider<int>((ref) => 0);

/// 自定义 OpenAI 兼容端点改动计数。
final customLlmVersionProvider = StateProvider<int>((ref) => 0);

/// 免费额度记账（见 [FreeQuota]）。
final freeQuotaProvider =
    Provider<FreeQuota>((ref) => FreeQuota(ref.watch(storageServiceProvider)));

/// 有模型的免费额度用完时 +1，「自动」随之重新挑一个。
final freeQuotaVersionProvider = StateProvider<int>((ref) => 0);

/// 设置里给语言模型选的是什么：某个模型的 id，或者 [LlmProvider.autoId]。
final chatChoiceProvider = StateProvider<String>((ref) {
  final saved = ref
      .watch(storageServiceProvider)
      .getSetting<String>(AppConstants.llmProviderKey);
  return saved == LlmProvider.customChatId ||
          LlmProvider.chatModels.any((provider) => provider.id == saved)
      ? saved!
      : LlmProvider.autoId;
});

/// 设置里给识图模型选的是什么。
final visionChoiceProvider = StateProvider<String>((ref) {
  final saved = ref
      .watch(storageServiceProvider)
      .getSetting<String>(AppConstants.visionModelKey);
  return LlmProvider.visionFromId(saved) == null ? LlmProvider.autoId : saved!;
});

/// 「自动」现在挑中的那个；密钥、免费额度变了会重新挑。
LlmProvider _autoPick(Ref ref, List<LlmProvider> free) {
  ref.watch(apiKeysVersionProvider);
  ref.watch(freeQuotaVersionProvider);
  return LlmProvider.autoPick(
    free,
    hasKey: ApiKeys(ref.watch(storageServiceProvider)).has,
    isFree: ref.watch(freeQuotaProvider).isFree,
  );
}

/// 现在聊天用的语言模型（选了「自动」时是挑中的那个）。
final llmProviderProvider = Provider<LlmProvider>((ref) {
  ref.watch(customLlmVersionProvider);
  final choice = ref.watch(chatChoiceProvider);
  return choice == LlmProvider.autoId
      ? _autoPick(ref, LlmProvider.autoChat)
      : LlmProvider.fromId(choice,
          storage: ref.watch(storageServiceProvider));
});

/// 现在看屏幕用的识图模型（工作、游戏、看剧陪伴时用）。
final visionProviderProvider = Provider<LlmProvider>((ref) {
  ref.watch(customLlmVersionProvider);
  final choice = ref.watch(visionChoiceProvider);
  return LlmProvider.visionFromId(choice,
          storage: ref.watch(storageServiceProvider)) ??
      _autoPick(ref, LlmProvider.autoVision);
});

/// 记下这个模型不能用了：免费额度用完的一直记着，欠费、下线的这次运行里先不用。
void _giveUp(FreeQuota quota, String id, ApiRequestException error) =>
    error.message == qwenFreeTierMessage ? quota.markOut(id) : quota.block(id);

/// 建一个模型客户端：记用量；选的是「自动」时，免费额度用完当场换下一个。
/// [self] 是这个客户端所在的 provider，换完之后从它那里拿新的。
DeepSeekApi? _buildApi(
  Ref ref, {
  required ModelRole role,
  required LlmProvider provider,
  required bool auto,
  required DeepSeekApi? Function(ProviderContainer container) self,
}) {
  final storage = ref.watch(storageServiceProvider);
  ref.watch(apiKeysVersionProvider);
  final apiKey = ApiKeys(storage).read(role, provider.vendor);
  if (apiKey.isEmpty && !provider.allowsEmptyKey) return null;
  final meter = UsageMeter(storage);
  final quota = ref.watch(freeQuotaProvider);
  final container = ref.container;
  void repick() => container.read(freeQuotaVersionProvider.notifier).state++;

  void onUsage(int prompt, int completion) {
    meter.add(prompt, completion);
    if (quota.add(provider.id, prompt + completion)) repick();
  }

  // 主力卡住时顶上的：同一家、同一把密钥，而且免费额度用完自己会停，不会悄悄扣费
  final spares = !auto || role != ModelRole.chat
      ? const <LlmProvider>[]
      : [
          for (final p in LlmProvider.autoChat)
            if (p.id != provider.id &&
                p.vendor == provider.vendor &&
                (FreeQuota.table[p.id]?.stopsItself ?? false))
              p
        ];
  final spareApis = <String, AutoLlmApi>{};
  // 每次现挑第一个还免费的：前一个用完了，就轮到下一个当备用
  AutoLlmApi? spareApi() {
    final spare = spares.where((p) => quota.isFree(p.id)).firstOrNull;
    return spare == null
        ? null
        : spareApis.putIfAbsent(
            spare.id,
            () => AutoLlmApi(
                  apiKey: apiKey,
                  provider: spare,
                  onUsage: (prompt, completion) {
                    meter.add(prompt, completion);
                    quota.add(spare.id, prompt + completion);
                  },
                  next: (error) {
                    _giveUp(quota, spare.id, error);
                    return spareApi();
                  },
                ));
  }

  ref.onDispose(() {
    for (final api in spareApis.values) {
      api.dispose();
    }
  });

  final api = !auto
      ? DeepSeekApi(apiKey: apiKey, provider: provider, onUsage: onUsage)
      : AutoLlmApi(
          apiKey: apiKey,
          provider: provider,
          onUsage: onUsage,
          backup: spares.isEmpty ? null : spareApi,
          onBackupUsed: (id) => VoiceLog.write('[回复] 主力模型卡住了，这句由 $id 回'),
          next: (error) {
            _giveUp(quota, provider.id, error);
            repick();
            final other = self(container);
            // 没有别的可换：把原来的错误告诉用户
            return other == null || other.provider.id == provider.id
                ? null
                : other;
          },
        );
  ref.onDispose(api.dispose);
  return api;
}

// 语言模型客户端：密钥取“语言模型”下给这家平台填的那把（没填时沿用别处填过的）
final Provider<DeepSeekApi?> llmApiProvider = Provider<DeepSeekApi?>((ref) =>
    _buildApi(
      ref,
      role: ModelRole.chat,
      provider: ref.watch(llmProviderProvider),
      auto: ref.watch(chatChoiceProvider) == LlmProvider.autoId,
      self: (container) => container.read(llmApiProvider),
    ));

/// 识图模型客户端：只用来把截图变成文字记录。没填密钥时为 null。
final Provider<DeepSeekApi?> visionApiProvider = Provider<DeepSeekApi?>((ref) =>
    _buildApi(
      ref,
      role: ModelRole.vision,
      provider: ref.watch(visionProviderProvider),
      auto: ref.watch(visionChoiceProvider) == LlmProvider.autoId,
      self: (container) => container.read(visionApiProvider),
    ));

/// 4.2.0 起默认「自动（免费优先）」：把以前选过的模型换成自动，只做一次。
/// 自己填的端点不动。以后在设置里手动选了哪个，就一直用哪个。
Future<void> switchToAutoModels(StorageService storage) async {
  const doneKey = 'auto_models_v1';
  if (storage.getSetting<dynamic>(doneKey) == true) return;
  for (final key in const [
    AppConstants.llmProviderKey,
    AppConstants.visionModelKey,
    AppConstants.ttsEngineKey,
    AppConstants.asrEngineKey,
  ]) {
    final saved = storage.getSetting<dynamic>(key);
    if (saved == null ||
        saved == LlmProvider.customChatId ||
        saved == LlmProvider.customVisionId) {
      continue;
    }
    await storage.setSetting(key, LlmProvider.autoId);
  }
  await storage.setSetting(doneKey, true);
}

// 消息刷新计数器——每次发消息+1，触发UI重建
final messageRefreshProvider = StateProvider<int>((ref) => 0);

// 当前角色的消息列表（监听刷新计数器）
final currentMessagesProvider = Provider<List<Message>>((ref) {
  ref.watch(messageRefreshProvider); // 监听刷新信号
  final storage = ref.watch(storageServiceProvider);
  final currentId = ref.watch(currentCharacterIdProvider);
  if (currentId == null) return [];
  return storage.getMessages(currentId);
});

// 消息发送状态
final isSendingProvider = StateProvider<bool>((ref) => false);

// 聊天操作Notifier
class ChatNotifier extends StateNotifier<Map<String, List<Message>>> {
  final StorageService _storage;
  final DeepSeekApi? _api;

  ChatNotifier(this._storage, this._api) : super({});

  /// 发送消息并获取AI回复
  /// 返回AI生成的Message对象，如果发送失败则返回null
  ///
  /// [extraContext] 是桌面陪伴提供的“此刻的情况”（时间、屏幕日志、长期记忆），
  /// [imageJpeg] 是需要时附带的一张当前截图；两者都为空时与原先的行为完全一致。
  Future<Message?> sendMessage(
    String characterId,
    String content, {
    String? extraContext,
    Uint8List? imageJpeg,
    List<Uint8List>? images,
    String? userImagePath,
    void Function(String delta)? onReplyDelta,
    void Function(String? emotion, String? action)? onMeta,
    CancelToken? cancelToken,
  }) async {
    if (_api == null) return null;
    final userMessage = await addUserMessage(characterId, content,
        imagePath: userImagePath);
    if (userMessage == null) return null;
    return requestReply(
      userMessage,
      extraContext: extraContext,
      imageJpeg: imageJpeg,
      images: images,
      onReplyDelta: onReplyDelta,
      onMeta: onMeta,
      cancelToken: cancelToken,
    );
  }

  /// 先把你这句话存下来并返回这条消息，界面可以立刻把它显示出来；
  /// 回复用 [requestReply] 另外取。角色不存在时返回 null。
  ///
  /// 原来“存你的话”和“等她回复”绑在一起，界面要等她回复完才刷新，
  /// 你发出去的话要过几秒才出现在聊天里。
  Future<Message?> addUserMessage(String characterId, String content,
      {String? imagePath}) async {
    if (_storage.getCharacter(characterId) == null) return null;
    final now = DateTime.now();
    final userMessage = Message(
      id: now.millisecondsSinceEpoch.toString(),
      characterId: characterId,
      role: 'user',
      content: content,
      timestamp: now,
      imagePath: imagePath,
    );
    await _storage.addMessage(userMessage);
    state = {...state, characterId: _storage.getMessages(characterId)};
    return userMessage;
  }

  /// 为已经存好的 [userMessage] 取她的回复并保存；出错时原样抛给调用方。
  ///
  /// [emotionFilter] 在表情交出去、存进记录之前再修一次（桌面陪伴按她的心情修：
  /// 还在生气时不会下一句就笑）。
  Future<Message?> requestReply(
    Message userMessage, {
    String? extraContext,
    Uint8List? imageJpeg,
    List<Uint8List>? images,
    void Function(String delta)? onReplyDelta,
    void Function(String? emotion, String? action)? onMeta,
    String Function(String emotion)? emotionFilter,
    CancelToken? cancelToken,
    ReplyTuning? tuning,
    AheadReply? ahead,
  }) async {
    final api = _api;
    if (api == null) return null;
    final characterId = userMessage.characterId;
    final content = userMessage.content;
    final character = _storage.getCharacter(characterId);
    if (character == null) return null;

    try {
      // 获取历史消息（不包括刚添加的用户消息）
      final history = _storage
          .getMessages(characterId)
          .where((m) => m.id != userMessage.id)
          .toList();

      final meta = onMeta == null
          ? null
          : (String? emotion, String? action) => onMeta(
              emotion == null || emotionFilter == null
                  ? emotion
                  : emotionFilter(emotion),
              action);
      Future<Map<String, String>> ask() => api.sendMessage(
            character: character,
            history: history,
            userMessage: content,
            additionalSystemPrompt: extraContext,
            imageJpeg: imageJpeg,
            images: images,
            onReplyDelta: onReplyDelta,
            cancelToken: cancelToken,
            tuning: tuning,
            onMeta: meta,
          );
      final Map<String, String> response;
      if (ahead == null) {
        response = await ask();
      } else {
        // 你话音刚落时她就开始想了：接着那条往下说
        cancelToken?.addListener(ahead.cancel);
        var emitted = false;
        Map<String, String>? early;
        try {
          early = await ahead.attach(
              onMeta: meta,
              onDelta: (delta) {
                emitted = true;
                onReplyDelta?.call(delta);
              });
        } catch (_) {
          if (emitted || (cancelToken?.isCancelled ?? false)) rethrow;
        }
        response = early ?? await ask();
      }
      final emotion = response['emotion'] ?? 'neutral';

      // 创建AI回复消息并保存
      final aiMessage = Message(
        id: '${DateTime.now().millisecondsSinceEpoch}_ai',
        characterId: characterId,
        role: 'assistant',
        content: response['reply'] ?? '',
        timestamp: DateTime.now(),
        emotion: emotionFilter == null ? emotion : emotionFilter(emotion),
        action: response['action'],
        toolJson: response['tool'],
      );
      await _storage.addMessage(aiMessage);

      // 更新状态
      state = {...state, characterId: _storage.getMessages(characterId)};
      return aiMessage;
    } catch (e) {
      // 发生错误时重新抛出，由调用方处理
      rethrow;
    }
  }

  /// 先想着：[text] 多半就是你要说的那句，但还没确定。返回的 [AheadReply] 交给 [requestReply]。
  AheadReply? thinkAhead(Character character, String text,
      {String? extraContext,
      Uint8List? imageJpeg,
      List<Uint8List>? images,
      ReplyTuning? tuning}) {
    final api = _api;
    if (api == null || text.trim().isEmpty) return null;
    final history = _storage.getMessages(character.id).toList();
    return AheadReply(text)
      ..start((onDelta, onMeta, token) => api.sendMessage(
            character: character,
            history: history,
            userMessage: text,
            additionalSystemPrompt: extraContext,
            imageJpeg: imageJpeg,
            images: images,
            onReplyDelta: onDelta,
            onMeta: onMeta,
            cancelToken: token,
            tuning: tuning,
          ));
  }

  /// 删除指定消息
  Future<void> deleteMessage(String characterId, String messageId) async {
    await _storage.deleteMessage(messageId);
    state = {...state, characterId: _storage.getMessages(characterId)};
  }

  /// 把刚删掉的消息放回去（撤销删除、撤销清除、重说失败时换回原来那句）。
  Future<void> restoreMessages(
      String characterId, List<Message> messages) async {
    for (final message in messages) {
      await _storage.addMessage(message);
    }
    state = {...state, characterId: _storage.getMessages(characterId)};
  }

  /// 清除指定角色的全部聊天记录
  Future<void> clearChat(String characterId) async {
    await _storage.clearMessages(characterId);
    state = {...state, characterId: <Message>[]};
  }

  /// 清除所有角色的聊天记录
  Future<void> clearAllChats() async {
    await _storage.clearAllMessages();
    state = {};
  }
}

// 聊天Managed Provider
final chatNotifierProvider =
    StateNotifierProvider<ChatNotifier, Map<String, List<Message>>>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final api = ref.watch(llmApiProvider);
  return ChatNotifier(storage, api);
});
