// ignore_for_file: invalid_use_of_visible_for_testing_member
// 量千问实时语音“多久出第一声”：三条连接同时念同一句，分开记第一块声音、念白核对通过的时间，
// 用来定“同时起跑几条、等多久换备用”。顺带量豆包 3.0（只念 4 句，约 60 字免费额度）。
//
//   flutter test tool/realtime_first_sound_probe_test.dart --dart-define=DATA_PATH=<“文档”目录> [--dart-define=IDLE=1 | --dart-define=KEEP=1 | --dart-define=GAP=60 | --dart-define=RESCUE=1]
//
// 密钥从设置的临时副本里读，不打印。
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/doubao_tts3.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/qwen_realtime_tts.dart';
import 'package:ai_girlfriend/data/tts_service.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'key_storage.dart';

/// 设成 1 时改量空闲连接能留多久：同时开几条，分别空着这么多秒再念。
const _idle = String.fromEnvironment('IDLE');
const _idleSeconds = [50, 90, 150, 240, 330];

/// 空着的时候隔 60 秒发点什么，看能不能不被断开：nothing / ping（协议层）/ update（重发一次设置）
const _keep = String.fromEnvironment('KEEP');

const _lines = [
  '晚上吃火锅了呀，难怪这么开心。', '嗯，我在呢，你慢慢说。', '被老师骂了吗，过来，我听你讲。',
  '外面有点冷，记得把外套穿上。', '这道题先看边界条件，别急。', '哼，才没有在等你。',
  '茶泡好了，小心烫。', '你今天是不是又熬夜了。', '好呀，那我陪你坐一会儿。', '刚刚那一下打得真漂亮。',
  '困了就先去睡，明天再说。', '我是你的人呀，还能去哪儿。',
];

/// 设成 1 时走应用播放那一层，看主力没出声时备用能不能顶上（用一句豆包 3.0 的额度）。
const _rescue = String.fromEnvironment('RESCUE');

/// 隔这么多秒说一句，量应用自己的语音引擎多久出声。
const _gap = String.fromEnvironment('GAP');

String _s(num ms) => (ms / 1000).toStringAsFixed(2);
void _stat(String name, List<int> v) {
  v.sort();
  if (v.isEmpty) return;
  print('$name n=${v.length} 中位 ${_s(v[v.length ~/ 2])} '
      'P90 ${_s(v[(v.length * .9).floor().clamp(0, v.length - 1)])} 最慢 ${_s(v.last)}');
}

