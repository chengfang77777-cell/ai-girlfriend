import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 抽象单条白噪音音轨播放器，方便单元测试注入桩实现。
abstract class AmbientTrackPlayer {
  Future<void> playLoopAsset(String assetPath, double volume);
  Future<void> setVolume(double volume);
  Future<void> stop();
  Future<void> dispose();
}

class _AudioPlayersTrackPlayer implements AmbientTrackPlayer {
  AudioPlayer? _player;
  bool _disposed = false;

  AudioPlayer _ensurePlayer() => _player ??= AudioPlayer();

  @override
  Future<void> playLoopAsset(String assetPath, double volume) async {
    if (_disposed) return;
    final player = _ensurePlayer();
    await player.setReleaseMode(ReleaseMode.loop);
    if (_disposed) return;
    await player.play(
      AssetSource(assetPath),
      volume: volume.clamp(0.0, 1.0),
    );
  }

  @override
  Future<void> setVolume(double volume) async {
    final player = _player;
    if (_disposed || player == null) return;
    await player.setVolume(volume.clamp(0.0, 1.0));
  }

  @override
  Future<void> stop() async {
    final player = _player;
    if (_disposed || player == null) return;
    await player.stop();
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final player = _player;
    _player = null;
    if (player == null) return;
    try {
      await player.stop();
    } on MissingPluginException {
      // Widget/unit tests without native audio plugin.
    } catch (_) {}
    try {
      await player.dispose();
    } on MissingPluginException {
      // Widget/unit tests without native audio plugin.
    } catch (_) {}
  }
}

/// 原生跨平台多轨白噪音混音器（直接用 Flutter audioplayers 播放随包实景录音 MP3）。
///
/// 相比 WebView 内 Web Audio，原生播放器不受浏览器的自动播放静音限制，也不受切子页或
/// 游戏/看剧隐藏窗口暂停 WebView 的影响。
class AmbientAudioMixer {
  AmbientAudioMixer({
    AmbientTrackPlayer Function(String id)? playerFactory,
    this.onStoppedByTimer,
  }) : _playerFactory = playerFactory ?? ((_) => _AudioPlayersTrackPlayer());

  static const List<String> trackIds = [
    'rain',
    'fireplace',
    'ocean',
    'cafe',
    'forest',
  ];

  static String assetPathFor(String id) => 'web/audio/$id.mp3';

  final AmbientTrackPlayer Function(String id) _playerFactory;
  final VoidCallback? onStoppedByTimer;

  final Map<String, AmbientTrackPlayer> _players = {};
  final Map<String, bool> _enabled = {for (final id in trackIds) id: false};
  final Map<String, double> _volumes = {for (final id in trackIds) id: 0.6};
  final Map<String, int> _tokens = {for (final id in trackIds) id: 0};

  double _masterVolume = 0.75;
  int _timerTotalSec = 0;
  int _timerRemainingSec = 0;
  double _fadeFactor = 1.0;
  Timer? _timer;
  bool _disposed = false;

  double get masterVolume => _masterVolume;
  int get timerRemainingSec => _timerRemainingSec;
  double get fadeFactor => _fadeFactor;

  double _effectiveVolume(String id) =>
      ((_volumes[id] ?? 0.6) * _masterVolume * _fadeFactor).clamp(0.0, 1.0);

  Future<void> _applyAllVolumes() async {
    for (final id in trackIds) {
      if (_enabled[id] != true) continue;
      final player = _players[id];
      if (player == null) continue;
      try {
        await player.setVolume(_effectiveVolume(id));
      } on MissingPluginException {
        // Ignore in headless tests.
      } catch (e) {
        debugPrint('[Ambient] setVolume($id) failed: $e');
      }
    }
  }

  Future<void> setTrack(String id, bool enabled, double volume) async {
    if (_disposed || !trackIds.contains(id)) return;
    final wasEnabled = _enabled[id] ?? false;
    _enabled[id] = enabled;
    _volumes[id] = volume.clamp(0.0, 1.0);
    final token = (_tokens[id] ?? 0) + 1;
    _tokens[id] = token;

    if (!enabled) {
      final player = _players[id];
      if (player != null) {
        try {
          await player.stop();
        } catch (e) {
          debugPrint('[Ambient] stop($id) failed: $e');
        }
      }
      return;
    }

    final player = _players.putIfAbsent(id, () => _playerFactory(id));
    final vol = _effectiveVolume(id);
    try {
      if (wasEnabled) {
        await player.setVolume(vol);
      } else {
        await player.playLoopAsset(assetPathFor(id), vol);
        // Play finished after user already turned off or superseded this track.
        if (_disposed || _enabled[id] != true || _tokens[id] != token) {
          await player.stop();
        }
      }
    } on MissingPluginException {
      // Ignore in headless tests.
    } catch (e) {
      debugPrint('[Ambient] setTrack($id) failed: $e');
    }
  }

  Future<void> setMasterVolume(double volume) async {
    if (_disposed) return;
    _masterVolume = volume.clamp(0.0, 1.0);
    await _applyAllVolumes();
  }

  Future<void> setTimerMinutes(int minutes) async {
    _clearTimerOnly();
    if (_disposed || minutes <= 0) {
      _fadeFactor = 1.0;
      await _applyAllVolumes();
      return;
    }
    _timerTotalSec = minutes * 60;
    _timerRemainingSec = _timerTotalSec;
    _fadeFactor = 1.0;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(tickTimer());
    });
  }

  /// 单步推进定时器（正常每 1 秒调用一次，也便于单元测试确定性验证）。
  @visibleForTesting
  Future<void> tickTimer() async {
    if (_disposed || _timerRemainingSec <= 0) return;
    _timerRemainingSec -= 1;
    final fadeWindow = _timerTotalSec < 60 ? _timerTotalSec : 60;
    if (fadeWindow > 0 && _timerRemainingSec < fadeWindow) {
      _fadeFactor = (_timerRemainingSec / fadeWindow).clamp(0.0, 1.0);
      await _applyAllVolumes();
    }
    if (_timerRemainingSec <= 0) {
      await stopAll();
      onStoppedByTimer?.call();
    }
  }

  void _clearTimerOnly() {
    _timer?.cancel();
    _timer = null;
    _timerTotalSec = 0;
    _timerRemainingSec = 0;
    _fadeFactor = 1.0;
  }

  Future<void> stopAll() async {
    _clearTimerOnly();
    for (final id in trackIds) {
      _enabled[id] = false;
      _tokens[id] = (_tokens[id] ?? 0) + 1;
      final player = _players[id];
      if (player != null) {
        try {
          await player.stop();
        } on MissingPluginException {
          // Ignore in headless tests.
        } catch (e) {
          debugPrint('[Ambient] stopAll($id) failed: $e');
        }
      }
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _clearTimerOnly();
    final players = _players.values.toList(growable: false);
    _players.clear();
    for (final player in players) {
      await player.dispose();
    }
  }
}
