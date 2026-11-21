import 'storage_service.dart';

/// 密钥按“用途”分开存：语言模型、识图模型、语音模型、语音输入各填各的。
enum ModelRole {
  chat('语言模型'),
  vision('识图模型'),
  tts('语音模型'),
  asr('语音输入');

  const ModelRole(this.label);
  final String label;
}

/// 一次密钥查找的结果。
class ResolvedKey {
  const ResolvedKey(this.key, {this.borrowedFrom, this.legacy = false});

  final String key;

  /// 这把密钥不是在本用途下填的，而是沿用了别的用途里同一家平台的密钥。
  final ModelRole? borrowedFrom;

  /// 来自分开存放之前的旧设置。
  final bool legacy;

  bool get isEmpty => key.isEmpty;
  bool get isOwn => key.isNotEmpty && borrowedFrom == null && !legacy;
}

/// 各平台 API 密钥的存取。
///
/// 每个“用途 + 平台”一格（`apikey.<用途>.<平台>`），所以在下拉框里换模型时，
/// 之前给那家平台填过的密钥还在。某一格没填时，按顺序沿用：别的用途里同一家
/// 平台的密钥 → 分开存放之前的旧设置。这样同一把密钥不用重复填。
class ApiKeys {
  const ApiKeys(this.storage);

  final StorageService storage;

  /// 分开存放之前各平台密钥的键名。
  static const Map<String, String> legacyKeys = {
    'deepseek': 'deepseek_api_key',
    'mimo': 'mimo_api_key',
    'dashscope': 'dashscope_api_key',
    'ark': 'ark_api_key',
    'zhipu': 'zhipu_api_key',
    'doubao_speech': 'doubao_speech_api_key',
  };

  static String slot(ModelRole role, String vendor) =>
      'apikey.${role.name}.$vendor';

  String _read(String key) {
    final value = storage.getSetting<dynamic>(key);
    return value is String ? value.trim() : '';
  }

  /// 只看这一格里填的密钥。
  String own(ModelRole role, String vendor) => _read(slot(role, vendor));

  /// 这个用途下实际会用到的密钥，以及它是从哪儿来的。
  ResolvedKey resolve(ModelRole role, String vendor) {
    final mine = own(role, vendor);
    if (mine.isNotEmpty) return ResolvedKey(mine);
    for (final other in ModelRole.values) {
      if (other == role) continue;
      final key = own(other, vendor);
      if (key.isNotEmpty) return ResolvedKey(key, borrowedFrom: other);
    }
    final legacyName = legacyKeys[vendor];
    final old = legacyName == null ? '' : _read(legacyName);
    return ResolvedKey(old, legacy: old.isNotEmpty);
  }

  String read(ModelRole role, String vendor) => resolve(role, vendor).key;

  /// 不管哪个用途，只要给这家平台填过密钥就返回它。
  String any(String vendor) => resolve(ModelRole.values.first, vendor).key;

  bool has(String vendor) => any(vendor).isNotEmpty;

  Future<void> save(ModelRole role, String vendor, String value) =>
      storage.setSetting(slot(role, vendor), value.trim());
}
