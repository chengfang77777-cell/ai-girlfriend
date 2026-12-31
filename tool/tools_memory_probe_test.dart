// 她答应的事有没有真的去做、记忆多了还能不能整理（真实接口，不启动界面，不碰聊天记录；对话是编的）。
//
//   flutter test tool/tools_memory_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
//     [--dart-define=PART=tools|memory|remind|recover]
//
// tools：说“十分钟后叫我”这类话，看模型给的工具参数能不能通过校验。
// remind：到点时她说的那句有没有说清是什么事。
// recover：她嘴上答应了没带动作时，补查的那一次对不对。
// memory：先放 45 条事实和一批新对话，整理一次，看有没有更新、旧的事实丢了几条。
// 密钥从设置的临时副本里读，不打印。用的是免费额度。
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/free_quota.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/domain/companion/reminder_service.dart';
import 'package:ai_girlfriend/models/character_names.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'key_storage.dart';

const _part = String.fromEnvironment('PART');

const _asks = [
  '十分钟后叫我关火',
  '定个25分钟的番茄钟',
  '今晚九点半提醒我吃药',
  '明天下午三点提醒我交作业',
  '两个小时后提醒我收衣服',
  '放点雨声吧',
  '把雨声关了',
  '我要开始写代码了，切到工作陪伴',
  '陪我看剧吧，切到看剧模式',
  '换个星空的背景',
  '今天好累啊',
  '外面下雨了，雨声好大',
  '我妈让我明天给她打个电话',
  '最近工作好烦',
  '帮我打开微信',
];

String _situation(DateTime now) => '=== 此刻的情况（只有你知道，不要照着念出来）===\n'
    '现在是 ${now.year}年${now.month}月${now.day}日 星期${'一二三四五六日'[now.weekday - 1]} '
    '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}。\n'
    '你现在看不到我的电脑屏幕。\n可以自然地结合这些情况说话。';

Future<List<DeepSeekApi>> _models(CopiedSettings storage) async {
  final quota = FreeQuota(storage);
  return [
    for (final provider in LlmProvider.autoChat)
      if (ApiKeys(storage).has(provider.vendor) && quota.isFree(provider.id))
        DeepSeekApi(
            apiKey: ApiKeys(storage).read(ModelRole.chat, provider.vendor),
            provider: provider,
            maxRetries: 1),
  ];
}

