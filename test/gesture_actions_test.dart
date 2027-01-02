import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 不在 gesture-library.js 里的动作名：只说话，和带情绪的待机动作文件。
const _vrmaActions = {'talk', 'happy', 'sad'};

/// gesture-library.js 里的动作：真人动作捕捉片段（M）。代码现算的动作（G）已经删掉。
Set<String> _gestureNames() {
  final js = File('assets/web/js/gesture-library.js').readAsStringSync();
  return RegExp(r'^  [GM]\.(\w+) = \{', multiLine: true)
      .allMatches(js)
      .map((m) => m.group(1)!)
      .toSet();
}

/// 真人动作捕捉片段用到的动作文件
Set<String> _mocapFiles() {
  final js = File('assets/web/js/gesture-library.js').readAsStringSync();
  return RegExp(r"^  M\.\w+ = \{file: '([^']+)'", multiLine: true)
      .allMatches(js)
      .map((m) => m.group(1)!)
      .toSet();
}

void main() {
  test('Dart 能接受的动作和 gesture-library.js 里定义的一一对应', () {
    final gestures = _gestureNames();
    expect(gestures.length, greaterThanOrEqualTo(18));
    expect(DeepSeekApi.allowedActions.difference(_vrmaActions), gestures);
  });

  test('温念性子文静，提示词里不给她列举手欢呼', () {
    for (final c in PresetCharacters.getPresets()) {
      expect(c.buildSystemPrompt().contains('cheer'), c.name != '治愈邻家',
          reason: c.name);
    }
  });

  test('代码现算的动作全删了：动作库、提示词、待机小动作里都不再有', () {
    final js = File('assets/web/js/gesture-library.js').readAsStringSync();
    expect(js, isNot(contains(RegExp(r'^  G\.', multiLine: true))));
    expect(js, isNot(contains('buildClip(')));
    final prompt = PresetCharacters.getPresets().first.buildSystemPrompt();
    final presence = File('assets/web/js/presence.js').readAsStringSync();
    for (final gone in [
      'tilt_head', 'thumbs_up', 'finger_heart', 'pat_chest', 'stretch',
      'rub_eyes', 'wag_finger', 'beckon', 'hands_on_hips', 'cross_arms',
      'huff', 'sigh', 'facepalm', 'tuck_hair', 'poke_cheek', 'lean_in',
      'sleepy', 'excited', 'shh', 'please',
    ]) {
      expect(DeepSeekApi.allowedActions, isNot(contains(gone)), reason: gone);
      expect(prompt, isNot(contains(' $gone ')), reason: gone);
      expect(presence, isNot(contains("'g:$gone'")), reason: gone);
    }
  });

  test('真人动作用到的文件都在 assets/animations 里，也都会复制给页面', () {
    final files = _mocapFiles();
    expect(files.length, greaterThanOrEqualTo(15));
    final copied =
        File('lib/presentation/widgets/avatar_display.dart').readAsStringSync();
    for (final file in files) {
      expect(File('assets/animations/$file').existsSync(), isTrue, reason: file);
      expect(copied, contains("'$file'"), reason: file);
    }
  });

  test('提示词把每个动作都告诉了模型', () {
    final prompt = PresetCharacters.getPresets().first.buildSystemPrompt();
    // clapping、shake_head 是 clap、refuse 的别名（模型偶尔会这么写），提示词里不用列
    for (final name in _gestureNames().difference({'clapping', 'shake_head'})) {
      expect(prompt, contains(name), reason: name);
    }
  });

  group('模型漏给动作时按意思补', () {
    Future<String?> actionFor(String userMessage, String reply,
        {String action = 'talk'}) async {
      final api = DeepSeekApi(
          apiKey: 'test',
          maxRetries: 1,
          client: MockClient((request) async => http.Response.bytes(
              utf8.encode(jsonEncode({
                'choices': [
                  {
                    'message': {
                      'content': jsonEncode({
                        'emotion': 'neutral',
                        'action': action,
                        'reply': reply,
                      })
                    }
                  }
                ]
              })),
              200)));
      final result = await api.sendMessage(
          character: PresetCharacters.getPresets().first,
          history: const [],
          userMessage: userMessage);
      return result['action'];
    }

    test('你让她做的动作', () async {
      expect(await actionFor('给我敬个礼', '好啦。'), 'salute');
      // 删掉的动作说了也不硬凑一个
      expect(await actionFor('给我比个心', '好啦。'), 'talk');
      expect(await actionFor('鞠个躬看看', '……这样？'), 'bow');
      expect(await actionFor('点点头', '嗯。'), 'nod');
    });

    test('她自己话里意思很明确的', () async {
      expect(await actionFor('这题好难', '让我想想，先看第二步。'), 'think');
      expect(await actionFor('明天要面试', '加油，你准备得够多了。'), 'cheer');
      expect(await actionFor('我要睡了', '晚安，明天见。'), 'wave_bye');
    });

    test('模型给了的动作照用，给了不认识的退回 talk', () async {
      expect(await actionFor('在干嘛', '在看书。', action: 'shrug'), 'shrug');
      // 删掉的动作名当作只说话
      expect(await actionFor('在干嘛', '在看书。', action: 'tilt_head'), 'talk');
      expect(await actionFor('在干嘛', '在看书。', action: 'backflip'), 'talk');
    });

    test('没有明确意思就不硬加动作', () async {
      expect(await actionFor('在干嘛', '在看书。'), 'talk');
    });
  });
}
