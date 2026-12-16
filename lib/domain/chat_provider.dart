import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants.dart';
import '../models/message.dart';
import '../data/storage_service.dart';
import '../data/api_keys.dart';
import '../data/deepseek_api.dart';
import '../data/llm_provider.dart';
import '../data/usage_meter.dart';
import 'character_provider.dart';

/// 密钥改动计数：设置页保存密钥后 +1，依赖密钥的客户端随之重建，
/// 不用重启就能生效。
final apiKeysVersionProvider = StateProvider<int>((ref) => 0);

/// 自定义 OpenAI 兼容端点改动计数。
final customLlmVersionProvider = StateProvider<int>((ref) => 0);

/// 当前选择的语言模型
///
/// 使用 StateProvider 而非 Provider：Provider 的结果会被永久缓存，
/// 切换供应商后 UI 与实际调用的客户端都拿不到新值。
/// 初始值从本地存储读取，切换时由调用方同时写存储并更新 state，
/// 以便 [llmApiProvider] 等依赖者自动重建。
final llmProviderProvider = StateProvider<LlmProvider>((ref) {
  ref.watch(customLlmVersionProvider);
  final storage = ref.watch(storageServiceProvider);
  return LlmProvider.fromId(
    storage.getSetting<String>(AppConstants.llmProviderKey),
    storage: storage,
  );
});

/// 当前选择的识图模型（工作陪伴、游戏陪伴时看屏幕用）。
///
/// 没选过时按实测的推荐顺序挑一个已经有密钥的（见 [LlmProvider.defaultVision]）。
final visionProviderProvider = StateProvider<LlmProvider>((ref) {
  ref.watch(customLlmVersionProvider);
  final storage = ref.watch(storageServiceProvider);
  final saved = LlmProvider.visionFromId(
    storage.getSetting<String>(AppConstants.visionModelKey),
    storage: storage,
  );
  if (saved != null) return saved;
  return LlmProvider.defaultVision(ApiKeys(storage).has);
});

// 语言模型客户端：密钥取“语言模型”下给这家平台填的那把（没填时沿用别处填过的）
final llmApiProvider = Provider<DeepSeekApi?>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final provider = ref.watch(llmProviderProvider);
  ref.watch(apiKeysVersionProvider);
  final apiKey = ApiKeys(storage).read(ModelRole.chat, provider.vendor);
  if (apiKey.isEmpty && !provider.allowsEmptyKey) return null;
  final meter = UsageMeter(storage);
  final api = DeepSeekApi(apiKey: apiKey, provider: provider, onUsage: meter.add);
  ref.onDispose(api.dispose);
  return api;
});

/// 识图模型客户端：只用来把截图变成文字记录。没填密钥时为 null。
final visionApiProvider = Provider<DeepSeekApi?>((ref) {
  final storage = ref.watch(storageServiceProvider);
  final provider = ref.watch(visionProviderProvider);
  ref.watch(apiKeysVersionProvider);
  final apiKey = ApiKeys(storage).read(ModelRole.vision, provider.vendor);
  if (apiKey.isEmpty && !provider.allowsEmptyKey) return null;
  final meter = UsageMeter(storage);
  final api = DeepSeekApi(apiKey: apiKey, provider: provider, onUsage: meter.add);
  ref.onDispose(api.dispose);
  return api;
});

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

      // 调用DeepSeek API
      final response = await api.sendMessage(
        character: character,
        history: history,
        userMessage: content,
        additionalSystemPrompt: extraContext,
        imageJpeg: imageJpeg,
        images: images,
        onReplyDelta: onReplyDelta,
        cancelToken: cancelToken,
        onMeta: onMeta == null
            ? null
            : (emotion, action) => onMeta(
                emotion == null || emotionFilter == null
                    ? emotion
                    : emotionFilter(emotion),
                action),
      );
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

  /// 删除指定消息
  Future<void> deleteMessage(String characterId, String messageId) async {
    await _storage.deleteMessage(messageId);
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
