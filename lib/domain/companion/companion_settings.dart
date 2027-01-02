import '../../data/storage_service.dart';

/// 桌面陪伴的全部开关。存放在 Hive 的 settings box 里，键名统一以
/// `companion_` 开头，不影响既有设置。
class CompanionSettings {
  const CompanionSettings({
    this.screenSense = false,
    this.proactive = true,
    this.greetOnOpen = true,
    this.dailyMoments = true,
    this.thinkingSound = true,
    this.touchReplies = true,
    this.gameNeedsName = true,
    this.moods = true,
    this.dailyLife = true,
    this.talkativeness = 1,
    this.hideInFullscreen = true,
    this.closeToTray = true,
    this.weatherSound = true,
    this.weatherVolume = defaultWeatherVolume,
    this.petMode = false,
    this.petSeeThrough = true,
    this.petSizeCm = defaultPetSizeCm,
    this.pushToTalkKey = defaultPushToTalkKey,
    this.openMic = false,
    this.headphones = false,
    this.micDevice = '',
    this.memory = true,
    this.paused = false,
    this.blockedApps = defaultBlockedApps,
    this.gameApps = const [],
    this.quietApps = defaultQuietApps,
    this.workShotSeconds = defaultWorkShotSeconds,
    this.gameShotSeconds = defaultGameShotSeconds,
    this.watchShotSeconds = defaultWatchShotSeconds,
    this.proactiveMinSeconds = defaultProactiveMinSeconds,
    this.proactiveMaxSeconds = defaultProactiveMaxSeconds,
    this.directGameVision = true,
    this.workNativeText = true,
    this.gameStateSense = true,
  });

  /// 看屏幕：定时把截图发给视觉模型。涉及上传画面，默认关闭，由用户手动打开。
  final bool screenSense;

  /// 主动搭话
  final bool proactive;

  /// 打开应用时她先打招呼
  final bool greetOnOpen;

  /// 早安、午饭、晚饭、晚安各说一句（一天一次）
  final bool dailyMoments;

  /// 她想得久的时候先“嗯……”一声
  final bool thinkingSound;

  /// 摸头、戳脸时她会回一句话
  final bool touchReplies;

  /// 游戏陪伴时开放麦听到的话要喊她名字（或者接着她刚说的话）才发给她：
  /// 打游戏时你多半也在跟队友语音
  final bool gameNeedsName;

  /// 她有自己的心情和亲密度：被凶了会不高兴一阵、慢慢消气，聊得多了越来越亲近
  final bool moods;

  /// 她有自己的作息：几点在上课、上班、吃饭、睡觉，提到自己的生活时前后对得上
  final bool dailyLife;

  /// 话多程度：0 少、1 适中、2 多
  final int talkativeness;

  /// 全屏应用（游戏、全屏视频）在前台时隐藏窗口，只保留声音
  final bool hideInFullscreen;

  /// 点窗口右上角的叉：true 收进托盘，false 直接退出
  final bool closeToTray;

  /// 窗外什么天气，屋里就有什么声音（雨声、闷雷、鸟叫）
  final bool weatherSound;

  /// 天气声的音量（0～1）
  final double weatherVolume;
  static const double defaultWeatherVolume = .5;

  /// 桌宠小窗：无边框、置顶的小窗口
  final bool petMode;

  /// 桌宠去掉背景，只留她站在桌面上
  final bool petSeeThrough;

  /// 桌宠从头顶到脚底有多高：屏幕上的厘米数
  final double petSizeCm;
  static const double minPetSizeCm = 2,
      maxPetSizeCm = 15,
      defaultPetSizeCm = 6;

  /// 按键说话的 Windows 虚拟键码，0 为关闭
  final int pushToTalkKey;

  /// 开放麦：不用按键，听到说话自动开始识别
  final bool openMic;

  /// 戴着耳机：她说话时也继续听，可以直接打断她
  final bool headphones;

  /// 用哪个麦克风（Windows 的设备编号）；空串是跟着系统默认走
  final String micDevice;