void main() {
  test('first sound', () async {
    HttpOverrides.global = null;
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final key = ApiKeys(storage).read(ModelRole.tts, 'dashscope');
    final character = PresetCharacters.getPresets().first;
    final tts = QwenRealtimeTts(storage: storage, apiKey: () => key);
    final voice = tts.cachedVoice(character) ?? tts.fallbackVoiceId;
    final opens = <int>[], raw = <int>[], ok = <int>[], two = <int>[], three = <int>[];
    var off = 0;
    final setup = {
      'type': 'session.update',
      'session': {
        'modalities': ['text', 'audio'], 'voice': voice, 'turn_detection': null,
        'max_history_turns': 1,
        'instructions': '你是一台朗读机，不是聊天对象。用户发来的每条消息都是台词稿，'
            '你要一字不差地念出来：不回答、不续写、不解释、不增删改任何一个字。语气轻柔放松，像面对面闲聊。',
      },
    };
    Future<(WebSocket, Stream<Map<String, dynamic>>)> open() async {
      final w = Stopwatch()..start();
      final ws = await WebSocket.connect(
          '${tts.wsUrl}?model=${QwenRealtimeTts.model}',
          headers: {'Authorization': 'Bearer $key'});
      final events = ws
          .where((d) => d is String)
          .map((d) => jsonDecode(d as String) as Map<String, dynamic>)
          .asBroadcastStream();
      final ready = events.firstWhere((e) => e['type'] == 'session.updated');
      ws.add(jsonEncode(setup));
      await ready.timeout(const Duration(seconds: 10));
      opens.add(w.elapsedMilliseconds);
      return (ws, events);
    }

    Future<int> read(int lane, String text,
        (WebSocket, Stream<Map<String, dynamic>>) line) async {
      final w = Stopwatch()..start(), said = StringBuffer();
      int? first, approved;
      final done = line.$2.where((e) {
        switch (e['type']) {
          case 'response.audio.delta':
            first ??= w.elapsedMilliseconds;
          case 'response.audio_transcript.delta':
            said.write(e['delta'] ?? '');
            if (approved == null &&
                QwenRealtimeTts.followsScript(text, '$said', complete: false) == true) {
              approved = w.elapsedMilliseconds;
            }
          case 'response.done':
            return true;
        }
        return e['type'] == 'error';
      }).first;
      line.$1.add(jsonEncode({
        'type': 'conversation.item.create',
        'item': {'type': 'message', 'role': 'user',
          'content': [{'type': 'input_text', 'text': '【台词稿】$text'}]},
      }));
      line.$1.add(jsonEncode({'type': 'response.create'}));
      await done.timeout(const Duration(seconds: 15));
      if (first == null || approved == null) {
        off++;
        return 99999;
      }
      raw.add(first!);
      final out = first! > approved! ? first! : approved!;
      ok.add(out);
      return out;
    }

    try {
      if (_rescue.isNotEmpty) {
        final spare = DoubaoTts3(
            storage: storage,
            apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'doubao_speech'));
        for (final wait in [30, 2200]) {
          final w = Stopwatch()..start();
          int? first;
          var bytes = 0;
          final notifier = VoiceNotifier(TtsService(), tts)
            ..fallbackEngines = (() => [spare])
            ..patienceOf = ((_) => Duration(milliseconds: wait))
            ..onEngineUsed = ((id, chars, error) => print('  $id 送了 $chars 字，出错：$error'))
            ..onTtsError = ((message) => print('  提示：$message'))
            ..streamSender = (audio, {format = 'mp3', sampleRate = 24000}) async {
              await for (final chunk in audio) {
                first ??= w.elapsedMilliseconds;
                bytes += chunk.length;
              }
              print('  $format $sampleRate，$bytes 字节');
            };
          final feed = notifier.beginSpeech(character)!
            ..add(_lines[3])
            ..finish();
          await feed.done;
          print('$wait 毫秒后叫备用：${_s(first ?? -1)} 秒出声');
          notifier.dispose();
        }
        return;
      }
      if (_gap.isNotEmpty) {
        // 用应用自己的那套（两条连接同时念、空着时保活）：每隔一会儿说一句
        for (var i = 0; i < 5; i++) {
          if (i > 0) await Future<void>.delayed(Duration(seconds: int.parse(_gap)));
          final w = Stopwatch()..start();
          final session = await tts.start(character: character, voice: voice);
          session.audio.listen((_) {}, onError: (Object _) {});
          session
            ..addText(_lines[i])
            ..finish();
          await session.ready;
          print('${i == 0 ? '头一句（要新建连接）' : '隔 $_gap 秒'}：${_s(w.elapsedMilliseconds)} 秒出声');
        }
        return;
      }
      if (_keep.isNotEmpty) {
        await Future.wait([
          for (final (way, seconds) in [('ping', 200), ('update', 200), ('update', 400)])
            () async {
              final w = Stopwatch()..start();
              final line = await open();
              int? closedAt;
              unawaited(line.$1.done.then((_) => closedAt ??= w.elapsed.inSeconds));
              if (way == 'ping') line.$1.pingInterval = const Duration(seconds: 30);
              for (var t = 0; t < seconds && closedAt == null; t += 20) {
                await Future<void>.delayed(const Duration(seconds: 20));
                if (way == 'update' && t % 60 == 40) line.$1.add(jsonEncode(setup));
              }
              if (closedAt != null) {
                print('$way：第 $closedAt 秒被断开');
                return;
              }
              try {
                print('$way 空 $seconds 秒：还能用，${_s(await read(0, _lines[0], line))} 秒出声');
              } catch (e) {
                print('$way 空 $seconds 秒：念不出来 ${e.runtimeType}');
              }
              await line.$1.close();
            }()
        ]);
        return;
      }
      if (_idle.isNotEmpty) {
        await Future.wait([
          for (final seconds in _idleSeconds)
            () async {
              final w = Stopwatch()..start();
              final line = await open();
              int? closedAt;
              unawaited(line.$1.done.then((_) => closedAt ??= w.elapsed.inSeconds));
              await Future<void>.delayed(Duration(seconds: seconds));
              if (closedAt != null) {
                print('空 $seconds 秒：第 $closedAt 秒就被断开了（${line.$1.closeCode} ${line.$1.closeReason}）');
                return;
              }
              try {
                print('空 $seconds 秒：还能用，${_s(await read(0, _lines[0], line))} 秒出声');
              } catch (e) {
                print('空 $seconds 秒：念不出来 ${e.runtimeType}');
              }
              await line.$1.close();
            }()
        ]);
        _stat('建连接', opens);
        return;
      }
      final lanes = await Future.wait([open(), open(), open()]);
      for (final text in _lines) {
        final t = await Future.wait([for (var i = 0; i < 3; i++) read(i, text, lanes[i])]);
        two.add(t[0] < t[1] ? t[0] : t[1]);
        three.add([...t].reduce((a, b) => a < b ? a : b));
        print(t.map(_s).join('  '));
      }
      for (final l in lanes) {
        unawaited(l.$1.close());
      }
      _stat('建连接', opens);
      _stat('第一块声音', raw);
      _stat('核对通过（单条）', ok);
      _stat('两条取快', two);
      _stat('三条取快', three);
      print('没照念 $off / ${_lines.length * 3}');
      final db = DoubaoTts3(
          storage: storage,
          apiKey: () => ApiKeys(storage).read(ModelRole.tts, 'doubao_speech'));
      final d = <int>[];
      if (db.available) {
        for (final text in _lines.take(4)) {
          final w = Stopwatch()..start();
          final s = await db.start(character: character, voice: db.cachedVoice(character) ?? db.fallbackVoiceId);
          s.audio.listen((_) {}, onError: (Object _) {});
          s.addText(text);
          s.finish();
          await s.ready;
          d.add(w.elapsedMilliseconds);
          await s.cancel();
        }
      }
      _stat('豆包 3.0', d);
    } catch (e) {
      print('失败 ${'$e'.replaceAll(key, '***')}');
    } finally {
      tts.dispose();
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
