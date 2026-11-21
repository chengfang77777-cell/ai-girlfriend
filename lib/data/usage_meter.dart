import 'storage_service.dart';

/// 当天的模型用量统计（只存在本机）。
class UsageToday {
  const UsageToday({
    this.requests = 0,
    this.promptTokens = 0,
    this.completionTokens = 0,
  });

  final int requests;
  final int promptTokens;
  final int completionTokens;

  /// 按 mimo-v2.6-flash 的国内按量价格估算（输入 1 元、输出 2 元 / 百万 Token，
  /// 官方定价页 2026-10-21 更新）。没算缓存折扣，所以是上限。
  double get estimatedYuanOnMimoFlash =>
      promptTokens / 1e6 * 1.0 + completionTokens / 1e6 * 2.0;

  /// 按当前对话供应商估算今日费用（自定义/本地端点返回 null）。
  double? estimatedYuanFor(String providerId) => switch (providerId) {
        'mimo' => estimatedYuanOnMimoFlash,
        'deepseek' => promptTokens / 1e6 * 2.0 + completionTokens / 1e6 * 3.0,
        'ark_evolving' =>
          promptTokens / 1e6 * 0.8 + completionTokens / 1e6 * 2.0,
        _ => null,
      };
}

/// 记录每天调用了多少次对话模型、用了多少 Token，让“看屏幕”的开销看得见。
class UsageMeter {
  UsageMeter(this._storage, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final StorageService _storage;
  final DateTime Function() _clock;

  static const _key = 'companion_usage_v1';

  String _today() {
    final now = _clock();
    return '${now.year}-${now.month}-${now.day}';
  }

  UsageToday today() {
    final raw = _storage.getSetting<dynamic>(_key);
    if (raw is! Map || raw['day'] != _today()) return const UsageToday();
    return UsageToday(
      requests: raw['requests'] is int ? raw['requests'] as int : 0,
      promptTokens: raw['prompt'] is int ? raw['prompt'] as int : 0,
      completionTokens: raw['completion'] is int ? raw['completion'] as int : 0,
    );
  }

  void add(int promptTokens, int completionTokens) {
    final current = today();
    // 不等待写盘：统计丢一两次无所谓，不能拖慢对话
    _storage.setSetting(_key, {
      'day': _today(),
      'requests': current.requests + 1,
      'prompt': current.promptTokens + promptTokens,
      'completion': current.completionTokens + completionTokens,
    });
  }
}
