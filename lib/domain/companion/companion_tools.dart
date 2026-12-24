import 'dart:convert';

import '../../core/backgrounds.dart';
import '../../core/rooms.dart';

/// 轻量级白名单工具调用指令（仅限安全本地动作，不执行任意命令）。
class CompanionToolCall {
  const CompanionToolCall({
    required this.name,
    required this.args,
  });

  final String name;
  final Map<String, dynamic> args;

  Map<String, dynamic> toJson() => {
        'name': name,
        'args': args,
      };
}

/// 严格白名单工具调用解析与参数校验器。
///
/// 仅放行以下 5 个动作：
/// - `set_timer`: `minutes` (1..240), `label` (可选字符串 <=30 字)
/// - `add_reminder`: `text` (非空 <=80 字), `date` (可选 YYYY-MM-DD), `part` (morning|afternoon|evening)
/// - `change_background`: `id` (必须在 [PresetBackgrounds.all] 中，或者是 `room`：回她自己的房间)
/// - `switch_mode`: `mode` in {chat, work, game, watch, study}
/// - `toggle_white_noise`: `track` in {rain, fireplace, ocean, cafe, forest, all}, `enabled` (bool)
class CompanionToolParser {
  CompanionToolParser._();

  static const Set<String> allowedTools = {
    'set_timer',
    'add_reminder',
    'change_background',
    'switch_mode',
    'toggle_white_noise',
  };

  static const Set<String> allowedModes = {
    'chat',
    'work',
    'game',
    'watch',
    'study',
  };

  static const Set<String> allowedTracks = {
    'rain',
    'fireplace',
    'ocean',
    'cafe',
    'forest',
    'all',
  };

  static const Set<String> _allowedParts = {'morning', 'afternoon', 'evening'};

  static CompanionToolCall? parseJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return parse(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  /// 校验并标准化任意 JSON 节点；未通过白名单或参数不合法时静默返回 null。
  static CompanionToolCall? parse(dynamic raw) {
    if (raw is String) return parseJsonString(raw);
    if (raw is! Map) return null;
    final name = (raw['name'] ?? '').toString().trim();
    if (!allowedTools.contains(name)) return null;
    final rawArgs = raw['args'];
    final argsMap = rawArgs is Map
        ? Map<String, dynamic>.from(rawArgs)
        : <String, dynamic>{};

    switch (name) {
      case 'set_timer':
        final rawMin = argsMap['minutes'];
        final mins = rawMin is num
            ? rawMin.round()
            : int.tryParse(rawMin?.toString() ?? '');
        if (mins == null || mins < 1 || mins > 240) return null;
        final rawLabel = (argsMap['label'] ?? '').toString().trim();
        final label = rawLabel.length > 30 ? rawLabel.substring(0, 30) : rawLabel;
        return CompanionToolCall(
          name: name,
          args: {
            'minutes': mins,
            if (label.isNotEmpty) 'label': label,
          },
        );

      case 'add_reminder':
        final text = (argsMap['text'] ?? '').toString().trim();
        if (text.isEmpty) return null;
        final safeText = text.length > 80 ? text.substring(0, 80) : text;
        final date = (argsMap['date'] ?? '').toString().trim();
        final part = (argsMap['part'] ?? '').toString().trim();
        return CompanionToolCall(
          name: name,
          args: {
            'text': safeText,
            if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) 'date': date,
            if (_allowedParts.contains(part)) 'part': part,
          },
        );

      case 'change_background':
        final id = (argsMap['id'] ?? '').toString().trim();
        if (id != Rooms.backgroundId &&
            !PresetBackgrounds.all.any((b) => b.id == id)) {
          return null;
        }
        return CompanionToolCall(name: name, args: {'id': id});

      case 'switch_mode':
        final mode = (argsMap['mode'] ?? '').toString().trim();
        if (!allowedModes.contains(mode)) return null;
        return CompanionToolCall(name: name, args: {'mode': mode});

      case 'toggle_white_noise':
        final track = (argsMap['track'] ?? 'rain').toString().trim();
        if (!allowedTracks.contains(track)) return null;
        final enabled = argsMap['enabled'];
        if (enabled is! bool) return null;
        return CompanionToolCall(
          name: name,
          args: {'track': track, 'enabled': enabled},
        );

      default:
        return null;
    }
  }
}
