import 'dart:io';
import 'dart:math';

import 'package:ai_girlfriend/core/rooms.dart';
import 'package:ai_girlfriend/data/ambient_audio_mixer.dart';
import 'package:ai_girlfriend/data/weather_ambience.dart';
import 'package:ai_girlfriend/domain/companion/weather_sound.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

class _Loop implements AmbientTrackPlayer {
  String? asset;
  double volume = -1;
  bool disposed = false;

  @override
  Future<void> playLoopAsset(String assetPath, double volume) async {
    asset = assetPath;
    this.volume = volume;
  }

  @override
  Future<void> setVolume(double volume) async => this.volume = volume;
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  WeatherSound at(RoomWeather weather,
          [RoomLight light = RoomLight.day, int month = 7]) =>
      WeatherSound.of(weather, light, month);

  group('什么天气响什么', () {
    test('暴雨：小声的雨，偶尔打雷；普通的雨不打雷', () {
      final storm = at(RoomWeather.storm);
      expect(storm.beds.keys, contains(WeatherSound.heavyRain));
      expect(storm.events, WeatherSound.thunder);
      expect(storm.gap.$1, greaterThanOrEqualTo(20), reason: '雷不能一直打');
      expect(at(RoomWeather.rain).events, isEmpty);
      expect(at(RoomWeather.drizzle).beds.keys, [WeatherSound.rain]);
      expect(at(RoomWeather.drizzle).beds.values.single,
          lessThan(at(RoomWeather.rain).beds.values.single));
    });

    test('晴天：白天偶尔几声鸟叫，夜里没有鸟；虫子只在暖和的月份叫', () {
      final day = at(RoomWeather.clear);
      expect(day.beds, isEmpty);
      expect(day.events, WeatherSound.birds);
      for (final light in [RoomLight.night, RoomLight.late]) {
        expect(at(RoomWeather.clear, light).events, isEmpty);
        expect(at(RoomWeather.clear, light, 7).beds.keys,
            [WeatherSound.crickets]);
        expect(at(RoomWeather.clear, light, 12).isSilent, isTrue);
      }
    });

    test('每种天气、每个时段用到的素材都在包里', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('- assets/ambience/'));
      for (final weather in RoomWeather.values) {
        for (final light in RoomLight.values) {
          for (final month in [1, 7]) {
            final sound = at(weather, light, month);
            for (final asset in [...sound.beds.keys, ...sound.events]) {
              expect(File('assets/$asset').existsSync(), isTrue,
                  reason: asset);
            }
            expect(sound.beds.values.every((v) => v > 0 && v <= .6), isTrue);
          }
        }
      }
    });
  });

  group('放出来', () {
    late Map<String, _Loop> loops;
    late List<String> once;
    late WeatherAmbience ambience;
    setUp(() {
      loops = {};
      once = [];
      final made = <_Loop>[];
      ambience = WeatherAmbience(
        loopFactory: () {
          final loop = _Loop();
          made.add(loop);
          loops['${made.length}'] = loop;
          return loop;
        },
        playOnce: (asset, volume) async => once.add(asset),
        random: Random(3),
      );
    });

    test('慢慢响起来，她说话时压低，关掉时慢慢没有并放掉播放器', () {
      fakeAsync((async) {
        final rain = at(RoomWeather.rain);
        ambience.update(rain, volume: .5);
        async.elapse(const Duration(milliseconds: 100));
        final loop = loops['1']!;
        expect(loop.asset, WeatherSound.heavyRain);
        expect(loop.volume, lessThan(.1), reason: '不能突然冒出来');
        async.elapse(const Duration(seconds: 3));
        final full = rain.beds.values.single * .5;
        expect(loop.volume, closeTo(full, 1e-9));
        ambience.update(rain, volume: .5, ducked: true);
        async.elapse(const Duration(seconds: 3));
        expect(loop.volume, closeTo(full * WeatherAmbience.duckedTo, 1e-9));
        ambience.update(WeatherSound.silent, volume: .5);
        async.elapse(const Duration(milliseconds: 80));
        expect(loop.disposed, isFalse, reason: '不能突然断掉');
        async.elapse(const Duration(seconds: 3));
        expect(loop.disposed, isTrue);
        expect(ambience.levels, isEmpty);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('重复告诉它同一个天气不会重新放', () {
      fakeAsync((async) {
        for (var i = 0; i < 50; i++) {
          ambience.update(at(RoomWeather.rain), volume: .5);
          async.elapse(const Duration(milliseconds: 200));
        }
        expect(loops, hasLength(1));
      });
    });

    test('鸟叫：隔一阵子一声，不连着放同一声；她说话时跳过；调音量不会重新计时', () {
      fakeAsync((async) {
        final clear = at(RoomWeather.clear);
        ambience.update(clear, volume: .5);
        async.elapse(const Duration(seconds: 12));
        expect(once, hasLength(1), reason: '第一声来得早一点');
        for (var i = 0; i < 600; i++) {
          // 界面一直在重画
          ambience.update(at(RoomWeather.clear), volume: i.isEven ? .5 : .6);
          async.elapse(const Duration(seconds: 1));
        }
        expect(once.length, inInclusiveRange(8, 26));
        for (var i = 1; i < once.length; i++) {
          expect(once[i], isNot(once[i - 1]));
        }
        final before = once.length;
        ambience.update(clear, volume: .5, ducked: true);
        async.elapse(const Duration(minutes: 5));
        expect(once, hasLength(before));
      });
    });

    test('开放麦外放时不放雷声鸟叫，雨声照常；音量拉到 0 就是没有', () {
      fakeAsync((async) {
        ambience.update(at(RoomWeather.storm), volume: .5, quietEvents: true);
        async.elapse(const Duration(minutes: 5));
        expect(once, isEmpty);
        expect(ambience.levels, hasLength(2));
        ambience.update(at(RoomWeather.storm), volume: 0);
        async.elapse(const Duration(seconds: 4));
        expect(ambience.levels, isEmpty);
      });
    });
  });
}