  /// 长期记忆
  final bool memory;

  /// 暂停陪伴：不看屏幕、不主动开口（手动聊天不受影响）
  final bool paused;

  /// 不看的应用（进程名，小写）：既不截图也不记录窗口标题
  final List<String> blockedApps;

  /// 手动标记为游戏的进程：窗口化运行时也按游戏处理
  final List<String> gameApps;

  /// 在前台时保持安静的应用（会议、通话）
  final List<String> quietApps;

  /// 工作陪伴时，隔多少秒截一张图发给识图模型
  final int workShotSeconds;

  /// 游戏陪伴时，隔多少秒截一张图发给识图模型
  final int gameShotSeconds;

  /// 看剧陪伴时，隔多少秒截一张图发给识图模型
  final int watchShotSeconds;

  /// 主动搭话间隔下限（秒）
  final int proactiveMinSeconds;

  /// 主动搭话间隔上限（秒）
  final int proactiveMaxSeconds;

  /// 游戏/看剧极速单跳直看：当语言模型原生支持识图时直接连发最近 2~3 帧，省去二次转述延迟
  final bool directGameVision;

  /// 工作模式原生文本感知：优先用 Windows UI Automation + 离线 OCR + 剪贴板读正文与报错，少传模糊截图
  final bool workNativeText;

  /// 游戏实时状态感知：Apex 专属 HUD 局部解析 + LOL / CS2 / Dota 2 官方只读 GSI
  final bool gameStateSense;

  static const int defaultWorkShotSeconds = 60;
  static const int defaultGameShotSeconds = 20;
  static const int defaultWatchShotSeconds = 20;

  static const int defaultProactiveMinSeconds = 15;
  static const int defaultProactiveMaxSeconds = 30;
  static const int minProactiveSeconds = 10;
  static const int maxProactiveSeconds = 600;
  static const int uiMaxProactiveSeconds = 300;

  static (int, int) clampProactiveRange(int minSec, int maxSec) {
    final low = minSec.clamp(minProactiveSeconds, maxProactiveSeconds);
    final high = maxSec.clamp(low, maxProactiveSeconds);
    return (low, high);
  }

  static (int, int) presetRangeForTalkativeness(int level) => switch (level) {
        0 => (90, 180),
        2 => (15, 30),
        _ => (30, 60),
      };

  /// 截图间隔的可调范围（秒）。识图模型看一张图要 2~5 秒，再短没有意义。
  static const int minShotSeconds = 3;
  static const int maxShotSeconds = 300;

  static int clampShotSeconds(int value) =>
      value.clamp(minShotSeconds, maxShotSeconds);

  /// 左右 Ctrl 都行。左边是各种快捷键的一半，要单独按住一会儿才算（原生那边判断）
  static const int eitherCtrl = 0x11;
  static const int rightCtrl = 0xA3;
  static const int defaultPushToTalkKey = eitherCtrl;

  /// 此刻真正认的键：打游戏时左 Ctrl 多半是下蹲，只认右边的
  static int effectiveTalkKey(int key, {required bool gaming}) =>
      gaming && key == eitherCtrl ? rightCtrl : key;

  static String talkKeyName(int key, {bool gaming = false}) =>
      pushToTalkKeys[effectiveTalkKey(key, gaming: gaming)] ?? '说话键';

  /// 可选的按键说话键
  static const Map<int, String> pushToTalkKeys = {
    0: '关闭',
    eitherCtrl: 'Ctrl（左右都行）',
    0xA3: '右 Ctrl',
    0xA5: '右 Alt',
    0x77: 'F8',
    0x78: 'F9',
    0x79: 'F10',
    0x05: '鼠标侧键 1',
    0x06: '鼠标侧键 2',
    0xC0: '` 键（Esc 下方）',
  };

  static const List<String> defaultBlockedApps = [
    'wechat.exe',
    'weixin.exe',
    'qq.exe',
    'tim.exe',
    'telegram.exe',
    'dingtalk.exe',
    'feishu.exe',
    'lark.exe',
    'keepass.exe',
    'keepassxc.exe',
    '1password.exe',
    'bitwarden.exe',
    'alipay.exe',
  ];

