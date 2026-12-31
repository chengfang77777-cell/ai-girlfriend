import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/history_recall.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  final now = DateTime(2026, 12, 28, 20); // 星期一
  var serial = 0;
  Message say(String who, String text, DateTime at) => Message(
      id: 'm${serial++}',
      characterId: 'c1',
      role: who == '我' ? 'user' : 'assistant',
      content: text,
      timestamp: at);

  /// 一问一答，隔一分钟
  List<Message> talk(DateTime at, List<String> lines) => [
        for (var i = 0; i < lines.length; i++)
          say(i.isEven ? '我' : '她', lines[i], at.add(Duration(minutes: i)))
      ];

  late List<Message> old;
  setUp(() {
    old = [
      ...talk(DateTime(2026, 10, 3, 21), ['第一次见面，你好呀', '你好，我叫苏晚。']),
      ...talk(DateTime(2026, 11, 20, 21), [
        '有什么好看的电影吗',
        '《海街日记》，讲四姐妹的，很安静。',
        '听着不错，周末看',
      ]),
      ...talk(DateTime(2026, 12, 23, 19), [
        '楼下新开的火锅店去吃了',
        '哪家呀，辣不辣？',
        '叫渝味晓宇，毛肚特别好',
      ]),
      ...talk(DateTime(2026, 12, 27, 22), ['论文开题过了', '太好了，今晚早点睡。']),
    ];
  });

  Future<String> ask(String text,
          {List<Message>? older, Future<String> Function(String, String)? model}) =>
      HistoryRecall.recall(text,
          older: older ?? old, all: older ?? old, now: now, complete: model);

  group('是不是在问以前的事', () {
    for (final text in [
      '上次你推荐的那部电影叫什么',
      '你还记得我上周说的那家火锅店吗',
      '我之前跟你说过什么来着',
      '昨天我们聊了什么',
      '那个歌手叫什么来着',
      '你之前推荐的歌是哪首',
      '周五我说的那个面试是几点',
      '今天早上我说了什么',
      '你答应过我什么',
      '我是不是跟你说过我不吃香菜',
      '你昨晚给我讲的故事结局是什么',
      '前几天聊的那本书叫啥',
      '你上次告诉我该怎么配的',
      '去年聊的那个旅行计划是去哪',
    ]) {
      test('是：$text', () => expect(HistoryRecall.asksPast(text), isTrue));
    }
    for (final text in [
      '今天好累啊', '晚饭吃什么', '你在干嘛', '帮我看看这个报错怎么改', '明天有雨吗', //
      '今天我们聊点什么', '周末去哪玩，你给个推荐', '周六约你看电影好吗', '周五给老师发什么礼物好', //
      '12月31日你想要我送什么', '这周末我们约几点', '我第一次面试该说什么', '刚才那个报错怎么改，教教我', //
      '今天发生了什么新闻，给我讲讲', '我说过分了吗', '之前的代码为什么报错', '你给我说说什么是傅里叶变换', //
      '今天给你带了什么你猜', '周一的会讲什么内容', '你觉得送什么礼物好', '现在几点了', '以前的人怎么计时', //
      '我说过来吃饭你来不来', '1月3号交什么作业', '你能推荐几首歌吗', '周三叫你起床好不好', //
    ]) {
      test('不是：$text', () => expect(HistoryRecall.asksPast(text), isFalse));
    }
  });

  group('说的是哪段时间', () {
    (String, String)? days(String text) {
      final r = HistoryRecall.rangeOf(text, now);
      String d(DateTime t) => '${t.month}-${t.day}';
      return r == null ? null : (d(r.start), d(r.end));
    }

    test('昨天、前天、几天前、上周三、周五、上个月、写明日期', () {
      expect(days('昨天说的'), ('12-27', '12-28'));
      expect(days('前天说的'), ('12-26', '12-27'));
      expect(days('三天前说的'), ('12-25', '12-26'));
      expect(days('上周三说的'), ('12-23', '12-24'));
      expect(days('周五说的'), ('12-25', '12-26'));
      expect(days('上个月说的'), ('11-1', '12-1'));
      expect(days('11月20日说的'), ('11-20', '11-21'));
      expect(days('之前说的'), isNull);
    });
  });

  group('翻出原话', () {
    test('按你的用词找到那段对话，带日期和前后文', () async {
      final note = await ask('上次你推荐的那部电影叫什么');
      expect(note, contains('海街日记'));
      expect(note, contains('11月20日'));
      expect(note, isNot(contains('火锅')));
    });

    test('当时没说“火锅”以外的词：请模型猜词再翻一次', () async {
      var asked = 0;
      final note = await ask('我之前说毛肚好吃的馆子叫什么', model: (_, __) async {
        asked++;
        return '{"words": ["火锅", "餐厅"]}';
      });
      expect(note, contains('渝味晓宇'));
      expect(asked, lessThanOrEqualTo(1));
    });

    test('模型猜词失败也不影响', () async {
      final note =
          await ask('你还记得那个歌手是谁吗', model: (_, __) async => throw '断网');
      expect(note, contains('想不起来'));
    });

    test('问某一天聊了什么：给那天的；那天没聊就照实说', () async {
      expect(await ask('昨天我们聊了什么'), contains('论文开题过了'));
      expect(await ask('前天我们聊了什么'), contains('没有说过话'));
    });

    test('问最早的事，给最开始那几句', () async {
      expect(await ask('我们第一次聊天说了什么'), contains('我叫苏晚'));
    });

    test('没在说以前的事：什么也不补', () async {
      expect(await ask('今天好累啊'), '');
      expect(await ask('外面下雨了'), '');
    });

    test('一样的问题以前问过：优先给有答案的那段', () async {
      final asked = [
        ...old,
        ...talk(DateTime(2026, 12, 26, 20), ['上次你推荐的电影叫什么来着', '想不起来了，你提醒我一下？']),
      ];
      expect(await ask('上次你推荐的那部电影叫什么', older: asked), contains('海街日记'));
    });

    test('两万条记录也要快', () async {
      final many = [
        for (var i = 0; i < 10000; i++)
          ...talk(DateTime(2024, 1, 1).add(Duration(hours: i)),
              ['今天第$i次说晚饭吃什么好呢', '吃点清淡的吧，别老点外卖。']),
        ...old,
      ];
      final watch = Stopwatch()..start();
      expect(await ask('上次你推荐的那部电影叫什么', older: many), contains('海街日记'));
      // ignore: avoid_print
      print('两万条用了 ${watch.elapsedMilliseconds} 毫秒');
      expect(watch.elapsedMilliseconds, lessThan(1500));
    });
  });

  test('接进对话：她看不到的旧话补在情境里，刚说的这句不算', () async {
    final storage = MemoryStorage()..messages.addAll(old);
    for (var i = 0; i < 20; i++) {
      storage.messages.addAll(
          talk(DateTime(2026, 12, 28, 10, i * 2), ['随便说一句$i', '嗯嗯$i']));
    }
    const question = '上次你推荐的那部电影叫什么';
    storage.messages.add(say('我', question, now));
    final controller = CompanionController(
        bridge: FakeBridge(),
        storage: storage,
        apiOf: () => null,
        autoPlayOf: () => false,
        clock: () => now);
    addTearDown(controller.dispose);
    await controller.start();
    final context = (await controller.prepareChat(question, 'c1')).context!;
    expect(context, contains('海街日记'));
    expect(context, contains('我们上一次说话是'), reason: '算间隔时不能把刚说的这句算进去');
    expect((await controller.prepareChat('今天好累啊', 'c1')).context,
        isNot(contains('以前聊天的原话')));
  });
}
