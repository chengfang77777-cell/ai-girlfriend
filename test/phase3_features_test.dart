import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/backup_service.dart';
import 'package:ai_girlfriend/data/custom_vrm_store.dart';
import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

Uint8List _fakeVrmBytes({required bool validVrm}) {
  final jsonBytes = utf8.encode(jsonEncode({
    'asset': {'version': '2.0'},
    if (validVrm)
      'extensions': {
        'VRM': {'humanoid': {'humanBones': []}}
      }
  }));
  final padLen = (4 - jsonBytes.length % 4) % 4;
  final total = 12 + 8 + jsonBytes.length + padLen;
  final data = ByteData(total);
  data.setUint32(0, 0x46546C67, Endian.little);
  data.setUint32(4, 2, Endian.little);
  data.setUint32(8, total, Endian.little);
  data.setUint32(12, jsonBytes.length + padLen, Endian.little);
  data.setUint32(16, 0x4E4F534A, Endian.little);
  final out = data.buffer.asUint8List();
  out.setAll(20, jsonBytes);
  for (var i = 0; i < padLen; i++) {
    out[20 + jsonBytes.length + i] = 0x20;
  }
  return out;
}

void main() {
  group('VRM 导入校验与路径解析', () {
    test('合法 VRM 校验通过，非 VRM GLB 被拒绝，custom/ 子路径保留', () {
      expect(CustomVrmStore.validateVrmBytes(_fakeVrmBytes(validVrm: true)),
          isNull);
      expect(CustomVrmStore.validateVrmBytes(_fakeVrmBytes(validVrm: false)),
          isNotNull);
      expect(CustomVrmStore.validateVrmBytes(Uint8List.fromList([1, 2, 3])),
          isNotNull);

      expect(
        CustomVrmStore.resolveServePath(
            'custom/vrm_123.vrm', '测试', {'温柔学姐': 'senpai.vrm'}),
        'custom/vrm_123.vrm',
      );
      expect(
        CustomVrmStore.resolveServePath(
            'assets/models/ram.vrm', '拉姆', {'温柔学姐': 'senpai.vrm'}),
        'ram.vrm',
      );
    });
  });

  group('自定义 OpenAI 兼容端点', () {
    test('本地 Ollama 端点允许无 API Key 且请求不带 Authorization 头', () async {
      final storage = MemoryStorage();
      const cfg = CustomLlmConfig(
        name: 'Ollama 本地',
        baseUrl: 'http://127.0.0.1:11434/v1/',
        model: 'qwen2.5:7b',
        supportsVision: true,
      );
      await cfg.save(storage, forVision: false);
      final provider = LlmProvider.fromId(LlmProvider.customChatId, storage: storage);
      expect(provider.baseUrl, 'http://127.0.0.1:11434/v1');
      expect(provider.allowsEmptyKey, isTrue);
      expect(provider.supportsVision, isTrue);

      late Map<String, String> capturedHeaders;
      final client = MockClient((req) async {
        capturedHeaders = req.headers;
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content':
                      '{"emotion":"happy","action":"nod","reply":"本地模型测试成功"}'
                }
              }
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });
      final api = DeepSeekApi(apiKey: '', provider: provider, client: client);
      final reply = await api.sendMessage(
        character: testCharacter,
        history: const [],
        userMessage: '你好',
      );
      expect(capturedHeaders.containsKey('Authorization'), isFalse);
      expect(reply['reply'], '本地模型测试成功');
    });
  });

  group('CancelToken 流式中断', () {
    test('调用 cancel() 中止流式请求并抛出 CancelledException', () async {
      final token = CancelToken();
      final controller = StreamController<List<int>>();
      final client = MockClient.streaming((req, bodyStream) async {
        Future<void>.delayed(const Duration(milliseconds: 10), () async {
          controller.add(utf8.encode(
              'data: {"choices":[{"delta":{"content":"{\\"emotion\\":\\"neutral\\",\\"action\\":\\"talk\\",\\"reply\\":\\"前半句"}}]}\n\n'));
          await Future<void>.delayed(const Duration(milliseconds: 30));
          token.cancel();
          if (!controller.isClosed) {
            controller.add(utf8.encode(
                'data: {"choices":[{"delta":{"content":"后半句\\"}"}}]}\n\n'));
            await controller.close();
          }
        });
        return http.StreamedResponse(
          controller.stream,
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });

      final api = DeepSeekApi(apiKey: 'test', client: client);
      final deltas = <String>[];
      await expectLater(
        api.sendMessage(
          character: testCharacter,
          history: const [],
          userMessage: '测试停止',
          cancelToken: token,
          onReplyDelta: deltas.add,
        ),
        throwsA(isA<CancelledException>()),
      );
      expect(deltas.join(), '前半句');
    });
  });

  group('数据一键备份与迁移', () {
    test('导出默认剥离 API Key，导入合并恢复角色/消息/记忆并保留隐私安全', () async {
      final src = MemoryStorage();
      src.characters[testCharacter.id] =
          testCharacter.copyWith(isPreset: true);
      src.values['apikey.chat.deepseek'] = 'sk-should-not-export';
      src.values['user_profile_name'] = '阿哲';
      src.values['companion_memory_v1:c_custom'] = {
        'summary': '一起写代码',
        'facts': ['喜欢红茶'],
      };
      await src.addCharacter(const Character(
        id: 'c_custom',
        name: '小岚',
        personalityTags: ['温柔'],
        speakingStyle: '轻声',
        avatarModelPath: 'custom/vrm_1.vrm',
        isPreset: false,
      ));
      await src.addMessage(Message(
        id: 'msg_1',
        characterId: 'c_custom',
        role: 'user',
        content: '晚安',
        timestamp: DateTime(2026, 11, 21, 23, 0),
        imagePath: 'C:/tmp/pic.jpg',
      ));

      // MemoryStorage 没有 Hive settingsBox，这里用 _FakeBox 包装验证 BackupService
      final fakeBoxStorage = _BoxBackedStorage(src);
      final exported = BackupService(fakeBoxStorage).exportJson(includeApiKeys: false);
      expect(exported, isNot(contains('sk-should-not-export')));
      expect(exported, contains('阿哲'));
      expect(exported, contains('小岚'));
      expect(exported, contains('C:/tmp/pic.jpg'));

      final dst = _BoxBackedStorage(MemoryStorage());
      final stats = await BackupService(dst).importJson(exported, overwrite: true);
      expect(stats.characters, 1);
      expect(stats.messages, 1);
      expect(dst.getCharacter('c_custom')?.avatarModelPath, 'custom/vrm_1.vrm');
      expect(dst.getMessages('c_custom').single.imagePath, 'C:/tmp/pic.jpg');
      expect(dst.getSetting<String>('user_profile_name'), '阿哲');
    });
  });
}