  static const List<String> defaultQuietApps = [
    'wemeetapp.exe',
    'zoom.exe',
    'ms-teams.exe',
    'teams.exe',
    'voovmeeting.exe',
    'tencentmeeting.exe',
  ];

  /// 全屏时按“看视频”处理的应用：隐藏窗口，并且不主动开口打扰。
  static const List<String> videoApps = [
    'chrome.exe',
    'msedge.exe',
    'firefox.exe',
    'brave.exe',
    'opera.exe',
    '360chrome.exe',
    'qqbrowser.exe',
    'vlc.exe',
    'potplayer.exe',
    'potplayermini64.exe',
    'mpv.exe',
    'mpc-hc64.exe',
    'wmplayer.exe',
    'qqlive.exe',
    'iqiyi.exe',
    'youkuclient.exe',
    'bilibili.exe',
    '哔哩哔哩.exe',
    'powerpnt.exe',
  ];

  /// 全屏着也不算在打游戏的应用：写代码、写文档时很多人把窗口铺满整个屏幕。
  static const List<String> workApps = [
    'antigravity.exe',
    'code.exe',
    'cursor.exe',
    'windsurf.exe',
    'trae.exe',
    'devenv.exe',
    'idea64.exe',
    'pycharm64.exe',
    'webstorm64.exe',
    'clion64.exe',
    'studio64.exe',
    'sublime_text.exe',
    'notepad.exe',
    'notepad++.exe',
    'windowsterminal.exe',
    'explorer.exe',
    'applicationframehost.exe',
    'claude.exe',
    'winword.exe',
    'excel.exe',
    'onenote.exe',
    'wps.exe',
    'et.exe',
    'acrobat.exe',
    'obsidian.exe',
    'notion.exe',
    'typora.exe',
    'blender.exe',
    'photoshop.exe',
    'matlab.exe',
  ];

  static const _prefix = 'companion_';

  /// 原来默认只认右 Ctrl。没改过说话键的人换成左右都行，只换这一次，之后选什么就是什么。
  static Future<void> adoptEitherCtrlOnce(StorageService storage) async {
    const done = '${_prefix}either_ctrl_adopted';
    if (storage.getSetting<dynamic>(done) == true) return;
    if (storage.getSetting<dynamic>('${_prefix}ptt_key') == rightCtrl) {
      await storage.setSetting('${_prefix}ptt_key', eitherCtrl);
    }
    await storage.setSetting(done, true);
  }

  static List<String> _list(Object? value, List<String> fallback) =>
      value is List ? value.whereType<String>().toList() : fallback;

