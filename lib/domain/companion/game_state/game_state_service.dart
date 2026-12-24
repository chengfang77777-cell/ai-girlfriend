import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/desktop_bridge.dart';
import '../companion_settings.dart';
import '../screen_sense.dart';
import 'apex_hud_tracker.dart';
import 'game_state_models.dart';
import 'official_gsi_adapters.dart';

/// 统一游戏实时状态感知调度器：
/// - Apex Legends (`r5apex.exe` / `r5apex_dx12.exe`)：100% EAC 安全外置 DXGI HUD 像素 + 本地 en-US OCR
/// - LOL (`league of legends.exe`)：官方只读本地 `127.0.0.1:2999/liveclientdata/allgamedata`
/// - CS2 / Dota 2：官方只读本地回环 HTTP GSI 监听
class GameStateService {
  GameStateService({
    required this.bridge,
    DateTime Function()? clock,
    Future<Map<String, dynamic>?> Function()? lolFetcher,
    void Function(GameLiveEvent event)? onPushEvent,
  })  : _clock = clock ?? DateTime.now,
        _apex = ApexHudTracker(clock: clock),
        _lol = LolLiveClientAdapter(fetcher: lolFetcher, clock: clock),
        _valve = ValveGsiServer(clock: clock, onEvent: onPushEvent);

  final DesktopBridge bridge;
  final DateTime Function() _clock;
  final ApexHudTracker _apex;
  final LolLiveClientAdapter _lol;
  final ValveGsiServer _valve;

  GameLiveState? _current;
  GameLiveState? get current => _current;

  DateTime? _lastApexOcrAt;
  bool _polling = false;

  /// 战况有变化时，隔多久再认一遍
  static const Duration recheckDelay = Duration(milliseconds: 250);

  /// 状态最大有效时长：超出后视为已退局或过时，不注入提示词。
  static const Duration stateTtl = Duration(seconds: 25);

  /// 供设置页展示的一行实时状态预览。
  String get previewLabel {
    final s = _current;
    if (s == null || _clock().difference(s.updatedAt) > stateTtl) {
      return '待机中（开着游戏陪伴进游戏后会显示在这里）';
    }
    return s.toPreviewLine();
  }

  /// 当前是否命中任何支持实时状态感知的游戏进程。
  static bool isSupportedGameProcess(String process) =>
      ApexHudTracker.matchesProcess(process) ||
      LolLiveClientAdapter.matchesProcess(process) ||
      ValveGsiServer.matchesProcess(process);

  Future<void> ensureValveServerIfNeeded(bool enabled) async {
    if (enabled) {
      await _valve.start();
    } else {
      await _valve.stop();
    }
  }

  /// 轮询当前前台游戏的实时结构化状态，返回最新产生的高信号事件。
  Future<List<GameLiveEvent>> poll(
    ScreenSnapshot? snapshot,
    CompanionSettings settings,
  ) async {
    if (!settings.gameStateSense ||
        settings.paused ||
        snapshot == null ||
        snapshot.blocked ||
        _polling) {
      return const [];
    }
    final process = snapshot.foreground.process.toLowerCase();
    if (process.isEmpty || snapshot.foreground.isSelf) {
      return const [];
    }
    _polling = true;
    try {
      if (ApexHudTracker.matchesProcess(process)) {
        final now = _clock();
        final shouldOcr = _lastApexOcrAt == null ||
            now.difference(_lastApexOcrAt!) >= const Duration(seconds: 2);
        final hud = await bridge.captureApexHud(
          runTopRightOcr: shouldOcr,
          runCenterOcr: shouldOcr,
        );
        if (hud == null) return const [];
        if (shouldOcr) _lastApexOcrAt = now;
        if (_apex.suspects(hud)) {
          // 画面上的数字是认出来的：有变化时隔一小会儿再认一遍，两次一样才算数
          await Future<void>.delayed(recheckDelay);
          final again = await bridge.captureApexHud(
              runTopRightOcr: shouldOcr,
              runCenterOcr: shouldOcr,
              forceOcr: shouldOcr);
          if (again == null || !ApexHudTracker.agrees(hud, again)) {
            return const [];
          }
        }
        final res = _apex.ingest(hud);
        if (res.state != null) _current = res.state;
        return res.events;
      }

      if (LolLiveClientAdapter.matchesProcess(process)) {
        final res = await _lol.poll();
        if (res.state != null) _current = res.state;
        return res.events;
      }

      if (ValveGsiServer.matchesProcess(process)) {
        if (!_valve.running) unawaited(_valve.start());
        final s = _valve.state;
        if (s != null) _current = s;
        return const [];
      }

      return const [];
    } catch (error) {
      debugPrint('[GameStateService] poll failed: $error');
      return const [];
    } finally {
      _polling = false;
    }
  }

  /// 你此刻是不是正在交火（只有能读到战况的游戏才知道）。
  bool fighting(DateTime now) {
    final s = _current;
    return s != null && s.fighting && now.difference(s.updatedAt) <= stateTtl;
  }

  /// 渲染成给语言模型的实时结构化战况区块（过期返回空字符串）。
  String renderSituation(DateTime now) {
    final s = _current;
    if (s == null || now.difference(s.updatedAt) > stateTtl) return '';
    return s.renderForPrompt(now);
  }

  void reset() {
    _current = null;
    _lastApexOcrAt = null;
    _apex.reset();
    _lol.reset();
  }

  Future<void> dispose() async {
    await _valve.stop();
  }
}
