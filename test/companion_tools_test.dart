import 'dart:convert';

import 'package:ai_girlfriend/domain/companion/companion_tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CompanionToolParser 白名单工具解析与校验', () {
    test('全部 5 个白名单工具通过严格校验并保留合法参数', () {
      final timer = CompanionToolParser.parse({
        'name': 'set_timer',
        'args': {'minutes': 25, 'label': '专注休息提醒'},
      });
      expect(timer?.name, 'set_timer');
      expect(timer?.args['minutes'], 25);
      expect(timer?.args['label'], '专注休息提醒');

      final reminder = CompanionToolParser.parse({
        'name': 'add_reminder',
        'args': {'text': '明天上午提交报告', 'date': '2026-11-22', 'part': 'morning'},
      });
      expect(reminder?.name, 'add_reminder');
      expect(reminder?.args['date'], '2026-11-22');
      expect(reminder?.args['part'], 'morning');

      final bg = CompanionToolParser.parse({
        'name': 'change_background',
        'args': {'id': 'sakura_falling'},
      });
      expect(bg?.args['id'], 'sakura_falling');

      final mode = CompanionToolParser.parse({
        'name': 'switch_mode',
        'args': {'mode': 'watch'},
      });
      expect(mode?.args['mode'], 'watch');

      final noise = CompanionToolParser.parseJsonString(jsonEncode({
        'name': 'toggle_white_noise',
        'args': {'track': 'rain', 'enabled': true},
      }));
      expect(noise?.name, 'toggle_white_noise');
      expect(noise?.args['track'], 'rain');
      expect(noise?.args['enabled'], isTrue);
    });

    test('越界参数、未知工具名或格式异常一律静默丢弃返回 null', () {
      expect(
        CompanionToolParser.parse({'name': 'exec_shell', 'args': {'cmd': 'rm'}}),
        isNull,
      );
      expect(
        CompanionToolParser.parse({'name': 'set_timer', 'args': {'minutes': 0}}),
        isNull,
      );
      expect(
        CompanionToolParser.parse({'name': 'set_timer', 'args': {'minutes': 999}}),
        isNull,
      );
      expect(
        CompanionToolParser.parse({'name': 'add_reminder', 'args': {'text': '  '}}),
        isNull,
      );
      expect(
        CompanionToolParser.parse({'name': 'change_background', 'args': {'id': 'hack_bg'}}),
        isNull,
      );
      expect(
        CompanionToolParser.parse({'name': 'switch_mode', 'args': {'mode': 'root'}}),
        isNull,
      );
      expect(
        CompanionToolParser.parse({'name': 'toggle_white_noise', 'args': {'track': 'rock', 'enabled': true}}),
        isNull,
      );
      expect(CompanionToolParser.parseJsonString('{invalid'), isNull);
    });
  });
}