  factory CompanionSettings.load(StorageService storage) {
    T read<T>(String key, T fallback) {
      final value = storage.getSetting<dynamic>('$_prefix$key');
      return value is T ? value : fallback;
    }

    final (proactiveMin, proactiveMax) = clampProactiveRange(
      read('proactive_min_seconds', defaultProactiveMinSeconds),
      read('proactive_max_seconds', defaultProactiveMaxSeconds),
    );

    return CompanionSettings(
      screenSense: read('screen_sense', false),
      proactive: read('proactive', true),
      greetOnOpen: read('greet_on_open', true),
      dailyMoments: read('daily_moments', true),
      thinkingSound: read('thinking_sound', true),
      touchReplies: read('touch_replies', true),
      gameNeedsName: read('game_needs_name', true),
      moods: read('moods', true),
      dailyLife: read('daily_life', true),
      talkativeness: read('talkativeness', 1).clamp(0, 2),
      hideInFullscreen: read('hide_in_fullscreen', true),
      closeToTray: read('close_to_tray', true),
      weatherSound: read('weather_sound', true),
      weatherVolume:
          read('weather_volume', defaultWeatherVolume).clamp(0.0, 1.0),
      petMode: read('pet_mode', false),
      petSeeThrough: read('pet_see_through', true),
      petSizeCm: read<num>('pet_size_cm', defaultPetSizeCm)
          .toDouble()
          .clamp(minPetSizeCm, maxPetSizeCm),
      pushToTalkKey: read('ptt_key', defaultPushToTalkKey),
      openMic: read('open_mic', false),
      headphones: read('headphones', false),
      micDevice: read('mic_device', ''),
      memory: read('memory', true),
      // 暂停只在本次运行内有效，重启后恢复陪伴
      paused: false,
      blockedApps: _list(
          storage.getSetting<dynamic>('${_prefix}blocked_apps'),
          defaultBlockedApps),
      gameApps:
          _list(storage.getSetting<dynamic>('${_prefix}game_apps'), const []),
      quietApps: _list(
          storage.getSetting<dynamic>('${_prefix}quiet_apps'),
          defaultQuietApps),
      workShotSeconds:
          clampShotSeconds(read('work_shot_seconds', defaultWorkShotSeconds)),
      gameShotSeconds:
          clampShotSeconds(read('game_shot_seconds', defaultGameShotSeconds)),
      watchShotSeconds:
          clampShotSeconds(read('watch_shot_seconds', defaultWatchShotSeconds)),
      proactiveMinSeconds: proactiveMin,
      proactiveMaxSeconds: proactiveMax,
      directGameVision: read('direct_game_vision', true),
      workNativeText: read('work_native_text', true),
      gameStateSense: read('game_state_sense', true),
    );
  }

  Future<void> save(StorageService storage) async {
    await storage.setSetting('${_prefix}screen_sense', screenSense);
    await storage.setSetting('${_prefix}proactive', proactive);
    await storage.setSetting('${_prefix}greet_on_open', greetOnOpen);
    await storage.setSetting('${_prefix}daily_moments', dailyMoments);
    await storage.setSetting('${_prefix}thinking_sound', thinkingSound);
    await storage.setSetting('${_prefix}touch_replies', touchReplies);
    await storage.setSetting('${_prefix}game_needs_name', gameNeedsName);
    await storage.setSetting('${_prefix}moods', moods);
    await storage.setSetting('${_prefix}daily_life', dailyLife);
    await storage.setSetting('${_prefix}talkativeness', talkativeness);
    await storage.setSetting('${_prefix}hide_in_fullscreen', hideInFullscreen);
    await storage.setSetting('${_prefix}close_to_tray', closeToTray);
    await storage.setSetting('${_prefix}weather_sound', weatherSound);
    await storage.setSetting('${_prefix}weather_volume', weatherVolume);
    await storage.setSetting('${_prefix}pet_mode', petMode);
    await storage.setSetting('${_prefix}pet_see_through', petSeeThrough);
    await storage.setSetting('${_prefix}pet_size_cm', petSizeCm);
    await storage.setSetting('${_prefix}ptt_key', pushToTalkKey);
    await storage.setSetting('${_prefix}open_mic', openMic);
    await storage.setSetting('${_prefix}headphones', headphones);
    await storage.setSetting('${_prefix}mic_device', micDevice);
    await storage.setSetting('${_prefix}memory', memory);
    await storage.setSetting('${_prefix}blocked_apps', blockedApps);
    await storage.setSetting('${_prefix}game_apps', gameApps);
    await storage.setSetting('${_prefix}quiet_apps', quietApps);
    await storage.setSetting('${_prefix}work_shot_seconds', workShotSeconds);
    await storage.setSetting('${_prefix}game_shot_seconds', gameShotSeconds);
    await storage.setSetting('${_prefix}watch_shot_seconds', watchShotSeconds);
    await storage.setSetting(
        '${_prefix}proactive_min_seconds', proactiveMinSeconds);
    await storage.setSetting(
        '${_prefix}proactive_max_seconds', proactiveMaxSeconds);
    await storage.setSetting(
        '${_prefix}direct_game_vision', directGameVision);
    await storage.setSetting('${_prefix}work_native_text', workNativeText);
    await storage.setSetting('${_prefix}game_state_sense', gameStateSense);
  }

