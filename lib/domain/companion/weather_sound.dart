import '../../core/rooms.dart';

/// 某种天气、某个时段，屋里听得到什么：[beds] 一直垫在底下，[events] 隔一阵子随机响一下。
class WeatherSound {
  const WeatherSound({
    this.beds = const {},
    this.events = const [],
    this.eventVolume = 0,
    this.gap = const (0, 0),
  });

  /// 素材 → 音量（0～1，还要乘设置里的总音量）
  final Map<String, double> beds;

  final List<String> events;
  final double eventVolume;

  /// 两次之间隔多少秒（最短、最长）
  final (int, int) gap;

  static const silent = WeatherSound();
  bool get isSilent => beds.isEmpty && events.isEmpty;

  static const rain = 'ambience/drizzle.mp3';
  static const heavyRain = 'ambience/heavy_rain.mp3';
  static const breeze = 'ambience/breeze.mp3';
  static const crickets = 'ambience/crickets.mp3';
  static const thunder = [
    'ambience/thunder_1.mp3',
    'ambience/thunder_2.mp3',
    'ambience/thunder_3.mp3',
  ];
  static const birds = [
    'ambience/bird_1.mp3',
    'ambience/bird_2.mp3',
    'ambience/bird_3.mp3',
    'ambience/bird_4.mp3',
  ];

  /// 窗外是 [weather]、屋里光线是 [light]、现在是 [month] 月时该有的声音。
  /// 素材本身已经处理成在屋里、隔着窗户听的样子（发闷、有房间的回响），都放得很轻。
  static WeatherSound of(RoomWeather weather, RoomLight light, int month) {
    final day = light == RoomLight.day, dusk = light == RoomLight.dusk;
    return switch (weather) {
      RoomWeather.clear => day
          ? const WeatherSound(
              events: birds, eventVolume: .5, gap: (25, 75))
          : dusk
              ? const WeatherSound(
                  events: birds, eventVolume: .32, gap: (60, 150))
              // 虫子只在暖和的月份叫；别的季节晴夜就是安静的
              : month >= 5 && month <= 10
                  ? const WeatherSound(beds: {crickets: .3})
                  : silent,
      RoomWeather.cloudy => day
          ? const WeatherSound(
              beds: {breeze: .22},
              events: birds,
              eventVolume: .38,
              gap: (50, 130))
          : const WeatherSound(beds: {breeze: .22}),
      RoomWeather.overcast => const WeatherSound(beds: {breeze: .38}),
      RoomWeather.fog => const WeatherSound(beds: {breeze: .16}),
      RoomWeather.drizzle => const WeatherSound(beds: {rain: .32}),
      RoomWeather.rain => const WeatherSound(beds: {heavyRain: .42}),
      RoomWeather.storm => const WeatherSound(
          beds: {heavyRain: .5, breeze: .2},
          events: thunder,
          eventVolume: .55,
          gap: (22, 70)),
      RoomWeather.snow => const WeatherSound(beds: {breeze: .26}),
    };
  }
}
