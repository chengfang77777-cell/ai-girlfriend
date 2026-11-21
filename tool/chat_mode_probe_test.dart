// 退出游戏陪伴后的探针：拿真实聊天记录（临时副本）回到某个时刻，在普通聊天下让她主动开口、
// 回一句“哈喽”，看会不会又说起游戏画面。密钥从设置文件的临时副本里读（不打印）。
//
//   flutter test tool/chat_mode_probe_test.dart \
//     --dart-define=DATA_PATH=<“文档”目录> --dart-define=OUT=<输出文件>
//     [--dart-define=AT=2026-11-13T14:47:50] [--dart-define=CHAR=preset_01]
import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/memory_service.dart';
import 'package:ai_girlfriend/domain/companion/proactive_policy.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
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
  Future<void> setSetting(String key, dynamic value) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

void main() {
  test('chat mode probe', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    const outPath = String.fromEnvironment('OUT');
    const atText = String.fromEnvironment('AT', defaultValue: '2026-11-13T14:47:50');
    const characterId = String.fromEnvironment('CHAR', defaultValue: 'preset_01');
    final at = DateTime.parse(atText);
    final temp = await Directory.systemTemp.createTemp('chat_mode_probe_');
    for (final name in ['settings', 'messages']) {
      await File('$dataPath/$name.hive').copy('${temp.path}/$name.hive');
    }
    Hive.init(temp.path);
    Hive.registerAdapter(MessageAdapter());
    final settings = await Hive.openBox<dynamic>(AppConstants.settingsBox);
    final messagesBox = await Hive.openBox<Message>(AppConstants.messagesBox);
    final out = StringBuffer();
    void log(String line) {
      print(line);
      out.writeln(line);
    }

    try {
      final storage = _BoxStorage(settings);
      final history = messagesBox.values
          .where((m) => m.characterId == characterId && m.timestamp.isBefore(at))
          .toList()
        ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
      final character = PresetCharacters.getPresets()
          .firstWhere((c) => c.id == characterId);
      final remembered = MemoryService(storage).render(characterId);

      // 和 CompanionController.buildSituation 在普通聊天下拼出来的一样
      String situation({required bool fixed}) {
        final b = StringBuffer()
          ..writeln('=== 此刻的情况（只有你知道，不要照着念出来）===')
          ..writeln('现在是 ${at.month}月${at.day}日 星期${_weekdays[at.weekday - 1]} '
              '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}。');
        if (fixed) {
          final gap = at.difference(history.last.timestamp);
          if (gap >= DeepSeekApi.quietGap) {
            b.writeln('我们上一次说话是${DeepSeekApi.gapText(gap)}前。');
          }
          b.writeln(CompanionController.notWatchingNote);
        }
        if (remembered.isNotEmpty) {
          b
            ..writeln()
            ..writeln(remembered);
        }
        b.write('可以自然地结合这些情况说话。');
        return b.toString();
      }

      final api = DeepSeekApi(
          apiKey: ApiKeys(storage).resolve(ModelRole.chat, 'deepseek').key,
          provider: LlmProvider.deepseek,
          maxRetries: 2);
      final reason = ProactivePolicy.reasonText(
          ProactiveTrigger.silence, ScreenMode.normal);
      log('历史 ${history.length} 条，最后一条 ${history.last.timestamp}');
      for (final fixed in [false, true]) {
        log('==== ${fixed ? '改后' : '改前（近似：不带看不到屏幕的说明，主动开口仍按能看屏幕的要求）'}');
        final results = await Future.wait([
          for (var i = 0; i < 6; i++)
            api
                .proactiveMessage(
                    character: character,
                    history: history,
                    situation: situation(fixed: fixed),
                    reason: reason,
                    seesScreen: !fixed)
                .then((r) => '主动开口：${r['speak'] == 'true' ? r['reply'] : '（不说话）'}')
                .catchError((Object e) => '主动开口：（出错 $e）'),
          for (var i = 0; i < 3; i++)
            api
                .sendMessage(
                    character: character,
                    history: history,
                    userMessage: '哈喽',
                    additionalSystemPrompt: situation(fixed: fixed))
                .then((r) => '我：哈喽 → 她：${r['reply']}')
                .catchError((Object e) => '我：哈喽 → （出错 $e）'),
        ]);
        results.forEach(log);
      }
      api.dispose();
    } finally {
      await settings.close();
      await messagesBox.close();
      await Hive.close();
      await temp.delete(recursive: true);
      if (outPath.isNotEmpty) File(outPath).writeAsStringSync(out.toString());
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
