
import 'package:flutter/foundation.dart';

import '../../data/desktop_bridge.dart';
import 'companion_settings.dart';
import 'game_profile.dart';
import 'screen_journal.dart';

/// 她眼里你此刻的状态。
enum ScreenMode {
  /// 普通使用电脑
  normal,

  /// 在打游戏（全屏应用，或用户标记的游戏进程）
  gaming,

  /// 全屏看视频 / 放映
  watching,

  /// 在开会或通话
  quiet,

  /// 人不在电脑前
  away,
}

class ScreenSnapshot {
  const ScreenSnapshot({
    required this.time,
    required this.foreground,
    required this.idleSeconds,
    required this.mode,
    required this.blocked,
  });

  final DateTime time;
  final ForegroundInfo foreground;
  final int idleSeconds;
  final ScreenMode mode;

  /// 前台是“不看的应用”
  final bool blocked;

  /// 需要把窗口藏起来的状态
  bool get immersive =>
      mode == ScreenMode.gaming || mode == ScreenMode.watching;
}

/// 用一张截图换一句话描述；返回 null 表示这次没看成。
typedef ScreenDescriber = Future<String?> Function(Uint8List jpeg, String hint);

/// 屏幕感知：每次 [tick] 读取前台窗口与空闲时间（本地、零成本），
/// 并按节奏把截图交给视觉模型写一句“屏幕日志”。
class ScreenSense {
  ScreenSense({
    required this.bridge,
    required this.journal,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DesktopBridge bridge;
  final ScreenJournal journal;
  final DateTime Function() _clock;

  /// 人离开多久算“不在”
  static const awayAfterSeconds = 300;

  ScreenSnapshot? last;
  DateTime? lastSwitchAt;
  DateTime? _lastNoteAt;
  String? _lastNoteApp;
  Uint8List? _lastThumb;
  bool _describing = false;

  /// 本地内存 3 帧因果环形缓冲（不上传云端，零 API 费用）。
  final List<({DateTime time, String process, Uint8List jpeg, Uint8List thumb})>
      _recentFrames = [];
  DateTime? _lastBufferedAt;

  /// 环形缓冲参数：最多存 3 帧、间隔 >= 2 秒、超过 12 秒淘汰。
  static const int maxBufferedFrames = 3;
  static const Duration bufferSampleGap = Duration(seconds: 2);
  static const Duration bufferMaxAge = Duration(seconds: 12);

  /// 判断当前属于哪种状态。纯函数，便于测试。
  ///
  /// [assumeGaming]：用户开了“游戏陪伴”，前台只要不是她自己的窗口、
  /// 也不是会议软件，就都按在打游戏处理（窗口化的游戏也算）。
  static ScreenMode classify(
      ForegroundInfo foreground, int idleSeconds, CompanionSettings settings,
      {bool assumeGaming = false}) {
    final process = foreground.process;
    if (!foreground.isSelf) {
      if (settings.quietApps.contains(process)) return ScreenMode.quiet;
      if (assumeGaming) return ScreenMode.gaming;
      if (settings.gameApps.contains(process)) return ScreenMode.gaming;
      if (foreground.fullscreen &&
          !CompanionSettings.workApps.contains(process)) {
        return CompanionSettings.videoApps.contains(process)
            ? ScreenMode.watching
            : ScreenMode.gaming;
      }
    }
    // 手柄操作不会刷新键鼠空闲时间，所以只在非游戏状态下才判断“人不在”。
    return idleSeconds >= awayAfterSeconds ? ScreenMode.away : ScreenMode.normal;
  }

  /// 两张 16x16 灰度缩略图的平均亮度差（0~255）。
  static double thumbDifference(Uint8List a, Uint8List b) {
    if (a.isEmpty || a.length != b.length) return 255;
    var total = 0;
    for (var i = 0; i < a.length; i++) {
      total += (a[i] - b[i]).abs();
    }
    return total / a.length;
  }

  static Duration _noteInterval(ScreenMode mode) => switch (mode) {
        ScreenMode.gaming => const Duration(seconds: 75),
        ScreenMode.watching => const Duration(seconds: 180),
        _ => const Duration(seconds: 120),
      };

  /// 忘掉上一次看屏幕的时间和画面，下一次 [tick] 立刻重新看（进入陪伴模式时用）。
  void resetNotes() {
    _lastNoteAt = null;
    _lastNoteApp = null;
    _lastThumb = null;
    lastSwitchAt = null;
    _recentFrames.clear();
    _lastBufferedAt = null;
    _speechFrame = null;
  }

  /// 在本地静默采集一帧低耗画面存入环形缓冲，用于后续多帧连看理解动作因果。
  Future<void> sampleFrameForBuffer(
    CompanionSettings settings, {
    int maxWidth = 960,
    int quality = 62,
  }) async {
    if (!_mayLook(settings)) return;
    final snapshot = last!;
    if (snapshot.foreground.isSelf || snapshot.foreground.process.isEmpty) {
      return;
    }
    final now = _clock();
    if (_lastBufferedAt != null &&
        now.difference(_lastBufferedAt!) < bufferSampleGap) {
      return;
    }
    _lastBufferedAt = now;
    try {
      final shot =
          await bridge.captureScreen(maxWidth: maxWidth, quality: quality);
      if (shot == null || shot.jpeg.isEmpty) return;
      _pushBufferedFrame(now, snapshot.foreground.process, shot);
    } catch (error) {
      debugPrint('[ScreenSense] buffer frame failed: $error');
    }
  }

  void _pushBufferedFrame(DateTime now, String process, ScreenShot shot) {
    _recentFrames.removeWhere((f) => now.difference(f.time) > bufferMaxAge);
    if (_recentFrames.isNotEmpty) {
      final prev = _recentFrames.last;
      if (prev.process == process &&
          thumbDifference(prev.thumb, shot.thumb) < 4) {
        return;
      }
      if (prev.process != process) {
        _recentFrames.clear();
      }
    }
    _recentFrames.add((
      time: now,
      process: process,
      jpeg: shot.jpeg,
      thumb: shot.thumb,
    ));
    while (_recentFrames.length > maxBufferedFrames) {
      _recentFrames.removeAt(0);
    }
  }

  /// 当前环形缓冲里的帧数（主要用于测试与状态诊断）。
  int get bufferedFrameCount => _recentFrames.length;

  /// 读取一次前台状态并更新日志。[describe] 为 null 时只做本地感知。
  ///
  /// [track] 为 false 时连窗口标题都不记（普通聊天模式）：只在本机判断
  /// 是不是全屏、人在不在，用来决定窗口要不要藏起来。
  /// [noteInterval] 指定画面没变化时隔多久再看一次；不给则按状态取默认值。
  Future<ScreenSnapshot> tick(CompanionSettings settings,
      {ScreenDescriber? describe,
      bool track = true,
      bool assumeGaming = false,
      Duration? noteInterval}) async {
    final now = _clock();
    final foreground = await bridge.foregroundInfo();
    final idle = await bridge.idleSeconds();
    final mode =
        classify(foreground, idle, settings, assumeGaming: assumeGaming);
    final blocked = settings.blockedApps.contains(foreground.process);
    final snapshot = ScreenSnapshot(
      time: now,
      foreground: foreground,
      idleSeconds: idle,
      mode: mode,
      blocked: blocked,
    );
    last = snapshot;

    if (!track ||
        settings.paused ||
        foreground.isSelf ||
        foreground.process.isEmpty) {
      return snapshot;
    }
    final switched = journal.recordForeground(
        now, foreground.process, foreground.title,
        private: blocked);
    if (switched) lastSwitchAt = now;

    if (settings.screenSense &&
        describe != null &&
        !blocked &&
        mode != ScreenMode.away &&
        mode != ScreenMode.quiet &&
        _noteDue(now, snapshot, noteInterval)) {
      // 不等待：看图要一两秒，不能卡住下一次 tick
      _describe(now, snapshot, describe);
    }
    return snapshot;
  }

  bool _noteDue(DateTime now, ScreenSnapshot snapshot, Duration? interval) {
    if (_describing) return false;
    final lastNote = _lastNoteAt;
    if (lastNote == null) return true;
    final since = now.difference(lastNote);
    final switchedApp = _lastNoteApp != snapshot.foreground.process;
    final settled = lastSwitchAt == null ||
        now.difference(lastSwitchAt!) >= const Duration(seconds: 8);
    final wait = interval ?? _noteInterval(snapshot.mode);
    // 换了应用就提前看一眼；间隔本来就设得比 20 秒短时，按设的间隔来
    const afterSwitch = Duration(seconds: 20);
    if (switchedApp &&
        settled &&
        since >= (wait < afterSwitch ? wait : afterSwitch)) {
      return true;
    }
    return since >= wait;
  }

  /// 立刻看一眼屏幕并记进日志：你问到屏幕上的东西、或她准备开口之前用。
  ///
  /// 最近 [maxAge] 内刚看过就不重复看；最多等 [timeout]，超时就先用旧记录。
  /// 不允许看的时候（没开陪伴、暂停、不看的应用、开会）什么都不做。
  Future<void> lookNow(CompanionSettings settings, ScreenDescriber describe,
      {Duration maxAge = const Duration(seconds: 8),
      Duration timeout = const Duration(seconds: 6)}) async {
    final snapshot = last;
    if (!settings.screenSense ||
        settings.paused ||
        snapshot == null ||
        snapshot.blocked ||
        snapshot.mode == ScreenMode.quiet ||
        _describing) {
      return;
    }
    final lastNote = _lastNoteAt;
    if (lastNote != null && _clock().difference(lastNote) < maxAge) return;
    // 前台是她自己的窗口（你正在跟她打字）时，沿用上一次记下的应用
    final self =
        snapshot.foreground.isSelf || snapshot.foreground.process.isEmpty;
    final process = self ? (_lastNoteApp ?? '') : snapshot.foreground.process;
    final title = self ? '' : snapshot.foreground.title;
    _describing = true;
    try {
      await () async {
        final shot = await bridge.captureScreen();
        if (shot == null) return;
        final hint = process.isEmpty
            ? ''
            : '${ScreenJournal.friendlyName(process)}'
                '${title.isEmpty ? '' : ' · $title'}';
        final note = await describe(shot.jpeg, hint);
        final seenAt = _clock();
        _lastNoteAt = seenAt;
        _lastThumb = shot.thumb;
        if (!self) _lastNoteApp = process;
        if (note != null && note.trim().isNotEmpty) {
          journal.recordNote(
              seenAt, process.isEmpty ? '屏幕' : process, title, note);
        }
      }()
          .timeout(timeout);
    } catch (error) {
      debugPrint('[ScreenSense] look now failed: $error');
    } finally {
      _describing = false;
    }
  }

  Future<void> _describe(
      DateTime now, ScreenSnapshot snapshot, ScreenDescriber describe) async {
    _describing = true;
    try {
      final shot = await bridge.captureScreen();
      if (shot == null) return;
      final process = snapshot.foreground.process;
      final previous = _lastThumb;
      // 画面基本没变就不花钱再看一次
      if (previous != null &&
          _lastNoteApp == process &&
          thumbDifference(previous, shot.thumb) < 5) {
        _lastNoteAt = now;
        return;
      }
      final hint =
          '${ScreenJournal.friendlyName(process)} · ${snapshot.foreground.title}';
      final note = await describe(shot.jpeg, hint);
      _lastNoteAt = now;
      _lastNoteApp = process;
      _lastThumb = shot.thumb;
      if (note != null && note.trim().isNotEmpty) {
        journal.recordNote(now, process, snapshot.foreground.title, note);
      }
    } catch (error) {
      debugPrint('[ScreenSense] describe failed: $error');
      _lastNoteAt = now;
    } finally {
      _describing = false;
    }
  }

  /// 问到屏幕细节时的截图：原分辨率（最宽 3840），总像素不超过模型会看的上限。
  static const fineMaxWidth = 3840;
  static const fineQuality = 85;

  bool _mayLook(CompanionSettings settings) {
    final snapshot = last;
    return settings.screenSense &&
        !settings.paused &&
        snapshot != null &&
        !snapshot.blocked &&
        snapshot.mode != ScreenMode.quiet;
  }

  Future<ScreenShot?> _capture({required bool fine, int? maxPixels}) => fine
      ? bridge.captureScreen(
          maxWidth: fineMaxWidth, quality: fineQuality, maxPixels: maxPixels)
      : bridge.captureScreen();

  /// 聊天或主动开口时取一张当前截图；不允许看的时候返回 null。
  /// [fine] 为 true 时截高清图（你问到屏幕上的具体东西时用）。
  Future<Uint8List?> captureForChat(CompanionSettings settings,
      {bool fine = false, int? maxPixels}) async {
    if (!_mayLook(settings)) return null;
    final shot = await _capture(fine: fine, maxPixels: maxPixels);
    return shot?.jpeg;
  }

  /// 聊天或主动开口时取“前序缓冲帧 + 此刻最新帧”（按时间从早到晚，最多 [maxFrames] 帧），
  /// 让多模态模型一眼看出动作因果；若无有效缓冲帧，则退化为单帧列表。
  Future<List<Uint8List>> captureSequenceForChat(
    CompanionSettings settings, {
    bool fine = false,
    int? maxPixels,
    int maxFrames = 3,
  }) async {
    if (!_mayLook(settings)) return const [];
    final shot = await _capture(fine: fine, maxPixels: maxPixels);
    if (shot == null || shot.jpeg.isEmpty) return const [];
    final now = _clock();
    final snapshot = last!;
    final process =
        snapshot.foreground.isSelf ? (_lastNoteApp ?? '') : snapshot.foreground.process;
    _recentFrames.removeWhere((f) => now.difference(f.time) > bufferMaxAge);
    final prior = <Uint8List>[];
    final keepPrior = (maxFrames - 1).clamp(0, maxBufferedFrames);
    if (keepPrior > 0) {
      final matching = _recentFrames.where((f) =>
          (process.isEmpty || f.process == process) &&
          thumbDifference(f.thumb, shot.thumb) >= 4).toList();
      final tail = matching.length > keepPrior
          ? matching.sublist(matching.length - keepPrior)
          : matching;
      prior.addAll(tail.map((f) => f.jpeg));
    }
    if (process.isNotEmpty) {
      _pushBufferedFrame(now, process, shot);
    }
    return [...prior, shot.jpeg];
  }

  /// 你开口那一刻的游戏画面：说完话往往已经过了两三秒，你说的多半是那时候的事。
  ({DateTime time, String process, Uint8List jpeg})? _speechFrame;

  /// 你一开口就调用（游戏、看剧陪伴）。
  Future<void> captureSpeechMoment(CompanionSettings settings) async {
    if (!_mayLook(settings)) return;
    final process = last!.foreground.process;
    try {
      final shot = await bridge.captureScreen(maxWidth: 960, quality: 68);
      if (shot != null && shot.jpeg.isNotEmpty) {
        _speechFrame = (time: _clock(), process: process, jpeg: shot.jpeg);
      }
    } catch (error) {
      debugPrint('[ScreenSense] speech frame failed: $error');
    }
  }

  /// 给她看的一组游戏画面：你开口那一刻的（有的话）、此刻的整张、此刻的小字放大图。
  /// [note] 说明每张是什么，和图一起发给模型。不允许看、没截到时返回 null。
  Future<({List<Uint8List> images, Uint8List current, String note})?>
      captureGameView(
      CompanionSettings settings, GameProfile profile,
      {bool keepSpeechFrame = false}) async {
    if (!_mayLook(settings)) return null;
    final snapshot = last!;
    final shot = profile.crops.isEmpty
        ? await bridge.captureScreen(maxWidth: 1600, quality: 80)
        : await bridge.captureGame(crops: profile.crops);
    if (shot == null || shot.jpeg.isEmpty) return null;
    final now = _clock();
    final process = snapshot.foreground.isSelf
        ? (_lastNoteApp ?? '')
        : snapshot.foreground.process;
    if (process.isNotEmpty) _pushBufferedFrame(now, process, shot);

    final images = <Uint8List>[];
    final notes = <String>[];
    final spoke = _speechFrame;
    if (!keepSpeechFrame) _speechFrame = null;
    if (spoke != null &&
        now.difference(spoke.time) <= bufferMaxAge &&
        (process.isEmpty || spoke.process == process)) {
      images.add(spoke.jpeg);
      final ago = now.difference(spoke.time).inSeconds;
      notes.add('我开口时的画面${ago > 0 ? '（$ago 秒前）' : ''}');
    }
    images.add(shot.jpeg);
    notes.add('此刻的画面');
    if (shot.detail case final detail?) {
      images.add(detail);
      notes.add('此刻画面里小字的放大图，从上到下是'
          '${[for (final r in profile.regions) r.label].join('；')}');
    }
    return (
      images: images,
      current: shot.jpeg,
      note: [
        for (var i = 0; i < notes.length; i++)
          images.length == 1 ? '附图是${notes[i]}' : '第 ${i + 1} 张：${notes[i]}'
      ].join('。')
    );
  }

  /// 你问到屏幕上的具体东西、而语言模型自己看不到截图时用：截一张高清图，
  /// 交给 [ask] 带着你的话去看，返回它的回答（只用于这一轮，不截短）；
  /// 同时把回答记进屏幕日志。不允许看、截图失败或超时时返回 null。
  Future<String?> lookCloser(CompanionSettings settings, ScreenDescriber ask,
      {int? maxPixels, Duration timeout = const Duration(seconds: 12)}) async {
    if (!_mayLook(settings)) return null;
    final snapshot = last!;
    final self =
        snapshot.foreground.isSelf || snapshot.foreground.process.isEmpty;
    final process = self ? (_lastNoteApp ?? '') : snapshot.foreground.process;
    final title = self ? '' : snapshot.foreground.title;
    try {
      return await () async {
        final shot = await _capture(fine: true, maxPixels: maxPixels);
        if (shot == null) return null;
        final hint = process.isEmpty
            ? ''
            : '${ScreenJournal.friendlyName(process)}'
                '${title.isEmpty ? '' : ' · $title'}';
        final answer = (await ask(shot.jpeg, hint))?.trim();
        final seenAt = _clock();
        _lastNoteAt = seenAt;
        _lastThumb = shot.thumb;
        if (!self) _lastNoteApp = process;
        if (answer == null || answer.isEmpty) return null;
        journal.recordNote(
            seenAt, process.isEmpty ? '屏幕' : process, title, answer);
        return answer;
      }()
          .timeout(timeout);
    } catch (error) {
      debugPrint('[ScreenSense] look closer failed: $error');
      return null;
    }
  }
}
