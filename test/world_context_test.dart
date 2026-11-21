import 'dart:convert';

import 'package:ai_girlfriend/domain/companion/daily_life.dart';
import 'package:ai_girlfriend/domain/companion/mood_service.dart';
import 'package:ai_girlfriend/domain/companion/world_context.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

void main() {
  group('WorldContext 节日与城市天气', () {
    test('内置公历与 2025-2030 农历重要节日识别准确', () {
      expect(WorldContext.festivalsOf(DateTime(2026, 2, 17)), contains('春节'));
      expect(WorldContext.festivalsOf(DateTime(2026, 9, 25)), contains('中秋节'));
      expect(WorldContext.festivalsOf(DateTime(2026, 12, 25)), contains('圣诞节'));
      expect(WorldContext.festivalsOf(DateTime(2027, 2, 5)), contains('除夕'));
    });

    test('Open-Meteo 天气解析并缓存 2 小时，离线或错误静默返回 null', () async {
      final storage = MemoryStorage();
      await storage.setSetting(WorldContext.citySettingKey, '北京');
      var calls = 0;
      final now = DateTime(2026, 9, 25, 20, 0);
      final client = MockClient((req) async {
        calls++;
        if (req.url.host == 'geocoding-api.open-meteo.com') {
          return http.Response(
            jsonEncode({
              'results': [
                {'latitude': 39.9, 'longitude': 116.4}
              ]
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({
            'current': {'temperature_2m': 18.4, 'weather_code': 2}
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final w1 = await WorldContext.refreshWeather(
        storage,
        client: client,
        now: now,
      );
      expect(w1, '北京当前多云 18°C');
      expect(calls, 2);

      // 2 小时内命中缓存不再发请求
      final w2 = await WorldContext.refreshWeather(
        storage,
        client: client,
        now: now.add(const Duration(minutes: 45)),
      );
      expect(w2, '北京当前多云 18°C');
      expect(calls, 2);

      // 写入上下文句子同时包含节日与天气
      expect(
        WorldContext.buildContextLine(storage, now: now),
        '今天是中秋节；北京当前多云 18°C。',
      );

      // 离线 / HTTP 错误静默返回 null 不抛异常
      await storage.setSetting(WorldContext.citySettingKey, '火星');
      final failClient = MockClient((_) async => throw Exception('offline'));
      final w3 = await WorldContext.refreshWeather(
        storage,
        client: failClient,
        now: now,
      );
      expect(w3, isNull);
    });
  });

  group('DailyLife 自定义作息解析与存储', () {
    test('parseScheduleJson 支持 markdown 包裹与字段校验，save/load 生效', () async {
      const raw = '''```json
{"slots":[
  {"start":"08:00","flag":"b","doing":"早八画插画"},
  {"start":"12:30","flag":"-","doing":"喝冰美式午休"},
  {"start":"23:15","flag":"z","doing":"准备睡觉"}
]}
```''';
      final parsed = DailyLife.parseScheduleJson(raw);
      expect(parsed, isNotNull);
      expect(parsed!.length, 3);
      final storage = MemoryStorage();
      await DailyLife.saveCustom(storage, testCharacter.id, parsed);
      final life = DailyLife.at(
        testCharacter,
        DateTime(2026, 11, 21, 13, 0),
        storage: storage,
      );
      expect(life.doing, '喝冰美式午休');
      expect(life.custom, isFalse);
    });
  });

  group('MoodService 5 阶亲密度里程碑', () {
    test('各分数段映射到 Lv.1~Lv.5 且进度条单调正确', () {
      expect(MoodService.milestoneOf(10).level, 1);
      expect(MoodService.milestoneOf(25).level, 2);
      expect(MoodService.milestoneOf(50).level, 3);
      expect(MoodService.milestoneOf(75).level, 4);
      expect(MoodService.milestoneOf(90).level, 5);
      expect(MoodService.nextMilestoneProgress(12.5), closeTo(0.5, 0.001));
      expect(MoodService.nextMilestoneProgress(95), 1.0);
    });
  });
}
