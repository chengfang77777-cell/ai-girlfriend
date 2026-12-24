import 'dart:io';

import 'package:hive/hive.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import '../models/message.dart';
import '../models/character.dart';
import '../core/constants.dart';
import 'desktop_bridge.dart';
import 'hive_cipher_store.dart';
import 'hive_file.dart';
import 'preset_characters.dart';
import '../core/secrets.dart';
import 'api_keys.dart';
import 'secret_box.dart';

/// 本地存储服务 - 负责Hive数据库的管理和操作
///
/// 架构设计要点：
/// 1. 单例模式确保全局唯一存储实例
/// 2. 分层缓存策略：内存缓存+磁盘持久化
/// 3. 事务性消息管理：批量操作原子性
/// 4. 容量管理：自动清理旧消息防止存储膨胀
class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  // 内存缓存提升读取性能
  final Map<String, List<Message>> _messageCache = {};
  final Set<String> _dirtyCharacters = {};

  /// 解开后的密钥，只放在内存里；数据库里存的是密文（见 [SecretBox]）。
  final Map<String, String> _secrets = {};
  static const _secretBox = SecretBox();

  /// 这个设置项是不是密钥（按用途存的 `apikey.*`，和分开存放之前的旧键名）。
  /// `zhipu_api_key` 是已经去掉的智谱模型留下的，仍然按密钥对待，不会被导出。
  static bool isSecretKey(String key) =>
      key.startsWith('apikey.') ||
      key == 'zhipu_api_key' ||
      ApiKeys.legacyKeys.containsValue(key);

  late Box<Character> _charactersBox;
  late Box<Message> _messagesBox;
  late Box _settingsBox;

  // 公开访问器
  Box<Character> get charactersBox => _charactersBox;
  Box<Message> get messagesBox => _messagesBox;
  Box get settingsBox => _settingsBox;

  /// 初始化存储服务 - 必须在使用前调用
  ///
  /// 传入 [bridge] 时启用本地 AES-256 加密（Windows 经 DPAPI 托管密钥），
  /// 若检测到旧版明文 Box 则在首次启动时无损迁移至加密存储。
  Future<void> init({
    DesktopBridge? bridge,
    Future<Directory> Function()? keyDirectoryProvider,
    bool enableEncryption = !kIsWeb,
  }) async {
    // Hive.initFlutter() 已在 main.dart 中调用，此处不再重复

    // 注册适配器需包裹在try-catch中防止重复注册
    try {
      Hive.registerAdapter(CharacterAdapter());
      Hive.registerAdapter(MessageAdapter());
    } catch (e) {
      debugPrint('Adapter already registered: $e');
    }

    // 启动失败后重试、换回备份会再初始化一次：不能留着上一次读的记录
    _messageCache.clear();
    _dirtyCharacters.clear();

    HiveCipher? cipher;
    final cipherStore = HiveCipherStore(
      bridge: bridge,
      directoryProvider: keyDirectoryProvider,
    );
    if (enableEncryption) {
      try {
        cipher = await cipherStore.loadOrCreateCipher();
      } on DataUnreadableException {
        rethrow;
      } catch (e) {
        debugPrint('[Storage] Cipher unavailable, falling back: $e');
      }
    }
    final directory = await _dataDirectory(keyDirectoryProvider);
    _charactersBox = await _openSafely<Character>(
        AppConstants.charactersBox, directory, cipher, cipherStore);
    _messagesBox = await _openSafely<Message>(
        AppConstants.messagesBox, directory, cipher, cipherStore);
    _settingsBox = await _openSafely<dynamic>(
        AppConstants.settingsBox, directory, cipher, cipherStore);

    await _unlockSecrets();

    // 首次运行初始化预设角色
    if (_charactersBox.isEmpty) {
      await _initPresetCharacters();
    } else {
      // 强制更新预设角色数据（确保模型路径等字段最新）
      await _updatePresetCharacters();
    }

    // 预配置 DeepSeek API Key
    // 仅当本地尚未配置时，才写入 secrets.dart 中的内置 key
    // （secrets.dart 已被 .gitignore 忽略，不会随仓库提交，避免密钥泄露）
    final storedApiKey = getSetting<String?>(AppConstants.apiKeyKey);
    if (storedApiKey == null || storedApiKey.isEmpty) {
      const builtinKey = Secrets.deepseekApiKey;
      if (builtinKey.isNotEmpty) {
        await setSetting(AppConstants.apiKeyKey, builtinKey);
      }
    }

    // 预配置 MiMo TTS API Key
    // 仅当本地尚未配置时，才写入 secrets.dart 中的内置 key
    final storedMimoApiKey = getSetting<String?>(AppConstants.mimoApiKeyKey);
    if (storedMimoApiKey == null || storedMimoApiKey.isEmpty) {
      const builtinMimoKey = Secrets.mimoApiKey;
      if (builtinMimoKey.isNotEmpty) {
        await setSetting(AppConstants.mimoApiKeyKey, builtinMimoKey);
      }
    }

    debugPrint('StorageService initialized successfully');
  }

  /// 这次启动把以前留下的明文密钥换成了密文。
  bool migratedSecrets = false;

  /// 把密钥解到内存里；以前存的明文趁这时换成密文。
  Future<void> _unlockSecrets() async {
    _secrets.clear();
    migratedSecrets = false;
    for (final key in _settingsBox.keys.whereType<String>().toList()) {
      if (!isSecretKey(key)) continue;
      final stored = _settingsBox.get(key);
      if (stored is! String || stored.isEmpty) continue;
      if (stored.startsWith(SecretBox.prefix)) {
        final plain = _secretBox.open(stored);
        if (plain != null) _secrets[key] = plain;
        // 解不开（换了电脑或 Windows 账户）：当作没填，密文留着不动
        continue;
      }
      _secrets[key] = stored;
      final sealed = _secretBox.seal(stored);
      // 能原样解回来才替换，绝不把唯一的一份密钥弄丢
      if (sealed != null && _secretBox.open(sealed) == stored) {
        await _settingsBox.put(key, sealed);
        migratedSecrets = true;
      }
    }
    // 数据库文件是追加写的：压缩一次，旧的明文才真的从文件里消失
    if (migratedSecrets) await _settingsBox.compact();
  }

  /// 数据文件在哪个目录；测试环境里问不到时返回 null。
  Future<Directory?> _dataDirectory(
      Future<Directory> Function()? provider) async {
    if (kIsWeb) return null;
    try {
      return await (provider ?? getApplicationDocumentsDirectory)();
    } catch (_) {
      return null;
    }
  }

  /// 先认清文件再打开（见 [HiveFileReport]）：认不出来就抛 [DataUnreadableException]，
  /// 文件原样留着。没加密的旧数据在这里换成加密的。
  Future<Box<T>> _openSafely<T>(String name, Directory? directory,
      HiveCipher? cipher, HiveCipherStore cipherStore) async {
    // 不知道文件在哪就没法先看：不许数据库自己修，对不上直接报错
    if (directory == null) {
      return Hive.openBox<T>(name,
          encryptionCipher: cipher, crashRecovery: kIsWeb);
    }
    final file = File('${directory.path}${Platform.pathSeparator}$name.hive');
    final report = await HiveFileReport.inspect(file, cipher: cipher);
    if (report.kind == HiveFileKind.unreadable) {
      throw DataUnreadableException(
          '$name.hive 读不出来（${report.totalBytes} 字节）：钥匙不对，或者文件坏了');
    }
    if (report.tailDamaged) {
      // 只有末尾坏了：先把原样留一份，再让数据库去掉坏的那一截
      final now = DateTime.now();
      await file.copy('${file.path}.damaged-${now.millisecondsSinceEpoch}');
      debugPrint('[Storage] $name.hive tail damaged at ${report.goodBytes}'
          ' of ${report.totalBytes}');
    }
    if (cipher != null && report.kind == HiveFileKind.plain) {
      await _encryptBox<T>(name, file, cipher);
    }
    final box = await Hive.openBox<T>(name, encryptionCipher: cipher);
    if (cipher != null) await cipherStore.markBoxMigrated(name);
    return box;
  }

  /// 没加密的旧数据换成加密的：先写成另一个文件，核对条数无误再替换，中途断电不丢数据。
  Future<void> _encryptBox<T>(String name, File file, HiveCipher cipher) async {
    final plain = await Hive.openBox<T>(name);
    final snapshot = Map<dynamic, T>.from(plain.toMap());
    await plain.close();

    final tempName = '${name}_encrypting';
    await Hive.deleteBoxFromDisk(tempName);
    final temp = await Hive.openBox<T>(tempName, encryptionCipher: cipher);
    await temp.putAll(snapshot);
    await temp.flush();
    final written = temp.length;
    final tempPath = temp.path;
    await temp.close();
    final report = tempPath == null
        ? null
        : await HiveFileReport.inspect(File(tempPath), cipher: cipher);
    if (tempPath == null ||
        written != snapshot.length ||
        (snapshot.isNotEmpty &&
            (report!.kind != HiveFileKind.encrypted || report.tailDamaged))) {
      throw DataUnreadableException('$name 加密后核对不上，没有替换原来的文件');
    }
    await File(tempPath).rename(file.path);
    await Hive.deleteBoxFromDisk(tempName);
  }

  // ========== 消息操作 ==========

  /// 某个角色的消息缓存；还没读过时先从数据库读全。
  /// （原来没读过就直接放一个空列表再加新消息，之前的记录要重启才看得见。）
  List<Message> _cacheOf(String characterId) =>
      _messageCache.putIfAbsent(
          characterId,
          () => _messagesBox.values
              .where((m) => m.characterId == characterId)
              .toList()
            ..sort((a, b) => a.timestamp.compareTo(b.timestamp)));

  /// 放进缓存并保持时间顺序；绝大多数时候就是接在最后。
  void _insertSorted(Message message) {
    final list = _cacheOf(message.characterId);
    list.removeWhere((m) => m.id == message.id);
    var at = list.length;
    while (at > 0 && list[at - 1].timestamp.isAfter(message.timestamp)) {
      at--;
    }
    list.insert(at, message);
  }

  /// 添加消息。聊天记录一直留着，不会因为聊得多了自动删旧的。
  Future<void> addMessage(Message message) async {
    // 先写入磁盘保证持久化
    await _messagesBox.put(message.id, message);

    // 更新内存缓存
    _insertSorted(message);

    // 标记角色为脏
    _dirtyCharacters.add(message.characterId);
  }

  /// 批量添加消息（事务性）
  Future<void> addMessages(List<Message> messages) async {
    for (final message in messages) {
      await _messagesBox.put(message.id, message);
      _insertSorted(message);
      _dirtyCharacters.add(message.characterId);
    }
  }

  /// 获取指定角色的消息列表
  List<Message> getMessages(String characterId) {
    return List.unmodifiable(_cacheOf(characterId));
  }

  /// 删除单条消息
  Future<void> deleteMessage(String id) async {
    final msg = _messagesBox.get(id);
    if (msg != null) {
      await _messagesBox.delete(id);
      // 更新缓存
      if (_messageCache.containsKey(msg.characterId)) {
        _messageCache[msg.characterId]!.removeWhere((m) => m.id == id);
        _dirtyCharacters.add(msg.characterId);
      }
    }
  }

  /// 清空指定角色的所有消息
  Future<void> clearMessages(String characterId) async {
    // 使用事务批量删除
    final keys = _messagesBox.keys.where((k) {
      final msg = _messagesBox.get(k);
      return msg?.characterId == characterId;
    }).toList();

    if (keys.isNotEmpty) {
      for (final key in keys) {
        await _messagesBox.delete(key);
      }
    }

    // 清除缓存
    _messageCache.remove(characterId);
  }

  /// 清空所有角色的聊天记录（清空 messages Box 与内存缓存）
  Future<void> clearAllMessages() async {
    await _messagesBox.clear();
    _messageCache.clear();
  }

  /// 把还没落盘的写入都写完（备份之前调用，备份里才有最后几句）。
  Future<void> flush() async {
    await _messagesBox.flush();
    await _charactersBox.flush();
    await _settingsBox.flush();
  }

  // ========== 角色操作 ==========

  /// 添加新角色
  Future<void> addCharacter(Character character) async {
    await _charactersBox.put(character.id, character);
  }

  /// 更新角色信息
  Future<void> updateCharacter(Character character) async {
    await _charactersBox.put(character.id, character);
  }

  /// 删除角色及关联消息
  Future<void> deleteCharacter(String id) async {
    // 先删除关联消息
    await clearMessages(id);
    // 再删除角色
    await _charactersBox.delete(id);
  }

  /// 获取单个角色
  Character? getCharacter(String id) {
    return _charactersBox.get(id);
  }

  /// 获取所有角色
  List<Character> getAllCharacters() {
    return _charactersBox.values.toList();
  }

  /// 获取自定义角色（非预设）
  List<Character> getCustomCharacters() {
    return _charactersBox.values.where((c) => !c.isPreset).toList();
  }

  // ========== 设置操作 ==========

  /// 获取设置值
  T? getSetting<T>(String key, {T? defaultValue}) {
    if (isSecretKey(key)) return (_secrets[key] as T?) ?? defaultValue;
    return _settingsBox.get(key, defaultValue: defaultValue);
  }

  /// 更新设置值
  Future<void> setSetting(String key, dynamic value) async {
    if (isSecretKey(key)) {
      final plain = value is String ? value : '';
      if (plain.isEmpty) {
        _secrets.remove(key);
        await _settingsBox.delete(key);
        return;
      }
      _secrets[key] = plain;
      await _settingsBox.put(key, _secretBox.seal(plain) ?? plain);
      return;
    }
    await _settingsBox.put(key, value);
  }

  // 便捷访问器
  // 密钥现在按用途分开存（见 ApiKeys）；这两个访问器返回“给这家平台填过的任意一把”，
  // 分开存放之前的旧设置也算。
  String? get apiKey => _keyOf('deepseek');
  String? get mimoApiKey => _keyOf('mimo');

  String? _keyOf(String vendor) {
    final key = ApiKeys(this).any(vendor);
    return key.isEmpty ? null : key;
  }
  bool get autoPlayVoice =>
      getSetting<bool>(AppConstants.autoPlayKey, defaultValue: true) ?? true;
  String? get currentCharacterId =>
      getSetting<String?>(AppConstants.currentCharKey);

  // ========== 预设角色初始化 ==========

  /// 初始化预设角色
  Future<void> _initPresetCharacters() async {
    final presets = PresetCharacters.getPresets();
    for (final char in presets) {
      await _charactersBox.put(char.id, char);
    }

    // 还没选过人时，默认选第一个
    if (presets.isNotEmpty && currentCharacterId == null) {
      await _settingsBox.put(AppConstants.currentCharKey, presets.first.id);
    }
  }

  /// 更新预设角色数据（保留用户聊天记录，只更新角色属性）
  /// 新增的预设角色也会被添加
  Future<void> _updatePresetCharacters() async {
    final presets = PresetCharacters.getPresets();
    for (final char in presets) {
      final existing = _charactersBox.get(char.id);
      if (existing != null) {
        // 保留旧角色的消息，但更新角色属性
        await _charactersBox.put(char.id, char);
      } else {
        // 新增的预设角色
        await _charactersBox.put(char.id, char);
        debugPrint('New preset character added: ${char.name}');
      }
    }
    debugPrint('Preset characters updated');
  }

  /// 关闭存储服务
  Future<void> dispose() async {
    await _charactersBox.close();
    await _messagesBox.close();
    await _settingsBox.close();
    _messageCache.clear();
    _dirtyCharacters.clear();
  }
}