void main() {
  setUp(() => HttpOverrides.global = null);

  test('tools', () async {
    if (_part.isNotEmpty && _part != 'tools') return;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    try {
      final character = PresetCharacters.getPresets().first;
      // 用晚上八点当“现在”，免得半夜跑的时候“今晚”有歧义
      final today = DateTime.now();
      final now = DateTime(today.year, today.month, today.day, 20);
      await Future.wait([
      for (final api in (await _models(storage)).take(2)) () async {
        for (final ask in _asks) {
          try {
            final reply = await api.sendMessage(
                character: character,
                history: const [],
                userMessage: ask,
                additionalSystemPrompt: _situation(now),
                onReplyDelta: (_) {});
            print('## ${api.provider.id} $ask → ${reply['tool'] ?? '（没有动作）'} ｜ ${reply['reply']}');
          } catch (error) {
            print('## ${api.provider.id} $ask → 出错 ${error.runtimeType}');
          }
        }
        api.dispose();
      }()]);
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('remind', () async {
    if (_part.isNotEmpty && _part != 'remind') return;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    try {
      final now = DateTime(2026, 12, 28, 21, 30);
      Reminder at(String text, {int minutes = 0, Duration ago = Duration.zero}) =>
          Reminder(
              id: text,
              text: text,
              dueMs: now.subtract(ago).millisecondsSinceEpoch,
              minutes: minutes);
      final cases = [
        at('吃药'),
        at('关火', minutes: 10),
        at('番茄钟结束', minutes: 25),
        at('交作业', ago: const Duration(hours: 3)),
      ];
      final api = (await _models(storage)).first;
      await Future.wait([
        for (final character in PresetCharacters.getPresets())
          for (final reminder in cases)
            () async {
              final watch = Stopwatch()..start();
              final said = await api.proactiveMessage(
                  character: character,
                  history: const [],
                  situation: _situation(now),
                  reason: ReminderService.reasonFor(reminder, now),
                  seesScreen: false,
                  insist: true);
              final line = said['reply'] ?? '';
              print('## ${CharacterNames.nameOf(character)} ${reminder.text} '
                  '${CompanionController.mentions(line, reminder.text) ? '说清了' : '没说清，用直白的'} '
                  '${watch.elapsedMilliseconds}ms ｜ $line');
            }()
      ]);
      api.dispose();
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('recover', () async {
    if (_part.isNotEmpty && _part != 'recover') return;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    try {
      for (final api in (await _models(storage)).take(2)) {
        final controller = CompanionController(
            bridge: const NoopDesktopBridge(),
            storage: storage,
            apiOf: () => api,
            autoPlayOf: () => false,
            clock: () => DateTime(2026, 12, 28, 20));
        await Future.wait([
          for (final (said, reply) in const [
            ('今晚九点半提醒我吃药', '好，记下了，九点半准时喊你。'),
            ('每天晚上十一点叫我睡觉', '行，到点我催你。'),
            ('换个星空的背景', '好呀，换好了。'),
            ('陪我看剧吧，切到看剧模式', '好呀，今天看什么剧？'),
            ('外面下雨了，雨声好大', '嗯，我也听到了。你带伞了吗？'),
            ('明天提醒我一下', '提醒你什么呀，几点？'),
            ('你怎么都不提醒我', '我哪知道你忘了呀。'),
          ])
            controller.recoverTool(said, reply).then((tool) =>
                print('## ${api.provider.id} $said → ${tool?.toJson() ?? '（不做）'}'))
        ]);
        controller.dispose();
        api.dispose();
      }
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('memory', () async {
    if (_part.isNotEmpty && _part != 'memory') return;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    try {
      const id = 'probe_character';
      final day = DateTime.now().subtract(const Duration(days: 3));
      const things = [
        '吃火锅', '科幻片', '夜跑', '拿铁', '机械键盘', '爬山', '周杰伦', '烤红薯', '拼图',
        '下雨天', '白色球鞋', '历史纪录片', '柠檬茶', '打羽毛球', '猫',
      ];
      const people = [
        '室友小李打呼噜', '高中同桌在成都读研', '导师姓陈，很严格', '表妹学画画', '球友阿杰打后卫',
        '爸爸在中学教物理', '妈妈爱种多肉', '奶奶住在乡下', '前台小周常帮他收快递', '学长老吴在杭州上班',
      ];
      const habits = [
        '晚上一点左右才睡', '早上只喝豆浆', '写代码时要戴耳机', '周三下午没课', '每个月回一次家',
        '出门总忘带伞', '看书喜欢折角', '一紧张就抖腿', '不坐电梯爬楼梯', '洗澡要放歌',
        '考试前要吃巧克力', '手机总静音', '记账用本子', '怕坐过山车', '冬天脚冷',
        '左手有一道疤', '近视三百度', '身高一米七八', '生日在三月', '老家在绵阳',
      ];
      final facts = [
        for (final (i, item) in [
          for (final t in things) ('喜欢$t', '喜好'),
          for (final p in people) (p, '重要的人'),
          for (final h in habits) (h, '习惯'),
        ].indexed)
          {
            'id': 'f$i',
            'text': item.$1,
            'category': item.$2,
            'created': day.millisecondsSinceEpoch,
            'pinned': false,
          }
      ];
      await storage.setSetting('companion_memory_v1:$id', {
        'summary': '两个人刚认识不久，常聊吃的和学校里的事。',
        'facts': facts,
        'events': const <Object>[],
        'diary': const <String, String>{},
        'cursor': 0,
      });
      const lines = [
        '我最近开始学吉他了', '哟，学到哪首了？', '还在按和弦，手指疼', '正常的，磨出茧就好了。',
        '我不喝拿铁了，胃不舒服', '那换成热水，别硬撑。', '我妹下周来找我玩', '那得带她吃点好的。',
        '她叫小雨，今年上大一', '记住了，小雨。', '周末想带她去爬山', '看看天气再定。',
      ];
      final start = DateTime.now().subtract(const Duration(hours: 3));
      final messages = [
        for (var i = 0; i < 36; i++)
          Message(
              id: 'm$i',
              characterId: id,
              role: i.isEven ? 'user' : 'assistant',
              content: lines[i % lines.length],
              timestamp: start.add(Duration(minutes: i))),
      ];
      final memory = MemoryService(storage);
      for (final api in (await _models(storage)).take(1)) {
        print('## ==== ${api.provider.id}');
        var raw = '';
        final updated = await memory.maybeConsolidate(
          characterId: id,
          characterName: '苏晚',
          messages: messages,
          complete: (system, user) async => raw = await api.completeText(
              messages: [
                {'role': 'system', 'content': system},
                {'role': 'user', 'content': user},
              ],
              maxTokens: 1500,
              json: true),
        );
        final after = memory.load(id);
        final kept = after.facts.where((f) => f.id.startsWith(RegExp(r'f\d+$')));
        print('## 更新成功：$updated；模型写了 ${raw.length} 字；'
            '事实 45 → ${after.facts.length}，原来的还在 ${kept.length} 条');
        print('## 摘要：${after.summary}');
        print('## 日记：${after.diary}');
        print('## 新记下：${[
          for (final f in after.facts)
            if (!f.id.startsWith(RegExp(r'f\d+$'))) f.text
        ]}');
        api.dispose();
      }
    } finally {
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
