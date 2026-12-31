// 翻旧聊天答得对不对、课表截图和文字认得准不准、聊天里记作业（真实接口，不启动界面，
// 不碰聊天记录；对话和课表都是编的）。
//
//   flutter test tool/recall_timetable_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
//     [--dart-define=IMAGE=<课表截图>]
//
// 密钥从设置的临时副本里读，不打印。用的是免费额度。
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/free_quota.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/timetable_import.dart';
import 'package:ai_girlfriend/domain/companion/timetable_service.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/companion_fakes.dart';
import 'key_storage.dart';

final _now = DateTime(2026, 12, 28, 20);

List<Message> _history() {
  var n = 0;
  List<Message> talk(DateTime at, List<String> lines) => [
        for (var i = 0; i < lines.length; i++)
          Message(
              id: 'm${n++}',
              characterId: 'preset_01',
              role: i.isEven ? 'user' : 'assistant',
              content: lines[i],
              timestamp: at.add(Duration(minutes: i)))
      ];
  return [
    ...talk(DateTime(2026, 11, 20, 21), [
      '有什么好看的电影吗', '《海街日记》，讲四姐妹住在镰仓老房子里的，很安静。', '听着不错，周末看', '看完记得跟我说。', //
    ]),
    ...talk(DateTime(2026, 12, 10, 19), [
      '楼下新开的那家去吃了，毛肚特别好', '哪家呀？', '叫渝味晓宇，人均八十', '下次少放点辣。', //
    ]),
    ...talk(DateTime(2026, 12, 27, 22), ['论文开题过了，老师让我改两处', '太好了，哪两处？', '摘要和参考文献', '那不难。']),
    for (var i = 0; i < 20; i++)
      ...talk(DateTime(2026, 12, 28, 9, i * 4), ['在写第${i + 1}段代码', '嗯，慢慢来。']),
  ];
}

void main() {
  setUp(() => HttpOverrides.global = null);

  test('probe', () async {
    final keys =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final quota = FreeQuota(keys);
    DeepSeekApi first(ModelRole role, List<LlmProvider> order) {
      final provider = order.firstWhere(
          (p) => ApiKeys(keys).has(p.vendor) && quota.isFree(p.id));
      return DeepSeekApi(
          apiKey: ApiKeys(keys).read(role, provider.vendor),
          provider: provider,
          maxRetries: 1);
    }

    final chat = first(ModelRole.chat, LlmProvider.autoChat);
    final vision = first(ModelRole.vision, LlmProvider.autoVision);
    print('## 对话 ${chat.provider.id}，识图 ${vision.provider.id}');
    final storage = MemoryStorage()..messages.addAll(_history());
    final her = PresetCharacters.getPresets().first;
    storage.characters[her.id] = her;
    final controller = CompanionController(
        bridge: FakeBridge(),
        storage: storage,
        apiOf: () => chat,
        autoPlayOf: () => false,
        clock: () => _now);
    await controller.start();
    final table = controller.timetable;
    await table.save(Timetable(
        firstMonday: DateTime(2026, 9, 7),
        courses: const [
          Course(id: 'a', name: '高等数学', weekday: 2, from: 1, to: 2, room: '教3-201'),
          Course(id: 'b', name: '大学物理', weekday: 4, from: 3, to: 4, room: '教1-105'),
        ]));
    await table.addHomework('大物实验报告', DateTime(2026, 12, 30, 23, 59));
    // 只告诉过别的角色的
    final other = PresetCharacters.getPresets()[1];
    storage.characters[other.id] = other;
    await controller.memory.remember(other.id, '我不吃香菜，也不能吃海鲜');
    await controller.memory.remember(other.id, '我在读大三，学自动化');

    Future<void> say(String text) async {
      final watch = Stopwatch()..start();
      final ready = await controller.prepareChat(text, her.id);
      final prepared = watch.elapsedMilliseconds;
      final said = await chat.sendMessage(
          character: her,
          history: storage.getMessages(her.id),
          userMessage: text,
          additionalSystemPrompt: ready.context);
      print('## $text ｜ 准备$prepared毫秒 '
          '${ready.context!.contains('以前聊天的原话') ? '翻到了' : ready.context!.contains('=== 以前的聊天') ? '没翻到' : ''}'
          ' ｜ ${said['tool'] ?? ''} ｜ ${said['reply']}');
    }

    await Future.wait([
      for (final text in [
        '上次你推荐的那部电影叫什么来着',
        '我之前说毛肚好吃的那家火锅店叫什么',
        '昨天老师让我改哪两处来着',
        '你还记得我上次去看的演唱会是谁的吗',
        '今天好累啊',
        '明天有什么课',
        '周四有课吗，在哪上',
        '英语作文周五中午十二点前交',
        '大物实验报告交了',
        '有个高数作业要交',
        '周末去哪玩，你给个推荐',
        '今天我们聊点什么',
        '晚上想吃火锅，帮我想想点什么菜，顺便说说我有啥不能吃的',
        '你知道我学什么专业吗',
        '高数作业1月8号交',
      ])
        say(text)
    ]);

    Future<void> read(String how, Future<String> asked) async {
      final watch = Stopwatch()..start();
      final courses = TimetableImport.fromModel(await asked);
      print('## $how：${courses.length} 节，${watch.elapsedMilliseconds} 毫秒');
      for (final c in courses) {
        print('##   周${c.weekday} ${c.from}-${c.to} ${c.name}｜${c.room}｜${Timetable.weeksText(c.weeks)}');
      }
    }

    const image = String.fromEnvironment('IMAGE');
    final spare = LlmProvider.autoVision
        .where((p) =>
            p.id != vision.provider.id &&
            ApiKeys(keys).has(p.vendor) &&
            quota.isFree(p.id))
        .firstOrNull;
    final second = spare == null
        ? null
        : DeepSeekApi(
            apiKey: ApiKeys(keys).read(ModelRole.vision, spare.vendor),
            provider: spare,
            maxRetries: 1);
    await Future.wait([
      read(
          '粘贴的文字',
          chat.completeText(messages: [
            {'role': 'system', 'content': TimetableImport.system},
            {
              'role': 'user',
              'content': '下面是我的课程表。${TimetableImport.ask}\n\n'
                  '节次\t星期一\t星期二\t星期三\n'
                  '1-2节\t高等数学 1-16周 教3-201 张三\t\t大学英语 1-8周 教2-101；形势与政策 9-12周 教2-101\n'
                  '3-4节\t\t大学物理 1-15周(单) 教1-105\t'
            },
          ], maxTokens: 4000, temperature: 0, json: true)),
      if (image.isNotEmpty)
        for (final api in [vision, if (second != null) second])
        read(
            '截图 ${api.provider.id}',
            api.readImage(File(image).readAsBytesSync(),
                system: TimetableImport.system,
                ask: '这是我的课程表。${TimetableImport.ask}')),
    ]);
    controller.dispose();
    chat.dispose();
    vision.dispose();
    second?.dispose();
    await keys.dispose();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
