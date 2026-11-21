import 'dart:convert';

import '../models/character.dart';
import '../models/message.dart';
import 'storage_service.dart';

/// 本地全量数据备份与迁移（JSON 格式）。
///
/// 包含：自定义角色、全部聊天消息、长期记忆、心情/亲密度、用户个人档案、
/// 陪伴开关与自定义作息；默认**剥离所有 API Key**（仅在 [includeApiKeys]
/// 为 true 时才导出密钥）。
class BackupService {
  const BackupService(this._storage);

  final StorageService _storage;
  static const int schemaVersion = 1;

  static bool isApiKeySetting(String key) =>
      key.startsWith('apikey.') ||
      key.endsWith('_api_key') ||
      key == 'doubao_tts_slots';

  String exportJson({bool includeApiKeys = false}) {
    final customChars = _storage
        .getCustomCharacters()
        .map((c) => c.toJson())
        .toList();

    final messagesByChar = <String, List<Map<String, dynamic>>>{};
    for (final c in _storage.getAllCharacters()) {
      final msgs = _storage.getMessages(c.id);
      if (msgs.isNotEmpty) {
        messagesByChar[c.id] = [for (final m in msgs) m.toJson()];
      }
    }

    final settings = <String, dynamic>{};
    for (final key in _storage.settingsBox.keys) {
      if (key is! String) continue;
      if (!includeApiKeys && isApiKeySetting(key)) continue;
      settings[key] = _storage.settingsBox.get(key);
    }

    final payload = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'includesApiKeys': includeApiKeys,
      'customCharacters': customChars,
      'messages': messagesByChar,
      'settings': settings,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// 导入备份 JSON，返回导入统计摘要（角色数、消息数、设置项数）。
  Future<({int characters, int messages, int settings})> importJson(
    String rawJson, {
    bool overwrite = false,
  }) async {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件格式无效');
    }
    final ver = decoded['schemaVersion'];
    if (ver is! int || ver < 1 || ver > schemaVersion) {
      throw const FormatException('不支持的备份文件版本');
    }

    if (overwrite) {
      for (final c in _storage.getCustomCharacters()) {
        await _storage.deleteCharacter(c.id);
      }
      await _storage.clearAllMessages();
    }

    var charCount = 0;
    final rawChars = decoded['customCharacters'];
    if (rawChars is List) {
      for (final item in rawChars) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final char = Character.fromJson(map).copyWith(isPreset: false);
          await _storage.addCharacter(char);
          charCount++;
        }
      }
    }

    var msgCount = 0;
    final rawMsgs = decoded['messages'];
    if (rawMsgs is Map) {
      final existingIds = <String>{};
      if (!overwrite) {
        for (final m in _storage.messagesBox.values) {
          existingIds.add(m.id);
        }
      }
      for (final entry in rawMsgs.entries) {
        final list = entry.value;
        if (list is! List) continue;
        final toAdd = <Message>[];
        for (final item in list) {
          if (item is! Map) continue;
          final msg = Message.fromJson(Map<String, dynamic>.from(item));
          if (overwrite || !existingIds.contains(msg.id)) {
            toAdd.add(msg);
            existingIds.add(msg.id);
          }
        }
        if (toAdd.isNotEmpty) {
          await _storage.addMessages(toAdd);
          msgCount += toAdd.length;
        }
      }
    }

    var settingCount = 0;
    final rawSettings = decoded['settings'];
    if (rawSettings is Map) {
      for (final entry in rawSettings.entries) {
        final k = entry.key;
        if (k is! String) continue;
        await _storage.setSetting(k, entry.value);
        settingCount++;
      }
    }

    return (characters: charCount, messages: msgCount, settings: settingCount);
  }
}
