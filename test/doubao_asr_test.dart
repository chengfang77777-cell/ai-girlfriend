import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/doubao_asr.dart';
import 'package:ai_girlfriend/data/mimo_asr.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> partial(String id, String text) => {
      'type': 'conversation.item.input_audio_transcription.partial',
      'item_id': id,
      'partial_transcript': text,
    };

Map<String, dynamic> completed(String id, String text) => {
      'type': 'conversation.item.input_audio_transcription.completed',
      'item_id': id,
      'transcript': text,
    };

const created = {
  'type': 'session.created',
  'session': {'id': 's'}
};
const closed = {'type': 'session.closed'};

void main() {
  late HttpServer server;
  late Map<String, String> headers;
  late List<Map<String, dynamic>> received;

  /// 收到一条事件后，服务端回哪些事件
  late List<Map<String, dynamic>> Function(Map<String, dynamic> event) reply;

  setUp(() async {
    received = [];
    headers = {};
    reply = (_) => const [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.headers.forEach((name, values) => headers[name] = values.join(','));
      if (request.headers.value('x-api-key') == 'bad') {
        request.response.statusCode = 401;
        await request.response.close();
        return;
      }
      final WebSocket socket;
      try {
        socket = await WebSocketTransformer.upgrade(request);
      } catch (_) {
        return; // 客户端在握手途中就挂断了（取消的那句）
      }
      socket.listen((data) {
        final event = jsonDecode(data as String) as Map<String, dynamic>;
        received.add(event);
        try {
          for (final answer in reply(event)) {
            socket.add(jsonEncode(answer));
          }
        } catch (_) {
          // 客户端已经挂断，再写就会失败：测试服务端忽略
        }
      }, onError: (Object _) {}, cancelOnError: true);
    });
  });

  tearDown(() => server.close(force: true));

  DoubaoAsr asr({String key = 'test-key', List<String> hotwords = const []}) =>
      DoubaoAsr(
        apiKey: () => key,
        url: 'ws://127.0.0.1:${server.port}/api/v3/speech-to-text/realtime',
        finalTimeout: const Duration(milliseconds: 600),
        hotwords: () => hotwords,
      );

  test('按官方协议：建会话 → 收到确认才送音频 → 结束会话，音频一点不少', () async {
    final partials = <String>[];
    reply = (event) => switch (event['type']) {
          'session.create' => [created],
          'session.close' => [
              partial('a', '今天吃'),
              completed('a', '今天吃火锅吗？'),
              closed
            ],
          _ => const [],
        };
    final session = asr().start(onPartial: partials.add);
    // 还没连上就开始说：先攒着，连上后按 100 毫秒一包补发
    session.addAudio(Uint8List(8000));
    expect(await session.finish(), '今天吃火锅吗？');
    expect(partials, ['今天吃', '今天吃火锅吗？']);
    expect(headers['x-api-key'], 'test-key');

    final input = received.first['session']['audio']['input'];
    expect(received.first['type'], 'session.create');
    expect(input['format'], {'type': 'pcm', 'rate': 16000});
    expect(input['transcription'],
        {'model': 'seed-asr-realtime-2.5-261225', 'delay': 'medium'},
        reason: '没有热词时不带');
    expect(input['turn_detection'],
        {'type': 'server_vad', 'silence_duration_ms': 600});
    expect(received.last['type'], 'session.close');
    expect([
      for (final event in received)
        if (event['type'] == 'input_audio_buffer.append')
          base64Decode(event['audio']).length
    ], [
      3200,
      3200,
      1600
    ]);
  });

  test('热词去掉空的和重复的；纠正强度用保守档，免得把别的词听成她的名字', () {
    final event = asr(hotwords: ['夏柠', '柠柠', ' ', '夏柠']).createEvent;
    expect(event['session']['audio']['input']['transcription']['keywords'],
        ['夏柠', '柠柠']);
    expect(event['extension']['request'],
        {'mode': 'transcribe', 'hotword_recall_level': 1});
  });

  test('中间停顿过：每句说完都回调，文字按先后拼起来', () async {
    var endpoints = 0;
    var sent = false;
    reply = (event) {
      if (event['type'] == 'session.create') return [created];
      if (event['type'] == 'session.close') {
        return [completed('b', '我去洗澡。'), closed];
      }
      if (sent) return const [];
      sent = true;
      return [completed('a', '好。'), partial('b', '我去')];
    };
    final session = asr().start(onEndpoint: () => endpoints++)
      ..addAudio(Uint8List(6400));
    for (var i = 0; i < 100 && endpoints == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(endpoints, 1);
    expect(await session.finish(), '好。我去洗澡。');
    expect(endpoints, 1, reason: '收尾后不再回调');
  });

  test('只拿到半句就没下文时报错（换别的识别重认整句），不能把半句交出去', () async {
    reply = (event) => switch (event['type']) {
          'session.create' => [created],
          'session.close' => [partial('a', '蕾姆')],
          _ => const [],
        };
    final session = asr().start()..addAudio(Uint8List(6400));
    await expectLater(session.finish(), throwsA(isA<AsrException>()));
  });

  test('句子都定下来了、只差结束确认时，照样交出文字', () async {
    reply = (event) => switch (event['type']) {
          'session.create' => [created],
          'session.close' => [completed('a', '在吗？')],
          _ => const [],
        };
    final session = asr().start()..addAudio(Uint8List(6400));
    expect(await session.finish(), '在吗？');
  });

  test('没开通或密钥不对（握手被拒）时给出明确的错误', () async {
    final session = asr(key: 'bad').start()..addAudio(Uint8List(6400));
    await expectLater(
        session.finish(),
        throwsA(isA<AsrException>()
            .having((e) => e.message, 'message', contains('开通'))));
  });

  test('会话建不起来、会话失败时报错', () async {
    const error = {'code': 'quota_exceeded', 'message': 'x'};
    reply = (event) => event['type'] == 'session.create'
        ? [
            {'type': 'error', 'error': error}
          ]
        : const [];
    await expectLater((asr().start()..addAudio(Uint8List(6400))).finish(),
        throwsA(isA<AsrException>()));
    reply = (event) => event['type'] == 'session.create'
        ? [
            created,
            {'type': 'session.failed', 'error': error}
          ]
        : const [];
    await expectLater((asr().start()..addAudio(Uint8List(6400))).finish(),
        throwsA(isA<AsrException>()));
  });

  test('取消的这句不报错', () async {
    final session = asr().start()..addAudio(Uint8List(3200));
    session.cancel();
    expect(await session.finish(), '');
  });
}
