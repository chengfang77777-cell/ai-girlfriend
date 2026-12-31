// 让能听音频的模型说说每段环境声听起来像什么、有没有突兀的声音（密钥从设置的临时副本里读，不打印）。
//
//   flutter test tool/ambience_listen_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
//       --dart-define=CLIPS=<放 .wav 的目录>
import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'key_storage.dart';

void main() {
  test('listen', () async {
    final storage =
        await CopiedSettings.open(const String.fromEnvironment('DATA_PATH'));
    final client = http.Client();
    try {
      final key = ApiKeys(storage).read(ModelRole.chat, 'mimo');
      expect(key, isNotEmpty, reason: '没有填 MiMo 的密钥');
      final clips = Directory(const String.fromEnvironment('CLIPS'))
          .listSync()
          .whereType<File>()
          .where((file) => file.path.endsWith('.wav'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      Future<void> ask(File file) async {
        final response = await client
            .post(Uri.parse('${LlmProvider.mimo.baseUrl}/chat/completions'),
                headers: {
                  'content-type': 'application/json',
                  'api-key': key,
                },
                body: jsonEncode({
                  'model': LlmProvider.mimo.model,
                  'max_completion_tokens': 700,
                  'thinking': {'type': 'disabled'},
                  'messages': [
                    {
                      'role': 'user',
                      'content': [
                        {
                          'type': 'input_audio',
                          'input_audio': {
                            'data':
                                'data:audio/wav;base64,${base64Encode(file.readAsBytesSync())}',
                          },
                        },
                        {
                          'type': 'text',
                          'text': '这是一段循环播放的环境音。只按听到的回答，三行：\n'
                              '1. 听起来是什么声音；听的人像是在屋里隔着窗户听，还是就在户外（一句话）\n'
                              '2. 有没有突兀的、不属于这个场景的声音（人声、警报、电流声、爆音），有就说在第几秒\n'
                              '3. 当背景音舒不舒服，1～10 分，为什么（一句话）'
                        },
                      ],
                    }
                  ],
                }))
            .timeout(const Duration(seconds: 50));
        final name = file.uri.pathSegments.last;
        final body = utf8.decode(response.bodyBytes);
        final text = response.statusCode == 200
            ? (jsonDecode(body)['choices'][0]['message']['content'] as String)
            : 'HTTP ${response.statusCode} '
                '${body.replaceAll(key, '***').substring(0, body.length.clamp(0, 200))}';
        print('== $name\n${text.trim()}');
      }

      for (var i = 0; i < clips.length; i += 4) {
        await Future.wait(clips.skip(i).take(4).map(ask));
      }
    } finally {
      client.close();
      await storage.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
