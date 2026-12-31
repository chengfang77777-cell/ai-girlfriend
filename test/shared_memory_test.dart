import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  late MemoryStorage storage;
  late MemoryService memory;
  var now = DateTime(2026, 12, 1);

  setUp(() async {
    now = DateTime(2026, 12, 1);
    storage = MemoryStorage();
    for (final (id, name) in [('a', '阿青'), ('b', '小白')]) {
      storage.characters[id] =
          testCharacter.copyWith(id: id, name: name);
    }
    memory = MemoryService(storage, clock: () => now);
    await memory.remember('a', '不吃香菜', category: MemoryCategories.preference);
    await memory.remember('a', '在读大三', category: MemoryCategories.basic);
    await memory.remember('a', '最近在减肥', category: MemoryCategories.ongoing);
    await memory.remember('a', '最喜欢阿青做的面', category: MemoryCategories.preference);
    await memory.remember('a', '喜欢你唱歌', category: MemoryCategories.preference);
  });

  test('只共用基本情况和喜好；说你和她之间的不外传', () {
    expect({for (final s in memory.sharedFacts('b')) s.fact.text},
        {'不吃香菜', '在读大三'});
    final prompt = memory.render('b');
    expect(prompt, contains('不吃香菜'));
    expect(prompt, contains('别说“你上次跟我说过”'));
    expect(prompt, isNot(contains('减肥')));
    expect(memory.load('b').isEmpty, isTrue, reason: '只在用的时候取，不抄过去');
  });

  test('说“记住……”记下的没有分类，按字面看是喜好、基本情况的也共用', () async {
    expect(MemoryCategories.guess('我不吃香菜'), MemoryCategories.preference);
    expect(MemoryCategories.guess('我在读大三'), MemoryCategories.basic);
    expect(MemoryCategories.guess('我叫小林'), MemoryCategories.basic);
    expect(MemoryCategories.guess('明天带伞'), MemoryCategories.other);
    await memory.remember('b', '我怕辣');
    await memory.remember('b', '钥匙在抽屉里');
    expect({for (final s in memory.sharedFacts('a')) s.fact.text}, {'我怕辣'});
  });

  test('自己也记着的不重复；关掉就各记各的', () async {
    await memory.remember('b', '不吃香菜。', category: MemoryCategories.preference);
    expect([for (final s in memory.sharedFacts('b')) s.fact.text], ['在读大三']);
    await memory.setSharing(false);
    expect(memory.sharedFacts('b'), isEmpty);
    expect(memory.render('b'), isNot(contains('在读大三')));
  });

  test('改一处、删一处，记着同一句的角色一起变', () async {
    await memory.remember('b', '不吃香菜', category: MemoryCategories.preference);
    final fact =
        memory.load('a').facts.firstWhere((f) => f.text == '不吃香菜');
    now = DateTime(2026, 12, 20);
    await memory.updateFact('a', fact.id, text: '现在能吃香菜了');
    expect(memory.load('b').factTexts, ['现在能吃香菜了']);
    expect(memory.load('a').facts.firstWhere((f) => f.id == fact.id).createdMs,
        now.millisecondsSinceEpoch);
    await memory.deleteFact('a', fact.id);
    expect(memory.load('b').facts, isEmpty);
  });
}