  CompanionSettings copyWith({
    bool? screenSense,
    bool? proactive,
    bool? greetOnOpen,
    bool? dailyMoments,
    bool? thinkingSound,
    bool? touchReplies,
    bool? gameNeedsName,
    bool? moods,
    bool? dailyLife,
    int? talkativeness,
    bool? hideInFullscreen,
    bool? closeToTray,
    bool? weatherSound,
    double? weatherVolume,
    bool? petMode,
    bool? petSeeThrough,
    double? petSizeCm,
    int? pushToTalkKey,
    bool? openMic,
    bool? headphones,
    String? micDevice,
    bool? memory,
    bool? paused,
    List<String>? blockedApps,
    List<String>? gameApps,
    List<String>? quietApps,
    int? workShotSeconds,
    int? gameShotSeconds,
    int? watchShotSeconds,
    int? proactiveMinSeconds,
    int? proactiveMaxSeconds,
    bool? directGameVision,
    bool? workNativeText,
    bool? gameStateSense,
  }) {
    final (nextMin, nextMax) = clampProactiveRange(
      proactiveMinSeconds ?? this.proactiveMinSeconds,
      proactiveMaxSeconds ?? this.proactiveMaxSeconds,
    );
    return CompanionSettings(
      screenSense: screenSense ?? this.screenSense,
      proactive: proactive ?? this.proactive,
      greetOnOpen: greetOnOpen ?? this.greetOnOpen,
      dailyMoments: dailyMoments ?? this.dailyMoments,
      thinkingSound: thinkingSound ?? this.thinkingSound,
      touchReplies: touchReplies ?? this.touchReplies,
      gameNeedsName: gameNeedsName ?? this.gameNeedsName,
      moods: moods ?? this.moods,
      dailyLife: dailyLife ?? this.dailyLife,
      talkativeness: talkativeness ?? this.talkativeness,
      hideInFullscreen: hideInFullscreen ?? this.hideInFullscreen,
      closeToTray: closeToTray ?? this.closeToTray,
      weatherSound: weatherSound ?? this.weatherSound,
      weatherVolume: (weatherVolume ?? this.weatherVolume).clamp(0.0, 1.0),
      petMode: petMode ?? this.petMode,
      petSeeThrough: petSeeThrough ?? this.petSeeThrough,
      petSizeCm: petSizeCm ?? this.petSizeCm,
      pushToTalkKey: pushToTalkKey ?? this.pushToTalkKey,
      openMic: openMic ?? this.openMic,
      headphones: headphones ?? this.headphones,
      micDevice: micDevice ?? this.micDevice,
      memory: memory ?? this.memory,
      paused: paused ?? this.paused,
      blockedApps: blockedApps ?? this.blockedApps,
      gameApps: gameApps ?? this.gameApps,
      quietApps: quietApps ?? this.quietApps,
      workShotSeconds:
          clampShotSeconds(workShotSeconds ?? this.workShotSeconds),
      gameShotSeconds:
          clampShotSeconds(gameShotSeconds ?? this.gameShotSeconds),
      watchShotSeconds:
          clampShotSeconds(watchShotSeconds ?? this.watchShotSeconds),
      proactiveMinSeconds: nextMin,
      proactiveMaxSeconds: nextMax,
      directGameVision: directGameVision ?? this.directGameVision,
      workNativeText: workNativeText ?? this.workNativeText,
      gameStateSense: gameStateSense ?? this.gameStateSense,
    );
  }

  /// 把用户输入的“a.exe, b.exe”整理成小写进程名列表。
  static List<String> parseApps(String text) {
    final result = <String>[];
    for (final part in text.split(RegExp(r'[,，;；\s]+'))) {
      var name = part.trim().toLowerCase();
      if (name.isEmpty) continue;
      if (!name.endsWith('.exe')) name = '$name.exe';
      if (!result.contains(name)) result.add(name);
    }
    return result;
  }
}
