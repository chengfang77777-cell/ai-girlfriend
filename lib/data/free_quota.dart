import 'storage_service.dart';

/// 一个模型的免费额度。
class FreeAllowance {
  const FreeAllowance(
    this.amount, {
    required this.unit,
    this.until,
    this.stopsItself = false,
    this.monthly = false,
  });

  /// 还剩多少（核对那天的数字）。
  final double amount;

  /// Token / 字符 / 秒
  final String unit;

  /// 到期日（`yyyy-MM-dd`，当天起就不算免费）；null = 不过期。
  final String? until;

  /// 用完后服务端自己会停（百炼的「免费额度用完即停」），不会扣费。
  /// 为 false 的（火山引擎）用完会直接扣费，所以要由应用提前换走。
  final bool stopsItself;

  /// 每月 1 号重发。
  final bool monthly;
}

/// 记着每个模型的免费额度用了多少、还能不能免费用（只存在本机）。
///
/// 语音合成 / 识别的 id 前面加 `tts.` / `asr.`，免得和对话模型重名。
class FreeQuota {
  FreeQuota(this._storage, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  final StorageService _storage;
  final DateTime Function() _clock;

  static const storageKey = 'free_quota_usage_v1';

  /// 用户账号里的免费额度，2026-12-31 在百炼「免费额度」页、火山方舟「开通管理」页和
  /// 豆包语音「服务管理」页逐个核对（见 log.md 第 88 条）。
  ///
  /// 数字 = 控制台上还剩的 + 本机那时已经记下的用量（剩余量是拿它减本机用量算的）。
  /// 不在表里的一律算收费：不带日期的 `deepseek-v4.1-flash`、`qwen-audio-3.1-realtime-plus`
  /// 这些额度已经过期，而且不支持「用完即停」，一用就扣费。
  static const table = <String, FreeAllowance>{
    'bailian_deepseek_1017': FreeAllowance(985000,
        unit: 'Token', until: '2027-01-17', stopsItself: true),
    'bailian_deepseek': FreeAllowance(292000,
        unit: 'Token', until: '2027-03-16', stopsItself: true),
    'bailian_kimi': FreeAllowance(990000,
        unit: 'Token', until: '2027-02-02', stopsItself: true),
    'qwen4_35b': FreeAllowance(629000,
        unit: 'Token', until: '2027-03-05', stopsItself: true),
    'qwen_max': FreeAllowance(935000,
        unit: 'Token', until: '2027-02-14', stopsItself: true),
    'ark_deepseek': FreeAllowance(485000, unit: 'Token'),
    'ark_deepseek_eco': FreeAllowance(485000, unit: 'Token'),
    'ark_kimi': FreeAllowance(490000, unit: 'Token'),
    'ark_turbo22': FreeAllowance(377000, unit: 'Token', until: '2028-12-22'),
    'ark_turbo': FreeAllowance(385000, unit: 'Token', until: '2028-11-11'),
    'ark_lite': FreeAllowance(316000, unit: 'Token', until: '2028-11-11'),
    'tts.qwen_realtime': FreeAllowance(771000,
        unit: 'Token', until: '2027-01-26', stopsItself: true),
    // 官方送 1 万字符，一个汉字算两个字符
    'tts.qwen4': FreeAllowance(4400,
        unit: '字', until: '2027-03-31', stopsItself: true),
    // 豆包语音的试用额度官方写的是半年有效，页面上没给日期，按最早的算
    'tts.doubao3': FreeAllowance(19300, unit: '字', until: '2027-05-01'),
    'tts.doubao': FreeAllowance(17000, unit: '字', until: '2027-05-01'),
    'asr.doubao': FreeAllowance(69500, unit: '秒', until: '2027-05-01'),
    'asr.qwen4': FreeAllowance(35700,
        unit: '秒', until: '2027-03-31', stopsItself: true),
    'asr.paraformer':
        FreeAllowance(36000, unit: '秒', stopsItself: true, monthly: true),
  };

  /// 用量是按应用自己记的数估的，用完会扣费的那些只用到九成就换走。
  static const safeShare = 0.9;

  /// 这次运行里用不了的（账户欠费、模型下线），重启后再试。
  final Set<String> _blocked = {};

  /// 已经报过“用完了”的，不重复报。
  final Set<String> _reported = {};

  String get _month {
    final now = _clock();
    return '${now.year}-${now.month}';
  }

  Map<String, dynamic> _all() {
    final raw = _storage.getSetting<dynamic>(storageKey);
    return raw is Map ? Map<String, dynamic>.from(raw) : {};
  }

  ({double used, bool out}) _state(String id) {
    final raw = _all()[id];
    if (raw is! Map) return (used: 0, out: false);
    if ((table[id]?.monthly ?? false) && raw['month'] != _month) {
      return (used: 0, out: false);
    }
    return (
      used: raw['used'] is num ? (raw['used'] as num).toDouble() : 0,
      out: raw['out'] == true,
    );
  }

  void _write(String id, double used, bool out) {
    // 不等待写盘：不能拖慢对话
    _storage.setSetting(storageKey, {
      ..._all(),
      id: {'used': used, 'out': out, 'month': _month},
    });
  }

  /// 现在用它要不要钱。清单里没有的模型一律算收费。
  bool isFree(String id) {
    final allowance = table[id];
    if (allowance == null || _blocked.contains(id)) return false;
    final until = allowance.until;
    if (until != null && !_clock().isBefore(DateTime.parse(until))) {
      return false;
    }
    final state = _state(id);
    if (state.out) return false;
    return allowance.stopsItself ||
        state.used < allowance.amount * safeShare;
  }

  /// 估算还剩多少；清单里没有的返回 null。
  double? remaining(String id) {
    final allowance = table[id];
    if (allowance == null) return null;
    final left = allowance.amount - _state(id).used;
    return left < 0 ? 0 : left;
  }

  /// 给用户看的剩余量，比如“约 99 万 Token”“约 9.8 小时”。
  String? remainingText(String id) {
    final left = remaining(id);
    if (left == null) return null;
    final unit = table[id]!.unit;
    if (unit == '秒') return '约 ${(left / 3600).toStringAsFixed(1)} 小时';
    return left >= 10000
        ? '约 ${(left / 10000).toStringAsFixed(left >= 100000 ? 0 : 1)} 万${unit == 'Token' ? ' ' : ''}$unit'
        : '约 ${left.round()} $unit';
  }

  /// 记一笔用量。刚好从“免费”变成“不免费”时返回 true（只返回一次）。
  bool add(String id, num amount) {
    if (!table.containsKey(id)) return false;
    if (amount > 0) {
      final state = _state(id);
      _write(id, state.used + amount, state.out);
    }
    return !isFree(id) && _reported.add(id);
  }

  /// 服务端说免费额度用完了。
  void markOut(String id) {
    if (!table.containsKey(id)) return;
    _reported.add(id);
    _write(id, _state(id).used, true);
  }

  /// 这次运行里先不用它了。
  void block(String id) => _blocked.add(id);

  /// 按顺序挑第一个有密钥、还免费的；免费的都没有时挑 [paid] 里第一个有密钥的。
  static String? pick({
    required List<String> free,
    required List<String> paid,
    required bool Function(String id) hasKey,
    required bool Function(String id) isFree,
  }) {
    for (final id in free) {
      if (hasKey(id) && isFree(id)) return id;
    }
    for (final id in paid) {
      if (hasKey(id)) return id;
    }
    return null;
  }
}
