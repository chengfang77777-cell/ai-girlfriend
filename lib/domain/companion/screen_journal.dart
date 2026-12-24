/// 屏幕日志的一条记录：某个时刻用户在哪个应用里做什么。
class JournalEntry {
  JournalEntry({
    required this.time,
    required this.app,
    this.title = '',
    this.note,
    this.private = false,
  });

  DateTime time;

  /// 进程名（小写，带 .exe）
  final String app;

  /// 窗口标题；[private] 为 true 时为空
  String title;

  /// 视觉模型对画面的一句话描述
  String? note;

  /// 属于“不看的应用”：只记应用名，不记标题和画面
  final bool private;
}

/// 屏幕日志：让她“知道你最近在干嘛”，而不必每句话都重新看一次屏幕。
/// 只保存在内存里，应用退出即清空。
class ScreenJournal {
  ScreenJournal({this.maxEntries = 60});

  final int maxEntries;
  final List<JournalEntry> _entries = [];

  List<JournalEntry> get entries => List.unmodifiable(_entries);
  JournalEntry? get latest => _entries.isEmpty ? null : _entries.last;

  static const Map<String, String> _friendlyNames = {
    'code.exe': 'VS Code',
    'cursor.exe': 'Cursor',
    'devenv.exe': 'Visual Studio',
    'idea64.exe': 'IntelliJ IDEA',
    'pycharm64.exe': 'PyCharm',
    'studio64.exe': 'Android Studio',
    'chrome.exe': 'Chrome 浏览器',
    'msedge.exe': 'Edge 浏览器',
    'firefox.exe': 'Firefox 浏览器',
    'explorer.exe': '资源管理器',
    'windowsterminal.exe': '终端',
    'powershell.exe': 'PowerShell',
    'cmd.exe': '命令行',
    'winword.exe': 'Word',
    'excel.exe': 'Excel',
    'powerpnt.exe': 'PowerPoint',
    'wps.exe': 'WPS',
    'notepad.exe': '记事本',
    'obsidian.exe': 'Obsidian',
    'wechat.exe': '微信',
    'weixin.exe': '微信',
    'qq.exe': 'QQ',
    'tim.exe': 'TIM',
    'dingtalk.exe': '钉钉',
    'feishu.exe': '飞书',
    'lark.exe': '飞书',
    'telegram.exe': 'Telegram',
    'steam.exe': 'Steam',
    'steamwebhelper.exe': 'Steam',
    'r5apex.exe': 'Apex Legends',
    'r5apex_dx12.exe': 'Apex Legends',
    'league of legends.exe': '英雄联盟',
    'cs2.exe': 'CS2',
    'dota2.exe': 'Dota 2',
    'blender.exe': 'Blender',
    'photoshop.exe': 'Photoshop',
    'cloudmusic.exe': '网易云音乐',
    'qqmusic.exe': 'QQ 音乐',
    'bilibili.exe': '哔哩哔哩',
    'wemeetapp.exe': '腾讯会议',
    'zoom.exe': 'Zoom',
    'claude.exe': 'Claude',
  };

  /// 把进程名换成更像人话的应用名。
  static String friendlyName(String process) {
    final key = process.toLowerCase();
    final known = _friendlyNames[key];
    if (known != null) return known;
    if (key.isEmpty) return '桌面';
    return key.endsWith('.exe') ? key.substring(0, key.length - 4) : key;
  }

  static String _clip(String text, int max) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= max ? clean : '${clean.substring(0, max)}…';
  }

  /// 记录前台应用。切到另一个应用时新增一条，同一应用内只更新标题。
  /// 返回 true 表示发生了应用切换。
  bool recordForeground(DateTime now, String app, String title,
      {bool private = false}) {
    final last = latest;
    final cleanTitle = private ? '' : _clip(title, 60);
    if (last != null && last.app == app) {
      if (!private && cleanTitle.isNotEmpty) last.title = cleanTitle;
      return false;
    }
    _add(JournalEntry(
        time: now, app: app, title: cleanTitle, private: private));
    return true;
  }

  /// 给当前应用补上一句画面描述；同一应用已有描述时追加为新的一条。
  void recordNote(DateTime now, String app, String title, String note) {
    // 你问到屏幕时她会看得更细一些（两三句话），所以给得比一句话记录宽
    final cleanNote = _clip(note, 160);
    if (cleanNote.isEmpty) return;
    final last = latest;
    if (last != null && last.app == app && last.note == null) {
      last.time = now;
      last.note = cleanNote;
      return;
    }
    if (last != null && last.app == app && last.note == cleanNote) return;
    _add(JournalEntry(
        time: now, app: app, title: _clip(title, 60), note: cleanNote));
  }

  void _add(JournalEntry entry) {
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
  }

  void clear() => _entries.clear();

  static String _clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  static String describe(JournalEntry entry) {
    final name = friendlyName(entry.app);
    if (entry.private) return '$name（这个应用的内容你不看）';
    final buffer = StringBuffer(name);
    if (entry.title.isNotEmpty) buffer.write(' · ${entry.title}');
    if (entry.note != null) buffer.write('：${entry.note}');
    return buffer.toString();
  }

  static String _ageText(DateTime now, DateTime time) {
    final sec = now.difference(time).inSeconds;
    if (sec <= 5) return '刚刚';
    if (sec < 60) return '$sec秒前';
    final min = sec ~/ 60;
    return '$min分钟前';
  }

  /// 渲染成提示词里的几行文字，只取最近 [window] 内的最多 [max] 条。
  ///
  /// [showAge] 为 true 时附加相对时间（如 `刚刚` / `18秒前`），避免把旧画面当此刻；
  /// [latestAppOnly] 为 true 时仅保留当前最新前台应用段的记录，防止切应用串台。
  String render(
    DateTime now, {
    Duration window = const Duration(minutes: 30),
    int max = 8,
    bool showAge = false,
    bool latestAppOnly = false,
  }) {
    var recent = _entries
        .where((entry) => now.difference(entry.time) <= window)
        .toList();
    if (recent.isEmpty) return '';
    if (latestAppOnly) {
      final latestApp = recent.last.app;
      recent = recent.where((entry) => entry.app == latestApp).toList();
      if (recent.isEmpty) return '';
    }
    final shown =
        recent.length > max ? recent.sublist(recent.length - max) : recent;
    return shown.map((entry) {
      final stamp = showAge
          ? '${_clock(entry.time)}（${_ageText(now, entry.time)}）'
          : _clock(entry.time);
      return '- $stamp ${describe(entry)}';
    }).join('\n');
  }

  /// 给记忆整理用的当天概览：每个应用一条，带最近一次的画面描述。
  String digest(DateTime now, {int max = 10}) {
    final byApp = <String, JournalEntry>{};
    for (final entry in _entries) {
      if (entry.private) continue;
      if (entry.time.day != now.day) continue;
      final previous = byApp[entry.app];
      if (previous == null || entry.note != null) byApp[entry.app] = entry;
    }
    return byApp.values
        .take(max)
        .map((entry) => '- ${describe(entry)}')
        .join('\n');
  }
}
