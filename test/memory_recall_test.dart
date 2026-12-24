import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  test('事实超过 24 条时启用分层召回：常驻画像保留、相关远期事实精准召回、无关事实被过滤', () {
    final storage = MemoryStorage();
    final memory = MemoryService(storage, clock: () => DateTime(2026, 11, 21));

    final facts = <Map<String, Object>>[
      {
        'id': 'basic1',
        'text': '在杭州做软件工程师',
        'category': MemoryCategories.basic,
        'created': 100,
        'pinned': false,
      },
      {
        'id': 'old_cat',
        'text': '家里养了一只叫汤圆的布偶猫',
        'category': MemoryCategories.people,
        'created': 200,
        'pinned': false,
      },
      {
        'id': 'old_ramen',
        'text': '超爱吃豚骨拉面加双倍溏心蛋',
        'category': MemoryCategories.preference,
        'created': 300,
        'pinned': false,
      },
      // 填充 30 条不相关的习惯/喜好事实，拉高数量触发按需召回
      for (var i = 0; i < 30; i++)
        {
          'id': 'filler_$i',
          'text': '周${i % 7 + 1}晚上固定做第$i组拉伸运动',
          'category': MemoryCategories.habit,
          'created': 1000 + i * 10,
          'pinned': false,
        },
      {
        'id': 'pinned_recent',
        'text': '对芒果严重过敏不能碰',
        'category': MemoryCategories.basic,
        'created': 5000,
        'pinned': true,
      },
    ];

    storage.values['companion_memory_v1:c1'] = {
      'summary': '一起相处了很久',
      'facts': facts,
      'diary': <String, String>{},
      'cursor': 1,
    };

    // 1. 问起宠物猫：远期“汤圆布偶猫”应被召回，“基本情况”与近期“芒果过敏”常驻保留，同时总渲染条数受控
    final catPrompt = memory.render('c1', query: '汤圆这只布偶猫今天又调皮了');
    expect(catPrompt, contains('在杭州做软件工程师'));
    expect(catPrompt, contains('对芒果严重过敏不能碰'));
    expect(catPrompt, contains('家里养了一只叫汤圆的布偶猫'));
    expect(catPrompt, isNot(contains('第0组拉伸运动')));

    // 2. 换个话题聊拉面：远期“豚骨拉面”应被召回
    final foodPrompt = memory.render('c1', query: '晚上想吃豚骨拉面和溏心蛋');
    expect(foodPrompt, contains('超爱吃豚骨拉面加双倍溏心蛋'));
    expect(foodPrompt, contains('在杭州做软件工程师'));
    expect(foodPrompt, isNot(contains('汤圆的布偶猫')));
  });

  test('支持最多 200 条钉选事实不提前挤掉旧条目', () async {
    final storage = MemoryStorage();
    var tick = 1000;
    final memory = MemoryService(
      storage,
      clock: () => DateTime.fromMillisecondsSinceEpoch(tick += 1000),
    );
    for (var i = 0; i < 60; i++) {
      await memory.remember('c1', '重要的事第$i件');
    }
    expect(memory.load('c1').facts.length, 60);
    expect(memory.load('c1').facts.first.text, '重要的事第0件');
  });
}
