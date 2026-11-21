import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 一段只有文件头和帧头（SOF0）的 JPEG：够读出宽高。
Uint8List fakeJpeg(int width, int height) => Uint8List.fromList([
      0xFF, 0xD8, // SOI
      0xFF, 0xE0, 0x00, 0x10, // APP0，长度 16
      ...List.filled(14, 0),
      0xFF, 0xC0, 0x00, 0x11, 0x08, // SOF0，长度 17，8 位
      height >> 8, height & 0xFF, width >> 8, width & 0xFF,
      0x03, ...List.filled(9, 0),
      0xFF, 0xD9,
    ]);

void main() {
  test('从 JPEG 帧头读出宽高，读不出来时返回 null', () {
    expect(DeepSeekApi.jpegSize(fakeJpeg(2560, 1600)),
        (width: 2560, height: 1600));
    expect(DeepSeekApi.jpegSize(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])),
        isNull);
    expect(DeepSeekApi.jpegSize(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });

  group('高清截图的 detail', () {
    late List<Map<String, dynamic>> bodies;

    DeepSeekApi api(LlmProvider provider) => DeepSeekApi(
        apiKey: 'k',
        provider: provider,
        maxRetries: 1,
        client: MockClient((request) async {
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'choices': [
                  {
                    'message': {'content': '右下角是微信的消息提醒。'}
                  }
                ]
              })),
              200);
        }));

    Map<String, dynamic> imageUrl() =>
        ((bodies.last['messages'] as List).last['content'] as List)
            .first['image_url'] as Map<String, dynamic>;

    setUp(() => bodies = []);

    test('豆包 2.1：超过默认 2257920 像素的高清图带 xhigh，普通截图不带', () async {
      final ark = api(LlmProvider.arkLite);
      await ark.lookCloser(fakeJpeg(2560, 1600), question: '右下角是什么');
      expect(imageUrl()['detail'], 'xhigh');
      await ark.describeScreen(fakeJpeg(1280, 720));
      expect(imageUrl().containsKey('detail'), isFalse);
    });

    test('DeepSeek 默认就看原图，不带 detail；高清截图按它的上限截', () async {
      await api(LlmProvider.deepseek)
          .lookCloser(fakeJpeg(1733, 975), question: '右下角是什么');
      expect(imageUrl().containsKey('detail'), isFalse);
      expect(LlmProvider.deepseek.fineCapturePixels, 1300 * 1300);
      expect(LlmProvider.glmFlash.fineCapturePixels,
          LlmProvider.fallbackImagePixels);
    });

    test('仔细看时把原话交给识图模型，回答不截短', () async {
      final answer = await api(LlmProvider.arkLite).lookCloser(
          fakeJpeg(2560, 1600),
          question: '右下角是什么',
          hint: 'VS Code · main.dart');
      expect(answer, '右下角是微信的消息提醒。');
      final text = ((bodies.last['messages'] as List).last['content']
          as List)[1]['text'] as String;
      expect(text, contains('「右下角是什么」'));
      expect(text, contains('前台窗口是：VS Code · main.dart'));
    });
  });
}