class _BoxBackedStorage extends MemoryStorage {
  _BoxBackedStorage(this._inner) : _box = _FakeSettingsBox(_inner.values);
  final MemoryStorage _inner;
  final _FakeSettingsBox _box;

  @override
  Box<dynamic> get settingsBox => _box;

  @override
  List<Character> getAllCharacters() => _inner.getAllCharacters();

  @override
  List<Character> getCustomCharacters() => _inner.getCustomCharacters();

  @override
  Character? getCharacter(String id) => _inner.getCharacter(id);

  @override
  Future<void> addCharacter(Character c) => _inner.addCharacter(c);

  @override
  Future<void> deleteCharacter(String id) => _inner.deleteCharacter(id);

  @override
  List<Message> getMessages(String id) => _inner.getMessages(id);

  @override
  Future<void> addMessages(List<Message> list) => _inner.addMessages(list);

  @override
  Future<void> clearAllMessages() => _inner.clearAllMessages();

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      _inner.getSetting<T>(key, defaultValue: defaultValue);

  @override
  Future<void> setSetting(String key, dynamic value) =>
      _inner.setSetting(key, value);

  @override
  Box<Message> get messagesBox => _FakeMessagesBox(_inner.messages);
}

class _FakeSettingsBox implements Box<dynamic> {
  _FakeSettingsBox(this._map);
  final Map<String, dynamic> _map;
  @override
  Iterable<dynamic> get keys => _map.keys;
  @override
  dynamic get(dynamic key, {dynamic defaultValue}) => _map[key] ?? defaultValue;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _FakeMessagesBox implements Box<Message> {
  _FakeMessagesBox(this._list);
  final List<Message> _list;
  @override
  Iterable<Message> get values => _list;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
