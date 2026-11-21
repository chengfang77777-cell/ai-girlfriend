// 人设对比探针：7 个预设角色各收同一组话，打印她们的回复（真实接口，不写聊天记录）。
// 用来对比改人设提示词前后有没有“人机味”。密钥从应用设置文件的临时副本里读（不打印）。
//
//   flutter test tool/persona_probe_test.dart \
//     --dart-define=DATA_PATH=<“文档”目录> --dart-define=OUT=<输出文件>
//     [--dart-define=ONLY=preset_06]
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _BoxStorage implements StorageService {
  _BoxStorage(this.box);
  final Box<dynamic> box;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      box.get(key) as T? ?? defaultValue;

  @override
  Future<void> setSetting(String key, dynamic value) => box.put(key, value);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _situation = '=== 此刻的情况（只有你知道，不要照着念出来）===\n'
    '现在是 11月13日 星期四 21:47。\n可以自然地结合这些情况说话。';

/// 单轮的话：覆盖日常、情绪低落、吃醋、求助、道别这些最容易露出“客服腔”的场合。
const _lines = [
  '在干嘛呢',
  '今天上班被领导当着全组的面骂了',
  '我今晚不想吃饭了',
  '你觉得我是不是挺没用的',
  '刚跟同事吃完火锅，有个女同事说话挺有意思的',
  '推荐个电影呗',
  '哈哈哈今天发工资了',
  '困了，晚安',
];

/// 带一点上文的一轮：看她接话自不自然、会不会复读。
final _withHistory = <(List<Message>, String)>[
  (
    [
      Message(
          id: 'u1',
          characterId: 'c',
          role: 'user',
          content: '我周末想去爬山',
          timestamp: DateTime(2026, 11, 13, 21, 40)),
      Message(
          id: 'a1',
          characterId: 'c',
          role: 'assistant',
          content: '爬哪座？别又爬到一半喊累。',
          timestamp: DateTime(2026, 11, 13, 21, 40)),
    ],
    '还没想好，你想去吗',
  ),
];

void main() {
  test('persona probe', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    const outPath = String.fromEnvironment('OUT');
    const only = String.fromEnvironment('ONLY');
    final temp = await Directory.systemTemp.createTemp('persona_probe_');
    await File('$dataPath/settings.hive').copy('${temp.path}/settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    final keys = ApiKeys(_BoxStorage(box));
    final out = StringBuffer();
    void log(String line) {
      print(line);
      out.writeln(line);
    }

    try {
      final api = DeepSeekApi(
          apiKey: keys.resolve(ModelRole.chat, 'deepseek').key,
          provider: LlmProvider.deepseek,
          maxRetries: 2);
      for (final character in PresetCharacters.getPresets()) {
        if (only.isNotEmpty && character.id != only) continue;
        log('==== ${character.name}（${character.id}）');
        Future<void> one(List<Message> history, String text) async {
          try {
            final reply = await api.sendMessage(
              character: character,
              history: history,
              userMessage: text,
              additionalSystemPrompt: _situation,
            );
            log('我：$text\n她：${reply['reply']}  '
                '[${reply['emotion']} / ${reply['action']}]');
          } catch (error) {
            log('我：$text\n她：（出错 $error）');
          }
        }

        await Future.wait([for (final text in _lines) one(const [], text)]);
        for (final (history, text) in _withHistory) {
          await one(history, text);
        }
      }
      api.dispose();
    } finally {
      await box.close();
      await Hive.close();
      await temp.delete(recursive: true);
      if (outPath.isNotEmpty) File(outPath).writeAsStringSync(out.toString());
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}
