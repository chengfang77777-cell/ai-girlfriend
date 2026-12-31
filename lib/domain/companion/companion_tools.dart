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
/// 仅放行以下 8 个动作：
/// - `set_timer`: `minutes` (1..720), `label` (可选字符串 <=30 字)
/// - `add_reminder`: `text` (非空 <=80 字), `date` (可选 YYYY-MM-DD), `time` (可选 HH:MM),
///   `repeat` (daily|weekdays|weekly), `part` (morning|afternoon|evening)
/// - `cancel_reminder`: `text` (要取消的那件事，或者 `all`)
/// - `add_homework`: `text` (非空 <=60 字), `date` (YYYY-MM-DD), `time` (可选 HH:MM，不写算当天 23:59)
/// - `finish_homework`: `text` (交了的那项作业)
/// - `change_background`: `id` (必须在 [PresetBackgrounds.all] 中，或者是 `room`：回她自己的房间)
/// - `switch_mode`: `mode` in {chat, work, game, watch, study}
/// - `toggle_white_noise`: `track` in {rain, fireplace, ocean, cafe, forest, all}, `enabled` (bool)
class CompanionToolParser {
  CompanionToolParser._();

  static const Set<String> allowedTools = {
    'set_timer',
    'add_reminder',
    'cancel_reminder',
    'add_homework',
    'finish_homework',
    'change_background',
    'switch_mode',
    'toggle_white_noise',
  };

  /// 写给模型看的用法。参数名、可选值必须和下面 [parse] 收的完全一致：
  /// 以前只写了“args:{...}”，模型只能猜，多半干脆不带，嘴上答应了却什么都没做。
  static final String guide = [
    '- 几分钟、几小时后叫我：{"name":"set_timer","args":{"minutes":10,"label":"关火"}}'
        '（minutes 是整数，最多 720；label 是要提醒的事）',
    '- 到某个钟点提醒我：{"name":"add_reminder","args":{"text":"吃药","date":"2026-01-31","time":"21:30"}}'
        '（年月日按“此刻的情况”里的今天换算；time 用 24 小时制；'
        '每天、工作日、每周重复就再加 "repeat":"daily"/"weekdays"/"weekly"）',
    '- 取消提醒：{"name":"cancel_reminder","args":{"text":"吃药"}}（全部取消写 "all"）',
    '- 我说有作业、报告、论文要交，也说了哪天交：{"name":"add_homework","args":'
        '{"text":"高数第五章习题","date":"2026-01-31","time":"23:59"}}'
        '（text 写清哪门课的什么；没说几点就不写 time；没说哪天交就先问我；'
        '截止前会自动提醒，不用再设 add_reminder。我明说几点叫我的，还是用 add_reminder）',
    '- 我说某项作业交了、写完了：{"name":"finish_homework","args":{"text":"高数第五章习题"}}',
    '- 白噪音：{"name":"toggle_white_noise","args":{"track":"rain","enabled":true}}'
        '（rain 雨声 / fireplace 壁炉 / ocean 海浪 / cafe 咖啡馆 / forest 森林 / all 全部；关掉写 false）',
    '- 换背景：{"name":"change_background","args":{"id":"${Rooms.backgroundId}"}}'
        '（${Rooms.backgroundId} 你的房间'
        '${[for (final b in PresetBackgrounds.all) ' / ${b.id} ${b.name}'].join()}）',
    '- 切换陪伴方式：{"name":"switch_mode","args":{"mode":"work"}}'
        '（chat 普通聊天 / work 工作 / game 游戏 / watch 看剧 / study 陪学。'
        'work、game、watch 会看我的屏幕，要我自己点一下弹出来的「开始」，所以让我点一下，别说已经开始了）',
  ].join('\n');

  /// 这句话像不像在让她做上面这些事。只用来决定要不要再核对一遍她有没有真的去做。
  static final _asks = RegExp(r'提醒我|提醒一下我|闹钟|倒计时|番茄钟|计时'
      r'|(分钟|小时|钟头|点|半|刻|会儿)[^，。！？]{0,6}[叫喊]我|[叫喊]我(起床|一声)'
      r'|(不用|别|取消|不要)[^，。！？]{0,6}(提醒|叫我|喊我)'
      r'|(作业|论文|报告|大作业|课设|习题)[^。！？]{0,16}(交|截止|写完|做完|弄完|搞定)'
      r'|(交|截止|写完|做完|弄完|搞定)[^。！？]{0,10}(作业|论文|报告|课设|习题)'
      r'|(雨声|海浪|壁炉|白噪音|咖啡馆|森林)'
      r'|(切|换|开|进|退|关)[^，。！？]{0,6}(模式|陪伴|陪学)|(换|切)[^，。！？]{0,8}背景');

  static bool seemsAsked(String userText) => _asks.hasMatch(userText);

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
        if (mins == null || mins < 1 || mins > 720) return null;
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
        final time = (argsMap['time'] ?? '').toString().trim();
        final repeat = (argsMap['repeat'] ?? '').toString().trim();
        return CompanionToolCall(
          name: name,
          args: {
            'text': safeText,
            if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) 'date': date,
            if (RegExp(r'^\d{1,2}:\d{2}$').hasMatch(time)) 'time': time,
            if (const {'daily', 'weekdays', 'weekly'}.contains(repeat))
              'repeat': repeat,
            if (_allowedParts.contains(part)) 'part': part,
          },
        );

      case 'cancel_reminder':
        final text = (argsMap['text'] ?? '').toString().trim();
        if (text.isEmpty) return null;
        return CompanionToolCall(name: name, args: {'text': text});

      case 'add_homework':
        final text = (argsMap['text'] ?? '').toString().trim();
        final date = (argsMap['date'] ?? '').toString().trim();
        final time = (argsMap['time'] ?? '').toString().trim();
        if (text.isEmpty ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
            DateTime.tryParse(date) == null) {
          return null;
        }
        return CompanionToolCall(name: name, args: {
          'text': text.length > 60 ? text.substring(0, 60) : text,
          'date': date,
          if (RegExp(r'^\d{1,2}:\d{2}$').hasMatch(time)) 'time': time,
        });

      case 'finish_homework':
        final text = (argsMap['text'] ?? '').toString().trim();
        if (text.isEmpty) return null;
        return CompanionToolCall(name: name, args: {'text': text});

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
