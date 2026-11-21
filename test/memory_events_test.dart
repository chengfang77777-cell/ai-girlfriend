import 'dart:convert';

import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/domain/companion/proactive_policy.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late MemoryService memory;
  // 2026-11-15 是星期日
  var now = DateTime(2026, 11, 15, 10, 0);

  List<Message> conversation(int count) => [
        for (var i = 0; i < count; i++)
          Message(
              id: 'm$i',
              characterId: 'c1',
              role: i.isEven ? 'user' : 'assistant',
              content: i.isEven ? '今天聊点什么 $i' : '都可以呀 $i',
              timestamp: DateTime(2026, 11, 15, 9, 0, i)),
      ];

  setUp(() {
    now = DateTime(2026, 11, 15, 10, 0);
    storage = MemoryStorage();
    memory = MemoryService(storage, clock: () => now);
  });

  group('记住的事：分类、时间、能看能改', () {
    test('旧数据里的事实只是一句话，照样读得出来，提示词里不多出分类标题', () {
      storage.values['companion_memory_v1:c1'] = {
        'summary': '旧摘要',
        'facts': ['喜欢喝冰美式', '养了一只猫'],
        'diary': <String, String>{},
        'cursor': 5,
      };
      final loaded = memory.load('c1');
      expect(loaded.factTexts, ['喜欢喝冰美式', '养了一只猫']);
      expect(loaded.facts.every((f) => f.category == MemoryCategories.other),
          isTrue);
      expect(loaded.facts.every((f) => !f.pinned && f.createdMs == 0), isTrue);
      final rendered = memory.render('c1');
      expect(rendered, contains('- 喜欢喝冰美式\n'));
      expect(rendered, isNot(contains('【')));
    });

    test('你让她记的事当场记下：带时间、标成你让记的，同一句不记两遍', () async {
      final fact = await memory.remember('c1', '不吃香菜',
          category: MemoryCategories.preference);
      expect(fact, isNotNull);
      expect(fact!.pinned, isTrue);
      expect(fact.createdMs, now.millisecondsSinceEpoch);
      await memory.remember('c1', '不吃香菜。');
      expect(memory.load('c1').facts, hasLength(1));
      final rendered = memory.render('c1');
      expect(rendered, contains('【喜好】'));
      expect(rendered, contains('- 不吃香菜（11月15日记下，我特意让你记的）'));
    });

    test('改一条、删一条、改摘要', () async {
      final fact = (await memory.remember('c1', '喜欢猫'))!;
      await memory.updateFact('c1', fact.id,
          text: '喜欢猫，也喜欢狗', category: MemoryCategories.preference);
      var loaded = memory.load('c1');
      expect(loaded.facts.single.text, '喜欢猫，也喜欢狗');
      expect(loaded.facts.single.category, MemoryCategories.preference);
      expect(loaded.facts.single.createdMs, fact.createdMs, reason: '记下的时间不变');
      await memory.updateSummary('c1', ' 我们认识一个月了 ');
      expect(memory.load('c1').summary, '我们认识一个月了');
      await memory.deleteFact('c1', fact.id);
      loaded = memory.load('c1');
      expect(loaded.facts, isEmpty);
      expect(loaded.summary, '我们认识一个月了', reason: '删事实不动别的');
    });

    test('整理记忆：模型给的分类存下来，没变的事实保留原来的时间，你让记的不会被整理掉', () async {
      await memory.remember('c1', '不吃香菜', category: MemoryCategories.preference);
      storage.values['companion_memory_v1:c1'] = {
        ...memory.load('c1').toMap(),
        'facts': [
          ...memory.load('c1').toMap()['facts'] as List,
          {
            'id': 'f-old',
            'text': '在做桌宠项目',
            'category': MemoryCategories.ongoing,
            'created': DateTime(2026, 11, 1).millisecondsSinceEpoch,
            'pinned': false,
          },
        ],
      };
      late String prompt;
      final changed = await memory.maybeConsolidate(
          characterId: 'c1',
          characterName: '小夏',
          messages: conversation(30),
          complete: (system, user) async {
            prompt = user;
            return jsonEncode({
              'summary': '最近聊得很多',
              'facts': [
                {'text': '在做桌宠项目', 'category': '正在做的事'},
                {'text': '女朋友生日是12月7日', 'category': '重要的人'},
                {'text': '不吃香菜', 'category': '喜好'},
                {'text': '乱写的分类', 'category': '不存在的分类'},
              ],
              'diary': '今天聊了很多。',
            });
          });
      expect(changed, isTrue);
      expect(prompt, contains('[正在做的事] 在做桌宠项目'));
      expect(prompt, contains('亲口让小夏记住的'));
      expect(prompt, contains('不吃香菜'));

      final facts = memory.load('c1').facts;
      expect(facts.map((f) => f.text),
          ['在做桌宠项目', '女朋友生日是12月7日', '乱写的分类', '不吃香菜'],
          reason: '模型重复写了你让记的那条，不存两份');
      final project = facts.firstWhere((f) => f.text == '在做桌宠项目');
      expect(project.id, 'f-old');
      expect(project.createdMs, DateTime(2026, 11, 1).millisecondsSinceEpoch);
      final birthday = facts.firstWhere((f) => f.text.contains('生日'));
      expect(birthday.category, MemoryCategories.people);
      expect(birthday.createdMs, now.millisecondsSinceEpoch);
      expect(facts.firstWhere((f) => f.text == '乱写的分类').category,
          MemoryCategories.other);
      expect(facts.last.pinned, isTrue);
    });

    test('整理到一半你又让她记了一件事，这件事不会丢', () async {
      final changed = await memory.maybeConsolidate(
          characterId: 'c1',
          characterName: '小夏',
          messages: conversation(30),
          complete: (system, user) async {
            await memory.remember('c1', '我对花生过敏');
            return jsonEncode({'summary': '摘要', 'facts': [], 'diary': ''});
          });
      expect(changed, isTrue);
      expect(memory.load('c1').factTexts, ['我对花生过敏']);
    });
  });

  group('“记住……”', () {
    test('让她记的说法认得出来', () {
      const cases = {
        '记住我不吃香菜': '我不吃香菜',
        '帮我记住，我对花生过敏。': '我对花生过敏',
        '你要记得我周末不喝咖啡': '我周末不喝咖啡',
        '我想让你记住我喜欢蓝色': '我喜欢蓝色',
        '好啦，记一下：wifi 密码在路由器背面': 'wifi 密码在路由器背面',
        '别忘了我妈妈叫我回家吃饭': '我妈妈叫我回家吃饭',
        '给我记好了，我最讨厌下雨天！': '我最讨厌下雨天',
      };
      cases.forEach((said, expected) {
        expect(MemoryService.rememberRequest(said), expected, reason: said);
      });
    });

    test('不是在让她记的不算', () {
      for (final said in [
        '我记住了',
        '你记住了吗',
        '你还记得我喜欢什么吗',
        '我会记住你的',
        '记住哦',
        '我老是记不住单词',
        '我要记得带伞',
        '今天天气不错',
      ]) {
        expect(MemoryService.rememberRequest(said), isNull, reason: said);
      }
    });
  });

  group('你说过要发生的事', () {
    Future<String> extractor(String system, String user) async => jsonEncode({
          'events': [
            {'what': '面试', 'date': '2026-11-20', 'part': 'afternoon'},
          ]
        });

    test('提到将来的时间才去问模型；记下来的事带日期和时段', () async {
      var calls = 0;
      Future<String> counting(String system, String user) {
        calls++;
        return extractor(system, user);
      }

      expect(
          await memory.noteEvents(
              characterId: 'c1', userText: '今天好累啊', complete: counting),
          isEmpty);
      expect(calls, 0, reason: '没提到将来的时间，不花这次请求');

      late String prompt;
      final added = await memory.noteEvents(
          characterId: 'c1',
          userText: '我周五下午要去面试',
          previousLine: '最近在忙什么呀',
          complete: (system, user) {
            prompt = user;
            return counting(system, user);
          });
      expect(calls, 1);
      expect(prompt, contains('今天是 2026-11-15，星期日'));
      expect(prompt, contains('我说：我周五下午要去面试'));
      expect(prompt, contains('最近在忙什么呀'));
      expect(added.single.text, '面试');
      expect(added.single.date, '2026-11-20');
      expect(added.single.part, 'afternoon');
      expect(memory.load('c1').events, hasLength(1));

      // 同一件事再说一遍，不记两条
      await memory.noteEvents(
          characterId: 'c1', userText: '周五那个面试我有点紧张', complete: counting);
      expect(memory.load('c1').events, hasLength(1));
    });

    test('过去的日子、乱写的日期、模型出错都不记', () async {
      Future<void> tryWith(Object payload) => memory.noteEvents(
          characterId: 'c1',
          userText: '明天有事',
          complete: (system, user) async =>
              payload is String ? payload : jsonEncode(payload));
      await tryWith({
        'events': [
          {'what': '体检', 'date': '2026-11-10'},
          {'what': '答辩', 'date': '2026-02-30'},
          {'what': '', 'date': '2026-11-20'},
          {'what': '出国', 'date': '2028-01-01'},
        ]
      });
      await tryWith('不是 JSON');
      await memory.noteEvents(
          characterId: 'c1',
          userText: '明天有事',
          complete: (system, user) async => throw Exception('offline'));
      expect(memory.load('c1').events, isEmpty);
    });

    MemoryEvent event(String date, {String part = '', int cheered = 0, int asked = 0}) =>
        MemoryEvent(
            id: 'e1',
            text: '面试',
            date: date,
            part: part,
            cheeredMs: cheered,
            askedMs: asked);

    test('什么时候该提前关心，什么时候该问结果', () {
      final friday = event('2026-11-20', part: 'afternoon');
      EventPhase? at(int day, int hour, [MemoryEvent? e]) =>
          MemoryService.phaseOf(e ?? friday, DateTime(2026, 11, day, hour));
      expect(at(18, 12), isNull, reason: '还早');
      expect(at(19, 19), isNull, reason: '前一天晚上八点之前不提');
      expect(at(19, 21), EventPhase.cheer);
      expect(at(20, 10), EventPhase.cheer);
      expect(at(20, 15), isNull, reason: '正在进行，不打扰');
      expect(at(20, 19), EventPhase.ask);
      expect(at(22, 12), EventPhase.ask);
      expect(at(24, 12), isNull, reason: '过去三天以上就不问了');
      // 关心过的不再关心，问过的不再问
      expect(at(20, 10, event('2026-11-20', part: 'afternoon', cheered: 1)),
          isNull);
      expect(at(20, 19, event('2026-11-20', part: 'afternoon', asked: 1)),
          isNull);
      // 没说上午下午的：中午前关心，晚上七点后问
      final plain = event('2026-11-20');
      expect(at(20, 11, plain), EventPhase.cheer);
      expect(at(20, 13, plain), isNull);
      expect(at(20, 20, plain), EventPhase.ask);
    });

    test('先问已经过去的，再关心快到的；提过就记下，过期的清掉', () async {
      storage.values['companion_memory_v1:c1'] = {
        'events': [
          {'id': 'a', 'text': '体检', 'date': '2026-11-14', 'part': 'morning'},
          {'id': 'b', 'text': '去上海出差', 'date': '2026-11-15', 'part': 'evening'},
          {'id': 'c', 'text': '期末考试', 'date': '2026-11-01'},
          {'id': 'd', 'text': '搬家', 'date': '2026-12-20'},
        ],
      };
      var due = memory.dueEvent('c1')!;
      expect(due.event.id, 'a');
      expect(due.phase, EventPhase.ask);

      final rendered = memory.renderEvents('c1');
      expect(rendered, contains('- 昨天上午：体检（已经过去了，你还没问过我结果）'));
      expect(rendered, contains('- 今天晚上：去上海出差'));
      expect(rendered, isNot(contains('期末考试')), reason: '过去太久');
      expect(rendered, isNot(contains('搬家')), reason: '还有一个多月');

      // 她在回复里问到了体检：算问过了
      await memory.markMentioned('c1', '对了，昨天的体检结果怎么样呀？');
      expect(memory.load('c1').events.firstWhere((e) => e.id == 'a').askedMs,
          now.millisecondsSinceEpoch);
      due = memory.dueEvent('c1')!;
      expect(due.event.id, 'b');
      expect(due.phase, EventPhase.cheer);
      expect(memory.renderEvents('c1'), contains('体检（已经过去了，你问过了）'));

      await memory.markEvent('c1', 'b', EventPhase.cheer);
      expect(memory.dueEvent('c1'), isNull);

      await memory.pruneEvents('c1');
      expect(memory.load('c1').events.map((e) => e.id), ['a', 'b', 'd'],
          reason: '两周前的考试清掉；昨天问过的再留一天');
      now = DateTime(2026, 11, 17, 10);
      await memory.pruneEvents('c1');
      expect(memory.load('c1').events.map((e) => e.id), ['b', 'd']);

      await memory.deleteEvent('c1', 'd');
      expect(memory.load('c1').events.map((e) => e.id), ['b']);
    });

    test('日子的说法', () {
      String text(String date, [String part = '']) =>
          MemoryService.whenText(event(date, part: part), now);
      expect(text('2026-11-15', 'afternoon'), '今天下午');
      expect(text('2026-11-16'), '明天');
      expect(text('2026-11-17', 'morning'), '后天上午（11月17日 周二）');
      expect(text('2026-11-20'), '11月20日 周五');
      expect(text('2026-11-14', 'evening'), '昨天晚上');
    });

    test('没有要提的事时不占提示词', () {
      expect(memory.renderEvents('c1'), isEmpty);
      expect(memory.dueEvent('c1'), isNull);
    });
  });

  group('开口的时机：打开应用、固定时刻、记挂的事', () {
    const policy = ProactivePolicy();
    final base = DateTime(2026, 11, 15, 15, 0);
    ProactiveInput input({
      DateTime? at,
      DateTime? opened,
      DateTime? lastUser,
      DateTime? lastProactive,
      DateTime? lastDeclined,
      DateTime? sessionStartedAt,
      bool busy = false,
      bool daily = false,
      bool followUp = false,
      int talkativeness = 0,
      ScreenMode mode = ScreenMode.normal,
    }) =>
        ProactiveInput(
          now: at ?? base,
          mode: mode,
          talkativeness: talkativeness,
          sessionStartedAt:
              sessionStartedAt ?? base.subtract(const Duration(minutes: 30)),
          busy: busy,
          lastUserMessageAt: lastUser,
          lastProactiveAt: lastProactive,
          lastDeclinedAt: lastDeclined,
          appOpenedAt: opened,
          dailyDue: daily,
          followUpDue: followUp,
        );

    test('打开应用 8 秒后她先开口；你先说了话、她正忙、过了三分钟就不打招呼了', () {
      DateTime opened(int seconds) => base.subtract(Duration(seconds: seconds));
      ProactiveTrigger? after(int seconds,
              {DateTime? lastUser, bool busy = false}) =>
          policy.decide(input(
              opened: opened(seconds),
              sessionStartedAt: opened(seconds),
              lastUser: lastUser,
              busy: busy));
      expect(after(5), isNull);
      expect(after(10), ProactiveTrigger.appOpen);
      expect(after(10, busy: true), isNull);
      expect(after(10, lastUser: opened(3)), isNull);
      expect(after(200), isNull);
    });

    test('早安饭点晚安、记挂的事：话少的档位也会说，但不抢在聊天中间，也不连着说', () {
      expect(policy.decide(input(daily: true)), ProactiveTrigger.daily);
      expect(policy.decide(input(followUp: true)), ProactiveTrigger.followUp);
      expect(policy.decide(input(daily: true, followUp: true)),
          ProactiveTrigger.followUp,
          reason: '记挂的事先说');
      final justNow = base.subtract(const Duration(seconds: 20));
      expect(policy.decide(input(daily: true, lastUser: justNow)), isNull);
      expect(policy.decide(input(daily: true, lastProactive: justNow)), isNull);
      expect(policy.decide(input(daily: true, lastDeclined: justNow)), isNull);
      expect(policy.decide(input(daily: true, mode: ScreenMode.quiet)), isNull);
      // 没有这些起因时，话少的档位十分钟内不开口
      expect(
          policy.decide(input(
              sessionStartedAt: base.subtract(const Duration(minutes: 10)))),
          isNull);
    });

    test('一天里的固定时刻；晚安那一段跨过零点还算前一天的', () {
      DailyMoment? at(int hour, int minute) =>
          DailyMoment.at(DateTime(2026, 11, 15, hour, minute));
      expect(at(5, 0), isNull);
      expect(at(8, 0), DailyMoment.morning);
      expect(at(10, 45), isNull);
      expect(at(12, 0), DailyMoment.lunch);
      expect(at(15, 0), isNull);
      expect(at(18, 30), DailyMoment.dinner);
      expect(at(23, 0), DailyMoment.night);
      expect(at(0, 10), DailyMoment.night);
      expect(at(0, 40), isNull);
      expect(DailyMoment.night.dayOf(DateTime(2026, 11, 16, 0, 10)),
          DateTime(2026, 11, 15));
      expect(DailyMoment.night.dayOf(DateTime(2026, 11, 15, 23, 0)),
          DateTime(2026, 11, 15));
      expect(DailyMoment.morning.dayOf(DateTime(2026, 11, 15, 8, 0)),
          DateTime(2026, 11, 15));
    });

    test('这几种起因都要她开口，起因说明用调用方写好的那句', () {
      for (final trigger in [
        ProactiveTrigger.appOpen,
        ProactiveTrigger.daily,
        ProactiveTrigger.followUp
      ]) {
        expect(ProactivePolicy.insists(trigger), isTrue);
        expect(
            ProactivePolicy.reasonText(trigger, ScreenMode.normal,
                detail: '具体的起因'),
            '具体的起因');
      }
      expect(ProactivePolicy.insists(ProactiveTrigger.silence), isFalse);
      expect(ProactivePolicy.dailyText(DailyMoment.lunch), contains('午饭'));
    });
  });
}
