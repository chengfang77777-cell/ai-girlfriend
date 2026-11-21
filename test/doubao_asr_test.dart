import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/doubao_asr.dart';
import 'package:ai_girlfriend/data/mimo_asr.dart';
import 'package:flutter_test/flutter_test.dart';

/// 服务端回一帧识别结果（4 字节头 + 4 字节序号 + 长度 + gzip JSON）。
List<int> serverFrame(Map<String, dynamic> body, {bool last = false, int seq = 1}) {
  final payload = gzip.encode(utf8.encode(jsonEncode(body)));
  return [
    0x11,
    (0x9 << 4) | (last ? 0x3 : 0x1),
    (0x1 << 4) | 0x1,
    0,
    ...(ByteData(4)..setInt32(0, last ? -seq : seq)).buffer.asUint8List(),
    ...(ByteData(4)..setUint32(0, payload.length)).buffer.asUint8List(),
    ...payload,
  ];
}

Map<String, dynamic> result(String text, {bool definite = false}) => {
      'result': {
        'text': text,
        'utterances': [
          {'text': text, 'definite': definite}
        ],
      },
    };

/// 解客户端发来的一帧：类型、是否最后一包、解压后的负载。
({int type, bool last, List<int> payload}) clientFrame(List<int> data) {
  final bytes = Uint8List.fromList(data);
  final size = ByteData.sublistView(bytes).getUint32(4);
  return (
    type: bytes[1] >> 4,
    last: bytes[1] & 0x2 != 0,
    payload: gzip.decode(bytes.sublist(8, 8 + size)),
  );
}

void main() {
  late HttpServer server;
  late Map<String, String> headers;
  late List<({int type, bool last, List<int> payload})> received;
  late Future<void> Function(WebSocket socket, List<int> data) onFrame;

  setUp(() async {
    received = [];
    headers = {};
    onFrame = (_, __) async {};
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.headers.forEach((name, values) => headers[name] = values.join(','));
      if (request.headers.value('x-api-key') == 'bad') {
        request.response.statusCode = 403;
        await request.response.close();
        return;
      }
      final WebSocket socket;
      try {
        socket = await WebSocketTransformer.upgrade(request);
      } catch (_) {
        return; // 客户端在握手途中就挂断了（取消的那句）
      }
      socket.listen((data) async {
        received.add(clientFrame(data as List<int>));
        try {
          await onFrame(socket, data);
        } catch (_) {
          // 客户端已经挂断（比如收到错误帧后），再写就会失败：测试服务端忽略
        }
      }, onError: (Object _) {}, cancelOnError: true);
    });
  });

  tearDown(() => server.close(force: true));

  DoubaoAsr asr({String key = 'test-key'}) => DoubaoAsr(
        apiKey: () => key,
        url: 'ws://127.0.0.1:${server.port}/api/v3/sauc/bigmodel_async',
      );

  test('按官方协议发请求：鉴权头、gzip JSON 参数、200 毫秒一包音频、最后一包带标记', () async {
    final partials = <String>[];
    onFrame = (socket, data) async {
      final frame = clientFrame(data);
      if (frame.type != 0x2) return;
      socket.add(frame.last
          ? serverFrame(result('今天吃火锅吗？', definite: true), last: true, seq: 3)
          : serverFrame(result('今天吃'), seq: 2));
    };
    final session = asr().start(onPartial: partials.add);
    // 一次给 0.5 秒：应该拆成 200 毫秒一包，剩下的和最后一包一起发
    session.addAudio(Uint8List(16000));
    final text = await session.finish();

    expect(text, '今天吃火锅吗？');
    expect(partials, contains('今天吃'));
    expect(headers['x-api-key'], 'test-key');
    expect(headers['x-api-resource-id'], 'volc.seedasr.sauc.duration');
    expect(headers['x-api-request-id'], isNotEmpty);

    final request = jsonDecode(utf8.decode(received.first.payload));
    expect(received.first.type, 0x1);
    expect(request['audio']['format'], 'pcm');
    expect(request['audio']['rate'], 16000);
    expect(request['request']['model_name'], 'bigmodel');
    expect(request['request']['end_window_size'], 600);
    expect((request['request'] as Map).containsKey('corpus'), isFalse,
        reason: '没有热词时不带');

    final audio = received.skip(1).toList();
    expect(audio.map((f) => f.payload.length), [6400, 6400, 3200]);
    expect(audio.map((f) => f.last), [false, false, true]);
  });

  test('她的名字按官方文档的写法当热词：corpus.context 是序列化好的 {"hotwords":[{"word":…}]}', () {
    final payload = DoubaoAsr(
      apiKey: () => 'k',
      hotwords: () => ['夏柠', '柠柠', ' ', '夏柠'],
    ).requestPayload;
    final context = (payload['request'] as Map)['corpus']['context'] as String;
    expect(jsonDecode(context), {
      'hotwords': [
        {'word': '夏柠'},
        {'word': '柠柠'},
      ]
    });
  });

  test('服务端判定说完（definite）时回调，收尾后不再回调', () async {
    var endpoints = 0;
    onFrame = (socket, data) async {
      final frame = clientFrame(data);
      if (frame.type != 0x2) return;
      socket.add(frame.last
          ? serverFrame(result('好。', definite: true), last: true, seq: 9)
          : serverFrame(result('好。', definite: true), seq: 2));
    };
    final session = asr().start(onEndpoint: () => endpoints++);
    session.addAudio(Uint8List(6400));
    for (var i = 0; i < 100 && endpoints == 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(endpoints, 1);
    expect(await session.finish(), '好。');
    expect(endpoints, 1);
  });

  test('没开通或密钥不对（握手被拒）时给出明确的错误', () async {
    final session = asr(key: 'bad').start()..addAudio(Uint8List(6400));
    await expectLater(
        session.finish(),
        throwsA(isA<AsrException>()
            .having((e) => e.message, 'message', contains('开通'))));
  });

  test('服务端返回错误帧时报错', () async {
    var sent = false;
    onFrame = (socket, data) async {
      if (sent) return;
      sent = true;
      final message = utf8.encode('quota exceeded');
      socket.add([
        0x11, 0xF0, 0x10, 0,
        ...(ByteData(4)..setUint32(0, 45000081)).buffer.asUint8List(),
        ...(ByteData(4)..setUint32(0, message.length)).buffer.asUint8List(),
        ...message,
      ]);
    };
    final session = asr().start()..addAudio(Uint8List(6400));
    await expectLater(session.finish(), throwsA(isA<AsrException>()));
  });

  test('取消的这句不报错', () async {
    final session = asr().start()..addAudio(Uint8List(3200));
    session.cancel();
    expect(await session.finish(), '');
  });
}
