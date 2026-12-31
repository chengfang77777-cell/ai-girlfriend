import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/companion/weather_sound.dart';
import 'ambient_audio_mixer.dart' show AmbientTrackPlayer;
import 'loop_player.dart';

/// 按天气自己响起来的环境声：换天气、开关、她说话时都是慢慢变的，不会突然冒出来或断掉。
class WeatherAmbience {
  WeatherAmbience({
    AmbientTrackPlayer Function()? loopFactory,
    Future<void> Function(String asset, double volume)? playOnce,
    Random? random,
  })  : _newLoop = loopFactory ?? CrossfadeLoopPlayer.new,
        _playOnce = playOnce,
        _random = random ?? Random();

  final AmbientTrackPlayer Function() _newLoop;
  final Future<void> Function(String asset, double volume)? _playOnce;
  final Random _random;

  /// 从没有到放满（或反过来）要多久
  static const fade = Duration(milliseconds: 2400);
  static const _step = Duration(milliseconds: 80);

  /// 她说话、你说话时压到这么小
  static const duckedTo = .35;

  WeatherSound _sound = WeatherSound.silent;
  double _volume = 0;
  bool _ducked = false, _quietEvents = false, _disposed = false;
  final Map<String, _Bed> _beds = {};
  Timer? _ramp, _eventTimer;
  AudioPlayer? _oneShot;
  String? _lastEvent;

  /// 正在响（或正在淡出）的底声，测试用
  @visibleForTesting
  Map<String, double> get levels =>
      {for (final entry in _beds.entries) entry.key: entry.value.level};

  /// 现在该是什么声音。每次界面重画都可以调，没变化就什么都不做。
  /// [quietEvents]：不放突然响一下的声音（开放麦外放时，雷声会被当成你在说话）。
  void update(WeatherSound sound,
      {required double volume, bool ducked = false, bool quietEvents = false}) {
    if (_disposed) return;
    final loud = volume.clamp(0.0, 1.0), next = loud == 0 ? WeatherSound.silent : sound;
    final sameSound = identical(next, _sound) ||
        (next.isSilent && _sound.isSilent);
    if (sameSound &&
        loud == _volume &&
        ducked == _ducked &&
        quietEvents == _quietEvents) {
      return;
    }
    _sound = next;
    _volume = loud;
    _ducked = ducked;
    _quietEvents = quietEvents;
    for (final asset in next.beds.keys) {
      if (_beds.containsKey(asset)) continue;
      final bed = _beds[asset] = _Bed(_newLoop());
      unawaited(_guard(bed.player.playLoopAsset(asset, 0)));
    }
    if (!sameSound || quietEvents) {
      _eventTimer?.cancel();
      _eventTimer = null;
    }
    if (next.events.isEmpty || quietEvents) {
      _eventTimer?.cancel();
      _eventTimer = null;
      unawaited(_guard(_oneShot?.stop() ?? Future.value()));
    } else if (_eventTimer == null) {
      // 第一声来得早一点，让人听得出天气
      _scheduleEvent(first: true);
    }
    if (_beds.isNotEmpty) _startRamp();
  }

  double _targetOf(String asset) =>
      (_sound.beds[asset] ?? 0) * _volume * (_ducked ? duckedTo : 1);

  void _startRamp() {
    _ramp ??= Timer.periodic(_step, (timer) {
      final step = _step.inMilliseconds / fade.inMilliseconds;
      var moving = false;
      for (final entry in _beds.entries.toList()) {
        final bed = entry.value, target = _targetOf(entry.key);
        if (bed.level != target) {
          moving = true;
          bed.level = bed.level < target
              ? min(target, bed.level + step)
              : max(target, bed.level - step);
          unawaited(_guard(bed.player.setVolume(bed.level)));
        }
        if (bed.level == 0 && !_sound.beds.containsKey(entry.key)) {
          _beds.remove(entry.key);
          unawaited(_guard(bed.player.dispose()));
        }
      }
      if (!moving) {
        timer.cancel();
        if (identical(_ramp, timer)) _ramp = null;
      }
    });
  }

  void _scheduleEvent({bool first = false}) {
    final (low, high) = _sound.gap;
    final wait = first ? 4 + _random.nextInt(8) : low + _random.nextInt(max(1, high - low));
    _eventTimer = Timer(Duration(seconds: wait), () {
      _eventTimer = null;
      if (_disposed || _sound.events.isEmpty) return;
      // 不连着放同一声
      final choices = [
        for (final asset in _sound.events)
          if (asset != _lastEvent || _sound.events.length == 1) asset
      ];
      final asset = _lastEvent = choices[_random.nextInt(choices.length)];
      // 有远有近
      final distance = .6 + .4 * _random.nextDouble();
      // 她正在说话就跳过这一声，别盖住她
      if (!_ducked) {
        unawaited(_guard(
            _play(asset, _sound.eventVolume * _volume * distance)));
      }
      _scheduleEvent();
    });
  }

  Future<void> _play(String asset, double volume) async {
    final custom = _playOnce;
    if (custom != null) return custom(asset, volume);
    final player = _oneShot ??= AudioPlayer();
    await player.setReleaseMode(ReleaseMode.stop);
    await player.play(AssetSource(asset), volume: volume.clamp(0.0, 1.0));
  }

  static Future<void> _guard(Future<void> job) async {
    try {
      await job;
    } on MissingPluginException {
      // 单元测试里没有播放器
    } catch (error) {
      debugPrint('[Ambience] $error');
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _ramp?.cancel();
    _eventTimer?.cancel();
    final beds = _beds.values.toList();
    _beds.clear();
    for (final bed in beds) {
      await _guard(bed.player.dispose());
    }
    await _guard(_oneShot?.dispose() ?? Future.value());
  }
}

class _Bed {
  _Bed(this.player);
  final AmbientTrackPlayer player;
  double level = 0;
}
