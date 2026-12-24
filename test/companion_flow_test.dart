import 'dart:async';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/ahead_reply.dart';
import 'package:ai_girlfriend/domain/companion/companion_mode.dart';
import 'package:ai_girlfriend/domain/companion/scene_tone.dart';
import 'package:ai_girlfriend/domain/companion/work_rhythm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('先想着的回复', () {
    late void Function(String) write;
    late void Function(String?, String?) meta;
    late CancelToken token;
    late Completer<Map<String, String>> done;

    AheadReply begin(String text) {
      done = Completer();
      return AheadReply(text)
        ..start((onDelta, onMeta, cancel) {
          write = onDelta;
          meta = onMeta;
          token = cancel;
          return done.future;
        });
    }

    test('攒着的字一次交出，后面的接着给，一个字不丢不重', () async {
      final ahead = begin('晚上吃什么');
      meta('happy', 'talk');
      write('火锅');
      final got = <String>[];
      final metas = <String?>[];
      final result = ahead.attach(
          onDelta: got.add, onMeta: (emotion, _) => metas.add(emotion));
      expect(got, ['火锅']);
      expect(metas, ['happy']);
      write('吧。');
      done.complete({'reply': '火锅吧。'});
      expect((await result)['reply'], '火锅吧。');
      expect(got.join(), '火锅吧。');
    });

    test('只差标点和空格算同一句，多一个字就不算', () {
      final ahead = begin('晚上吃什么');
      expect(ahead.matches('晚上，吃什么？'), isTrue);
      expect(ahead.matches('晚上吃什么呢'), isFalse);
      expect(ahead.matches('晚上不吃什么'), isFalse);
    });

    test('扔掉时会停掉请求，出错也不会冒出来', () async {
      begin('算了').cancel();
      expect(token.isCancelled, isTrue);
      done.completeError(const CancelledException());
      await pumpEventQueue();
    });
  });

  group('工作节奏', () {
    late WorkRhythm rhythm;
    late DateTime now;
    setUp(() {
      rhythm = WorkRhythm();
      now = DateTime(2026, 12, 24, 15);
    });

    /// 每 5 秒看一次，看 [span] 这么久，返回这期间出现的时刻。
    List<WorkMoment> watch(Duration span, String text,
        {int idle = 3, String process = 'code.exe'}) {
      final found = <WorkMoment>[];
      for (var s = 0; s < span.inSeconds; s += 5) {
        now = now.add(const Duration(seconds: 5));
        final moment = rhythm.update(
            now: now, process: process, idleSeconds: idle, text: text);
        if (moment != null) found.add(moment);
      }
      return found;
    }

    const error = 'File "train.py", line 42\nRuntimeError: shapes do not match';

    test('同一个报错盯够四分钟才算卡住，只说一次；解决了替你高兴一次', () {
      expect(watch(const Duration(minutes: 3), error), isEmpty);
      expect(watch(const Duration(minutes: 10), error), [WorkMoment.stuck]);
      expect(rhythm.problem, contains('RuntimeError'));
      expect(watch(const Duration(minutes: 1), 'epoch 1 loss 0.31'),
          [WorkMoment.solved]);
      expect(rhythm.problem, isEmpty);
    });

    test('行号变了还是同一个报错；一闪而过的报错不算', () {
      expect(
          [
            ...watch(const Duration(minutes: 2), 'TypeError: bad arg at 12'),
            ...watch(const Duration(minutes: 3), 'TypeError: bad arg at 97'),
          ],
          [WorkMoment.stuck]);
      rhythm.clear();
      watch(const Duration(seconds: 30), error);
      expect(watch(const Duration(minutes: 1), '通过'), isEmpty);
    });

    test('切到别的软件、读不到文字，不当作解决了', () {
      watch(const Duration(minutes: 3), error);
      expect(
          watch(const Duration(minutes: 2), '微信', process: 'weixin.exe'),
          isEmpty);
      expect(watch(const Duration(minutes: 1), ''), isEmpty);
      expect(rhythm.problem, isNotEmpty);
    });

    test('正常的代码和文字里提到错误不算报错', () {
      for (final text in [
        '这一章讲误差分析，error 的来源有三种',
        'if (value == null) return;',
        '0 errors, 2 warnings',
      ]) {
        expect(WorkRhythm.problemIn(text), isEmpty, reason: text);
      }
    });

    test('一口气忙了很久停下来说一次；人走开了不说', () {
      expect(watch(const Duration(minutes: 26), '代码'), isEmpty);
      expect(watch(const Duration(seconds: 30), '代码', idle: 45),
          [WorkMoment.breather]);
      expect(watch(const Duration(minutes: 5), '代码'), isEmpty);
      rhythm.clear();
      watch(const Duration(minutes: 26), '代码');
      expect(watch(const Duration(seconds: 5), '代码', idle: 600), isEmpty);
    });
  });

  test('每个预设角色在四种场合都有自己的口吻；聊天不加，自建角色只给通用的', () {
    final presets = PresetCharacters.getPresets();
    final all = {
      for (final c in presets)
        for (final scene in TalkScene.values) SceneTone.describe(c.id, scene)
    };
    expect(all, hasLength(presets.length * TalkScene.values.length));
    expect(SceneTone.of(CompanionMode.chat), isNull);
    expect(SceneTone.describe('mine', TalkScene.work), contains('保持你自己的称呼'));
  });
}
