import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../data/storage_service.dart';

/// 现实世界上下文：内置公历与 2025–2030 农历重要节日 + 可选城市 Open-Meteo 天气缓存。
class WorldContext {
  WorldContext._();

  static const citySettingKey = 'world_context_city';
  static const weatherCacheKey = 'world_weather_cache_v1';
  static const Duration weatherTtl = Duration(hours: 2);

  static const Map<String, String> _solarFestivals = {
    '01-01': '元旦',
    '02-14': '情人节',
    '05-01': '劳动节',
    '06-01': '儿童节',
    '10-01': '国庆节',
    '12-24': '平安夜',
    '12-25': '圣诞节',
    '12-31': '跨年夜',
  };

  /// 2025–2030 主要中国传统农历节日（公历 YYYY-MM-DD 映射）。
  static const Map<String, String> _lunarFestivals = {
    // 2025
    '2025-01-28': '除夕',
    '2025-01-29': '春节',
    '2025-02-12': '元宵节',
    '2025-05-31': '端午节',
    '2025-08-29': '七夕节',
    '2025-10-06': '中秋节',
    '2025-10-29': '重阳节',
    // 2026
    '2026-02-16': '除夕',
    '2026-02-17': '春节',
    '2026-03-03': '元宵节',
    '2026-06-19': '端午节',
    '2026-08-19': '七夕节',
    '2026-09-25': '中秋节',
    '2026-10-18': '重阳节',
    // 2027
    '2027-02-05': '除夕',
    '2027-02-06': '春节',
    '2027-02-20': '元宵节',
    '2027-06-09': '端午节',
    '2027-08-08': '七夕节',
    '2027-09-15': '中秋节',
    '2027-10-08': '重阳节',
    // 2028
    '2028-01-25': '除夕',
    '2028-01-26': '春节',
    '2028-02-09': '元宵节',
    '2028-05-28': '端午节',
    '2028-08-26': '七夕节',
    '2028-10-03': '中秋节',
    '2028-10-26': '重阳节',
    // 2029
    '2029-02-12': '除夕',
    '2029-02-13': '春节',
    '2029-02-27': '元宵节',
    '2029-06-16': '端午节',
    '2029-08-16': '七夕节',
    '2029-09-22': '中秋节',
    '2029-10-16': '重阳节',
    // 2030
    '2030-02-02': '除夕',
    '2030-02-03': '春节',
    '2030-02-17': '元宵节',
    '2030-06-05': '端午节',
    '2030-08-05': '七夕节',
    '2030-09-12': '中秋节',
    '2030-10-05': '重阳节',
  };

  /// 返回当天节日名列表（若同一天重合会同时列出）。
  static List<String> festivalsOf(DateTime date) {
    final mmdd =
        '${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final ymd = '${date.year}-$mmdd';
    final out = <String>[];
    final lunar = _lunarFestivals[ymd];
    if (lunar != null) out.add(lunar);
    final solar = _solarFestivals[mmdd];
    if (solar != null && !out.contains(solar)) out.add(solar);
    return out;
  }

  static String weatherDescription(int code) => switch (code) {
        0 => '晴朗',
        1 || 2 => '多云',
        3 => '阴天',
        45 || 48 => '有雾',
        51 || 53 || 55 || 56 || 57 => '毛毛雨',
        61 || 63 || 65 || 66 || 67 || 80 || 81 || 82 => '下雨',
        71 || 73 || 75 || 77 || 85 || 86 => '下雪',
        95 || 96 || 99 => '雷阵雨',
        _ => '多云',
      };

  static String configuredCity(StorageService? storage) =>
      storage?.getSetting<String>(citySettingKey)?.trim() ?? '';

  /// 从本机缓存读取仍在 2 小时有效期内的城市天气摘要。
  static String? cachedWeather(StorageService? storage, {DateTime? now}) {
    if (storage == null) return null;
    final city = configuredCity(storage);
    if (city.isEmpty) return null;
    final raw = storage.getSetting<dynamic>(weatherCacheKey);
    if (raw is! Map) return null;
    if ((raw['city'] ?? '').toString().trim() != city) return null;
    final fetchedMs = raw['fetchedMs'];
    if (fetchedMs is! int) return null;
    final ageMs =
        (now ?? DateTime.now()).millisecondsSinceEpoch - fetchedMs;
    if (ageMs < 0 || ageMs > weatherTtl.inMilliseconds) return null;
    final summary = (raw['summary'] ?? '').toString().trim();
    return summary.isEmpty ? null : summary;
  }

  /// 查询 Open-Meteo（免 Key）并写入 2 小时本机缓存；离线或超时时静默返回 null。
  static Future<String?> refreshWeather(
    StorageService storage, {
    http.Client? client,
    DateTime? now,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final city = configuredCity(storage);
    if (city.isEmpty) return null;
    final fresh = cachedWeather(storage, now: now);
    if (fresh != null) return fresh;

    final ownClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final geoUri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': city,
        'count': '1',
        'language': 'zh',
        'format': 'json',
      });
      final geoRes = await httpClient.get(geoUri).timeout(timeout);
      if (geoRes.statusCode != 200) return null;
      final geoJson = jsonDecode(geoRes.body);
      final results = geoJson is Map ? geoJson['results'] : null;
      if (results is! List || results.isEmpty) return null;
      final first = results.first as Map;
      final lat = first['latitude'];
      final lon = first['longitude'];
      if (lat is! num || lon is! num) return null;

      final wxUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '$lat',
        'longitude': '$lon',
        'current': 'temperature_2m,weather_code',
        'timezone': 'auto',
      });
      final wxRes = await httpClient.get(wxUri).timeout(timeout);
      if (wxRes.statusCode != 200) return null;
      final wxJson = jsonDecode(wxRes.body);
      final current = wxJson is Map ? wxJson['current'] : null;
      if (current is! Map) return null;
      final temp = current['temperature_2m'];
      final code = current['weather_code'];
      if (temp is! num || code is! int) return null;

      final summary =
          '$city当前${weatherDescription(code)} ${temp.round()}°C';
      await storage.setSetting(weatherCacheKey, {
        'city': city,
        'summary': summary,
        'fetchedMs': (now ?? DateTime.now()).millisecondsSinceEpoch,
      });
      return summary;
    } catch (e) {
      debugPrint('[WorldContext] weather fetch skipped: $e');
      return null;
    } finally {
      if (ownClient) httpClient.close();
    }
  }

  /// 构建可同步拼入 `buildSituation` 的现实背景短句（无节日且无缓存天气时为空）。
  static String buildContextLine(StorageService? storage, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final parts = <String>[];
    final festivals = festivalsOf(t);
    if (festivals.isNotEmpty) {
      parts.add('今天是${festivals.join('、')}');
    }
    final weather = cachedWeather(storage, now: t);
    if (weather != null) {
      parts.add(weather);
    }
    return parts.isEmpty ? '' : '${parts.join('；')}。';
  }
}
