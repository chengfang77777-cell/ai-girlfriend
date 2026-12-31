import 'dart:convert';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/companion_tools.dart';
import 'package:ai_girlfriend/domain/companion/reminder_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_controller_test.dart' show FakeHost;
import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late DateTime now;
  late ReminderService service;

  setUp(() {
    storage = MemoryStorage();
    now = DateTime(2026, 12, 28, 20, 0); // 星期一
    service = ReminderService(storage, clock: () => now);
  });

  group('算时间', () {
    DateTime? at(String? date, String time,
            [ReminderRepeat repeat = ReminderRepeat.none]) =>
        ReminderService.resolve(date, time, now, repeat: repeat);

    test('没说哪天：今天还没到就是今天，过了就是明天', () {
      expect(at(null, '21:30'), DateTime(2026, 12, 28, 21, 30));
      expect(at(null, '7:05'), DateTime(2026, 12, 29, 7, 5));
    });

    test('说了哪天的按那天；已经过去的、写错的不设', () {
      expect(at('2026-12-31', '15:00'), DateTime(2026, 12, 31, 15));
      expect(at('2025-12-31', '15:00'), DateTime(2026, 12, 31, 15),
          reason: '年份写成了去年');
      expect(at('2026-12-28', '09:00'), isNull);
      expect(at('2026-01-02', '09:00'), DateTime(2027, 1, 2, 9),
          reason: '年底说的一月，年份写成了今年');
      expect(at(null, '25:00'), isNull);
      expect(at(null, '九点'), isNull);
    });

    test('重复：工作日跳过周末，每周还是那一天', () {
      final friday = DateTime(2027, 1, 1, 8);
      expect(ReminderService.nextTime(friday, ReminderRepeat.weekdays, friday),
          DateTime(2027, 1, 4, 8));
      expect(ReminderService.nextTime(friday, ReminderRepeat.weekly, friday),
          DateTime(2027, 1, 8, 8));
      expect(at('2026-12-28', '09:00', ReminderRepeat.daily),
          DateTime(2026, 12, 29, 9));
    });
  });

  group('到点', () {
    test('没到不响，到了响一次；重开应用（换一个实例）也还在', () async {
      await service.add('吃药', DateTime(2026, 12, 28, 21, 30));
      expect(await service.takeDue(), isNull);
      now = DateTime(2026, 12, 28, 21, 30, 2);
      final reopened = ReminderService(storage, clock: () => now);
      expect((await reopened.takeDue())?.text, '吃药');
      expect(await reopened.takeDue(), isNull);
      expect(reopened.all(), isEmpty);
    });

    test('两条同时到点，一条一条来', () async {
      await service.add('关火', now.add(const Duration(minutes: 1)));
      await service.add('收衣服', now.add(const Duration(minutes: 1)));
      now = now.add(const Duration(minutes: 2));
      expect((await service.takeDue())?.text, '关火');
      expect((await service.takeDue())?.text, '收衣服');
      expect(await service.takeDue(), isNull);
    });

    test('每天的响完排到明天；错过太久的不补，直接等下一次', () async {
      await service.add('睡觉', DateTime(2026, 12, 28, 23),
          repeat: ReminderRepeat.daily);
      now = DateTime(2026, 12, 28, 23, 0, 3);
      expect((await service.takeDue())?.text, '睡觉');
      expect(service.all().single.due, DateTime(2026, 12, 29, 23));
      now = DateTime(2026, 12, 31, 12);
      expect(await service.takeDue(), isNull);
      expect(service.all().single.due, DateTime(2026, 12, 31, 23));
    });

    test('取消：按提到的事，或者全部；同一件事不重复设', () async {
      final a = await service.add('吃药', DateTime(2026, 12, 28, 21, 30));
      final b = await service.add('吃药', DateTime(2026, 12, 28, 21, 30));
      expect(a.id, b.id);
      await service.add('交作业', DateTime(2026, 12, 29, 15));
      expect((await service.cancel('吃药')).single.text, '吃药');
      expect(await service.cancel('开会'), isEmpty);
      expect(await service.cancel('all'), hasLength(1));
      expect(service.all(), isEmpty);
    });
  });

  group('陪伴总控', () {
    late FakeBridge bridge;
    late FakeHost host;
    late CompanionController controller;
    late Object reply;
    late int asked;

    Future<void> start({bool model = true}) async {
      await const CompanionSettings(
              proactive: false, greetOnOpen: false, dailyMoments: false)
          .save(storage);
      bridge = FakeBridge();
      host = FakeHost();
      asked = 0;
      final api = DeepSeekApi(
          apiKey: 'k',
          maxRetries: 1,
          client: MockClient((request) async {
            asked++;
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'choices': [
                    {
                      'message': {'content': jsonEncode(reply)}
                    }
                  ]
                })),
                200);
          }));
      controller = CompanionController(
        bridge: bridge,
        storage: storage,
        apiOf: () => model ? api : null,
        autoPlayOf: () => true,
        clock: () => now,
      )..host = host;
      addTearDown(controller.dispose);
      await controller.start();
    }

    Future<void> tick(Duration advance) async {
      now = now.add(advance);
      await controller.tickNow();
      for (var i = 0; i < 40; i++) {
        await pumpEventQueue();
      }
    }

    CompanionToolCall call(String name, Map<String, Object> args) =>
        CompanionToolParser.parse({'name': name, 'args': args})!;

    test('到点：她用自己的话叫你；关着主动搭话也照样叫', () async {
      reply = {'speak': true, 'reply': '喂，火该关了，快去。', 'emotion': 'neutral'};
      await start();
      final set = await controller.runReminderTool(
          call('set_timer', {'minutes': 10, 'label': '关火'}), 'c1');
      expect(set.notice, '10 分钟后叫你：关火');
      expect(controller.buildSituation('c1'), contains('今天 20:10：关火'));
      await tick(const Duration(minutes: 5));
      expect(host.delivered, isEmpty);
      await tick(const Duration(minutes: 5));
      expect(host.delivered.single.content, '喂，火该关了，快去。');
      await tick(const Duration(minutes: 5));
      expect(host.delivered, hasLength(1));
    });

    test('她没说清是什么事、或者模型用不了：直接说清楚', () async {
      reply = {'speak': true, 'reply': '嘿嘿，想你了。', 'emotion': 'happy'};
      await start();
      await controller.runReminderTool(
          call('add_reminder', {'text': '吃药', 'time': '20:30'}), 'c1');
      await tick(const Duration(minutes: 30));
      expect(host.delivered.single.content, '时间到了，该吃药了。');
    });

    test('那会儿应用没开着：打开后补上，说明晚了', () async {
      await service.add('交作业', DateTime(2026, 12, 28, 15));
      reply = const <String, Object>{};
      await start(model: false);
      await tick(const Duration(seconds: 4));
      expect(host.delivered, isEmpty, reason: '她还在加载');
      await tick(const Duration(seconds: 6));
      expect(host.delivered.single.content, contains('刚才应用没开着'));
      expect(host.delivered.single.content, contains('交作业'));
    });

    test('嘴上答应了没带动作：再核对一遍；没让她做事就不多问', () async {
      reply = {
        'tool': {
          'name': 'add_reminder',
          'args': {'text': '吃药', 'time': '21:30'}
        }
      };
      await start();
      expect(await controller.recoverTool('今天好累', '歇会儿。'), isNull);
      expect(asked, 0);
      final tool = await controller.recoverTool('今晚九点半提醒我吃药', '好，记着呢。');
      expect(tool?.args, {'text': '吃药', 'time': '21:30'});
      expect(asked, 1);
    });
  });

  test('写给模型的用法里，每个例子都能通过校验', () {
    final examples = RegExp(r'\{"name".*?\}\}').allMatches(CompanionToolParser.guide);
    expect(examples, hasLength(CompanionToolParser.allowedTools.length));
    for (final example in examples) {
      expect(CompanionToolParser.parseJsonString(example.group(0)), isNotNull,
          reason: example.group(0));
    }
    expect(testCharacter.buildSystemPrompt(), contains(CompanionToolParser.guide));
  });

  test('哪些话算在让她做事', () {
    for (final text in ['十分钟后叫我关火', '今晚九点半提醒我吃药', '放点雨声吧', '切到工作陪伴', '换个星空的背景', '不用提醒我了']) {
      expect(CompanionToolParser.seemsAsked(text), isTrue, reason: text);
    }
    for (final text in ['今天好累啊', '我妈叫我回家吃饭', '这个报错怎么改', '周末想去爬山']) {
      expect(CompanionToolParser.seemsAsked(text), isFalse, reason: text);
    }
  });
}
