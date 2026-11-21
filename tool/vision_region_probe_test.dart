// “问到屏幕上某块地方”的真实接口对比（用合成的截图，不截你的屏幕）：
//   * 旧：1280 宽截图 + 不加说明，语言模型按平时的短回复回答；
//   * 新（同一个模型）：按模型上限截的高清图 + 这一轮的“在问屏幕”说明；
//   * 新（分开的识图模型）：豆包 2.1-lite 带着原话看原分辨率图，回答交给语言模型。
// 密钥从应用设置文件的临时副本里读（不改动原文件、不打印）。
//
//   flutter test tool/vision_region_probe_test.dart \
//     --dart-define=DATA_PATH=<“文档”目录> --dart-define=SHOTS=<截图目录>
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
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
    '现在是 11月13日 星期四 21:47。\n'
    '我开了「工作陪伴」：你在旁边安静地陪我工作，能看到我的屏幕。';

const _questions = [
  '右下角弹出来的通知写的什么',
  '终端里那个红色报错是什么意思',
  '左边代码第12行写的什么',
  '任务栏右边显示几点了，电量多少',
];

/// 字很小（11~12 像素）的地方：旧的 1280 宽截图上只有 6 像素高。
const _hardQuestions = [
  '代码下面那条蓝色状态栏写的第几行第几列、什么编码、几个警告',
  '浏览器里播放列表标题下面那行小字写的什么',
];

void main() {
  test('vision region probe', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    const shots = String.fromEnvironment('SHOTS');
    final small = File('$shots/screen_1280.jpg').readAsBytesSync();
    final capped = File('$shots/screen_ds.jpg').readAsBytesSync();
    final full = File('$shots/screen_full.jpg').readAsBytesSync();
    final temp = await Directory.systemTemp.createTemp('vision_region_probe_');
    await File('$dataPath/settings.hive').copy('${temp.path}/settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    final keys = ApiKeys(_BoxStorage(box));
    final character = PresetCharacters.getPresets().first;
    try {
      final deepseek = DeepSeekApi(
          apiKey: keys.resolve(ModelRole.chat, 'deepseek').key,
          provider: LlmProvider.deepseek,
          maxRetries: 1);
      final ark = DeepSeekApi(
          apiKey: keys.resolve(ModelRole.vision, 'ark').key,
          provider: LlmProvider.arkLite,
          maxRetries: 1);
      Future<String> ask(String question, List<int> image, String extra) async {
        final watch = Stopwatch()..start();
        try {
          final reply = await deepseek.sendMessage(
            character: character,
            history: const [],
            userMessage: question,
            additionalSystemPrompt:
                extra.isEmpty ? _situation : '$_situation\n\n$extra',
            imageJpeg: image.isEmpty ? null : Uint8List.fromList(image),
          );
          return '${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s '
              '${reply['reply']}';
        } catch (error) {
          return '出错 $error';
        }
      }

      const only = String.fromEnvironment('ONLY');
      for (final question in only == 'hard' ? _hardQuestions : [..._questions, ..._hardQuestions]) {
        print('==== $question');
        print('[旧 1280 宽] ${await ask(question, small, '')}');
        print('[新 同模型 ${DeepSeekApi.jpegSize(capped)}] '
            '${await ask(question, capped, CompanionController.askScreenWithImage)}');
        final watch = Stopwatch()..start();
        String? answer;
        try {
          answer = await ark.lookCloser(full,
              question: question, hint: 'VS Code · player.js');
        } catch (error) {
          print('[新 分开 识图] 出错 $error');
        }
        print('[新 分开 识图 ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)}s] $answer');
        if (answer != null) {
          print('[新 分开 她说] ${await ask(question, const [], CompanionController.askScreenLooked(answer))}');
        }
      }
      deepseek.dispose();
      ark.dispose();
    } finally {
      await box.close();
      await Hive.close();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
