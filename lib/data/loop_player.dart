import 'dart:async';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ambient_audio_mixer.dart' show AmbientTrackPlayer;

/// 循环播放一段录音，听不出接缝：快放完时让另一个播放器从头接上，两边交叉着淡入淡出。
///
/// 播放器自带的循环在 mp3 上每一圈都会顿一下，雨声、海浪这种连续的声音特别明显。
class CrossfadeLoopPlayer implements AmbientTrackPlayer {
  CrossfadeLoopPlayer({this.overlap = const Duration(seconds: 3)});

  /// 两圈重叠多久
  final Duration overlap;
  static const _step = Duration(milliseconds: 60);

  /// 刚打开时多快放到该有的音量：点了开关要马上听得见
  static const _open = Duration(milliseconds: 700);

  final List<_Pass> _passes = [];

  /// 此刻有几圈在响（交接时是两圈），实机探针用
  int get passes => _passes.length;
  Timer? _next, _ramp;
  String _asset = '';
  double _volume = 0;
  int _run = 0;
  bool _disposed = false;

  @override
  Future<void> playLoopAsset(String assetPath, double volume) async {
    if (_disposed) return;
    await stop();
    if (_disposed) return;
    _asset = assetPath;
    _volume = volume.clamp(0.0, 1.0);
    await _begin(_run);
  }

  Future<void> _begin(int run) async {
    final player = AudioPlayer();
    final pass = _Pass(player);
    try {
      await player.setReleaseMode(ReleaseMode.stop);
      await player.setVolume(0);
      await player.play(AssetSource(_asset), volume: 0);
      var length = await player.getDuration();
      for (var i = 0; length == null && i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        length = await player.getDuration();
      }
      if (_disposed || run != _run) return await _drop(pass);
      if (_passes.isEmpty) pass.rise = _open;
      _passes.add(pass);
      for (final other in _passes) {
        if (!identical(other, pass)) other.rising = false;
      }
      _startRamp();
      if (length == null || length < overlap * 2) {
        // 不知道多长（或者太短）：退回播放器自带的循环
        await player.setReleaseMode(ReleaseMode.loop);
        return;
      }
      _next?.cancel();
      _next = Timer(length - overlap, () => unawaited(_begin(run)));
    } on MissingPluginException {
      // 单元测试里没有播放器
    } catch (error) {
      debugPrint('[Ambient] loop $_asset failed: $error');
      await _drop(pass);
    }
  }

  void _startRamp() {
    _ramp ??= Timer.periodic(_step, (timer) {
      var moving = false;
      for (final pass in _passes.toList()) {
        final step = _step.inMilliseconds /
            (pass.rising ? pass.rise ?? overlap : overlap).inMilliseconds;
        final at =
            (pass.level + (pass.rising ? step : -step)).clamp(0.0, 1.0);
        if (at != pass.level) {
          pass.level = at;
          moving = true;
          _apply(pass);
        }
        if (!pass.rising && pass.level == 0) {
          _passes.remove(pass);
          unawaited(_drop(pass));
        }
      }
      if (!moving) {
        timer.cancel();
        if (identical(_ramp, timer)) _ramp = null;
      }
    });
  }

  // 按功率淡入淡出：两圈叠在一起时响度不变
  void _apply(_Pass pass) => unawaited(pass.player
      .setVolume(_volume * math.sin(pass.level * math.pi / 2))
      .catchError((Object _) {}));

  Future<void> _drop(_Pass pass) async {
    try {
      await pass.player.dispose();
    } on MissingPluginException {
      // 单元测试里没有播放器
    } catch (_) {}
  }

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    for (final pass in _passes) {
      _apply(pass);
    }
  }

  @override
  Future<void> stop() async {
    _run++;
    _next?.cancel();
    _ramp?.cancel();
    _next = _ramp = null;
    final passes = _passes.toList();
    _passes.clear();
    for (final pass in passes) {
      await _drop(pass);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await stop();
  }
}

class _Pass {
  _Pass(this.player);
  final AudioPlayer player;
  double level = 0;
  bool rising = true;
  Duration? rise;
}
