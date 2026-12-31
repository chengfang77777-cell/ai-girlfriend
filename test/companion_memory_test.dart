import 'dart:convert';

import 'package:ai_girlfriend/data/usage_meter.dart';
import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late MemoryService memory;
  final today = DateTime(2026, 11, 11, 21, 0);

  List<Message> conversation(int count) => [
        for (var i = 0; i < count; i++)
          Message(
              id: 'm$i',
              characterId: 'c1',
              role: i.isEven ? 'user' : 'assistant',
              content: i.isEven ? '我今天在做桌宠项目 $i' : '听起来很有意思 $i',
              timestamp: DateTime(2026, 11, 11, 20, 0, i)),
      ];

  setUp(() {
    storage = MemoryStorage();
    memory = MemoryService(storage, clock: () => today);
  });

  test('没攒够一批不整理', () async {
    var calls = 0;
    final changed = await memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: conversation(10),
        complete: (system, user) async {
          calls++;
          return '{}';
        });
    expect(changed, isFalse);
    expect(calls, 0);
    expect(memory.render('c1'), isEmpty);
  });

  test('攒够一批后整理成摘要、事实和日记，并记住整理到哪', () async {
    final messages = conversation(30);
    late String prompt;
    final changed = await memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: messages,
        screenDigest: '- VS Code · main.dart：在写 Flutter 代码',
        complete: (system, user) async {
          prompt = user;
          return '```json\n${jsonEncode({
                'summary': '他最近在给女朋友做桌宠当生日礼物。',
                'add': ['在做安卓桌宠项目', ' 喜欢晚上写代码 ', ''],
                'diary': '今天陪他写了一晚上代码。'
              })}\n```';
        });
    expect(changed, isTrue);
    expect(prompt, contains('我：我今天在做桌宠项目 0'));
    expect(prompt, contains('小夏：听起来很有意思 1'));
    expect(prompt, contains('在写 Flutter 代码'));
    // 屏幕上一时看到的东西（比分、余额、窗口）不进“关于我”的事实
    expect(prompt, contains('屏幕上一时看到的东西不算事实'));
    expect(prompt, isNot(contains('桌宠项目 28')), reason: '最近 8 条留在对话窗口里');

    final saved = memory.load('c1');
    expect(saved.summary, '他最近在给女朋友做桌宠当生日礼物。');
    expect(saved.factTexts, ['在做安卓桌宠项目', '喜欢晚上写代码']);
    expect(saved.diary, {'2026-11-11': '今天陪他写了一晚上代码。'});
    expect(saved.cursorMs, messages[21].timestamp.millisecondsSinceEpoch);

    final rendered = memory.render('c1');
    expect(rendered, contains('长期记忆'));
    expect(rendered, contains('- 在做安卓桌宠项目'));
    expect(rendered, contains('11-11：今天陪他写了一晚上代码。'));

    // 刚整理过，剩下的 8 条不够一批
    expect(memory.pendingBatch('c1', messages), isEmpty);
  });

  test('模型返回的不是 JSON 时保持原样', () async {
    final changed = await memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: conversation(30),
        complete: (system, user) async => '抱歉我不太明白');
    expect(changed, isFalse);
    expect(memory.load('c1').isEmpty, isTrue);
  });

  test('整理失败不抛异常，清除后记忆为空', () async {
    expect(
        await memory.maybeConsolidate(
            characterId: 'c1',
            characterName: '小夏',
            messages: conversation(30),
            complete: (system, user) async => throw Exception('offline')),
        isFalse);
    storage.values['companion_memory_v1:c1'] = {
      'summary': '旧摘要',
      'facts': ['事实'],
      'diary': {'2026-11-10': '昨天'},
      'cursor': 5
    };
    expect(memory.render('c1'), contains('旧摘要'));
    await memory.clear('c1');
    expect(memory.render('c1'), isEmpty);
  });

  Map<String, Object> fact(int i, String text, {bool pinned = false}) => {
        'id': 'f$i',
        'text': text,
        'category': '喜好',
        'created': DateTime(2026, 11, 1).millisecondsSinceEpoch + i,
        'pinned': pinned,
      };

  Future<bool> consolidate(Object? Function(String prompt) reply,
          {int messages = 30}) =>
      memory.maybeConsolidate(
          characterId: 'c1',
          characterName: '小夏',
          messages: conversation(messages),
          complete: (system, user) async => jsonEncode(reply(user)));

  test('只写变化：没提到的事实原样留着，改的保留编号，删得太多会拦住', () async {
    storage.values['companion_memory_v1:c1'] = {
      'summary': '旧摘要',
      'facts': [for (var i = 1; i <= 60; i++) fact(i, '第 $i 件事')],
    };
    late String prompt;
    expect(
        await consolidate((user) {
          prompt = user;
          return {
            'summary': '新摘要',
            'add': [
              {'text': '在学吉他', 'category': '正在做的事'},
              {'text': '第 8 件事', 'category': '喜好'},
            ],
            'update': [
              {'n': 2, 'text': '第 2 件事变了', 'category': '习惯'},
              {'n': 99, 'text': '没有这一条'},
            ],
            'remove': [for (var i = 10; i <= 60; i++) i],
          };
        }),
        isTrue);
    expect(prompt, contains('60. [喜好] 第 60 件事'));
    final facts = memory.load('c1').facts;
    expect(facts, hasLength(60 - 15 + 1), reason: '一次最多删四分之一');
    expect(facts[0].id, 'f1');
    expect(facts[1].id, 'f2');
    expect(facts[1].text, '第 2 件事变了');
    expect(facts[1].category, MemoryCategories.habit);
    expect(facts.last.text, '在学吉他');
    expect(facts.where((f) => f.text == '第 8 件事'), hasLength(1));
  });

  test('整理到一半你删了一条、清了记忆：不会又冒出来', () async {
    storage.values['companion_memory_v1:c1'] = {
      'facts': [fact(1, '喜欢火锅'), fact(2, '喜欢爬山')],
    };
    var changed = await memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: conversation(30),
        complete: (system, user) async {
          await memory.deleteFact('c1', 'f1');
          return jsonEncode({'summary': '摘要', 'add': <Object>[]});
        });
    expect(changed, isTrue);
    expect(memory.load('c1').factTexts, ['喜欢爬山']);

    await storage.setSetting('companion_memory_v1:c1', {
      'facts': [fact(1, '喜欢火锅')]
    });
    changed = await memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: conversation(30),
        complete: (system, user) async {
          await memory.clear('c1');
          return jsonEncode({'summary': '摘要'});
        });
    expect(changed, isFalse);
    expect(memory.load('c1').isEmpty, isTrue);
  });

  test('攒了很多没整理：从最早的开始，一段一段来，不跳过', () {
    final messages = conversation(200);
    final batch = memory.pendingBatch('c1', messages);
    expect(batch, hasLength(80));
    expect(batch.first.id, 'm0');
  });

  test('整理失败后隔一会儿再试，不是每句话都问一次模型', () async {
    var now = today;
    memory = MemoryService(storage, clock: () => now);
    var calls = 0;
    Future<bool> run() => memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: conversation(30),
        complete: (system, user) async {
          calls++;
          return calls == 1 ? '{"summary": "写到一半' : '{"summary": "好了"}';
        });
    expect(await run(), isFalse);
    expect(await run(), isFalse);
    expect(calls, 1);
    now = now.add(MemoryService.retryAfter);
    expect(await run(), isTrue);
  });

  test('日记记在聊天的那一天；同一天再整理时，带上已经写过的', () async {
    memory = MemoryService(storage, clock: () => DateTime(2026, 11, 13, 9));
    storage.values['companion_memory_v1:c1'] = {
      'diary': {'2026-11-11': '早上一起赶作业。'}
    };
    late String prompt;
    await consolidate((user) {
      prompt = user;
      return {'diary': '早上赶作业，晚上做桌宠。'};
    });
    expect(prompt, contains('早上一起赶作业。'));
    expect(memory.load('c1').diary, {'2026-11-11': '早上赶作业，晚上做桌宠。'});
  });

  test('日记只留最近 14 天', () async {
    storage.values['companion_memory_v1:c1'] = {
      'summary': '',
      'facts': <String>[],
      'diary': {
        for (var day = 1; day <= 20; day++)
          '2026-10-${day.toString().padLeft(2, '0')}': '第 $day 天'
      },
      'cursor': 0
    };
    await memory.maybeConsolidate(
        characterId: 'c1',
        characterName: '小夏',
        messages: conversation(30),
        complete: (system, user) async =>
            jsonEncode({'summary': '摘要', 'add': [], 'diary': '今天'}));
    final diary = memory.load('c1').diary;
    expect(diary, hasLength(14));
    expect(diary.containsKey('2026-11-11'), isTrue);
    expect(diary.containsKey('2026-10-07'), isFalse);
  });

  test('用量统计按天累计', () {
    var now = DateTime(2026, 11, 11, 10);
    final meter = UsageMeter(storage, clock: () => now);
    meter
      ..add(1000, 50)
      ..add(2000, 100);
    final usage = meter.today();
    expect(usage.requests, 2);
    expect(usage.promptTokens, 3000);
    expect(usage.completionTokens, 150);
    expect(usage.estimatedYuanOnMimoFlash, closeTo(0.0033, 1e-9));
    now = DateTime(2026, 11, 12, 0, 5);
    expect(meter.today().requests, 0);
  });
}
