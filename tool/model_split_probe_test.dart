// 用真实接口验证“语言模型 / 识图模型分开”这条链路（走应用自己的代码，不启动界面）：
//   * 每个识图模型：按应用里的写法看一张图，一句话记录和细看各一次，量耗时；
//   * 每个语言模型：按应用里的写法流式聊一句，量首字时间，确认 JSON 回复能解析。
//
// 密钥从应用设置文件的临时副本里读（不改动原文件、不打印）。图片用测试图，
// 不截真实屏幕。
//
//   flutter test tool/model_split_probe_test.dart \
//     --dart-define=DATA_PATH=<“文档”目录> --dart-define=IMAGES=<放 jpg 的目录>
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

/// 只读设置的存储：够 ApiKeys 用。
class _BoxStorage implements StorageService {
  _BoxStorage(this.box);
  final Box<dynamic> box;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      box.get(key) as T? ?? defaultValue;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('real APIs: split chat / vision models', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    const imagesPath = String.fromEnvironment('IMAGES');
    final temp = await Directory.systemTemp.createTemp('model_split_probe_');
    await File('$dataPath/settings.hive').copy('${temp.path}/settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    final keys = ApiKeys(_BoxStorage(box));
    try {
      final images = Directory(imagesPath)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('.jpg'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      final jpegs = <String, Uint8List>{
        for (final file in images)
          file.uri.pathSegments.last: file.readAsBytesSync(),
      };

      print('==== 识图模型（应用里的 describeScreen）');
      for (final provider in LlmProvider.visionModels) {
        final resolved = keys.resolve(ModelRole.vision, provider.vendor);
        if (resolved.isEmpty) {
          print('${provider.name}: 没有密钥，跳过');
          continue;
        }
        final api =
            DeepSeekApi(apiKey: resolved.key, provider: provider, maxRetries: 1);
        for (final entry in jpegs.entries) {
          for (final detailed in [false, true]) {
            final watch = Stopwatch()..start();
            try {
              final note = await api.describeScreen(entry.value,
                  hint: entry.key.split('.').first, detailed: detailed);
              print('${provider.name} | ${entry.key} | '
                  '${detailed ? '细看' : '一句'} | '
                  '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(2)}s | '
                  '${note?.length} 字 | $note');
            } catch (error) {
              print('${provider.name} | ${entry.key} | 出错 | '
                  '${'$error'.replaceAll('\n', ' ')}');
            }
          }
        }
        api.dispose();
      }

      print('==== 语言模型（应用里的 sendMessage，流式）');
      final character = PresetCharacters.getPresets().first;
      for (final provider in LlmProvider.chatModels) {
        final resolved = keys.resolve(ModelRole.chat, provider.vendor);
        if (resolved.isEmpty) {
          print('${provider.name}: 没有密钥，跳过');
          continue;
        }
        final api =
            DeepSeekApi(apiKey: resolved.key, provider: provider, maxRetries: 1);
        for (final text in ['今天加班到十点，刚到家，好累啊。', '给我讲个小笑话吧。']) {
          final watch = Stopwatch()..start();
          int? first;
          try {
            final result = await api.sendMessage(
              character: character,
              history: const [],
              userMessage: text,
              additionalSystemPrompt: '我开了「游戏陪伴」。你能看到我的电脑屏幕。'
                  '我最近在做的事：Dota 2：莉娜 9 级，血量 771/840，刚拿下双杀，比分 2:0。',
              onReplyDelta: (_) => first ??= watch.elapsedMilliseconds,
            );
            print('${provider.name} | 首字 ${first == null ? '-' : (first! / 1000).toStringAsFixed(2)}s | '
                '共 ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(2)}s | '
                '${result['emotion']}/${result['action']} | ${result['reply']}');
          } catch (error) {
            print('${provider.name} | 出错 | ${'$error'.replaceAll('\n', ' ')}');
          }
        }
        api.dispose();
      }
    } finally {
      await box.close();
      await Hive.close();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
