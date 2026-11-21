// 豆包流式识别带不带“她的名字”热词的对比探针（走应用自己的 DoubaoAsr，不启动界面、不写聊天记录）：
//   * 用豆包语音合成几句喊名字的话（“夏柠，你看这个”……）当作“你说的话”；
//   * 每句分别不带热词、带上那个角色的热词识别一次，打印识别结果，以及游戏陪伴里能不能认出是在喊她。
// 主要确认两件事：服务端接受 request.corpus.context 的热词写法（不报错）；名字认得对不对。
//
// 密钥从应用设置文件的临时副本里读（不改动原文件、不打印）。
//
//   flutter test tool/asr_hotword_probe_test.dart --dart-define=DATA_PATH=<“文档”目录>
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/doubao_asr.dart';
import 'package:ai_girlfriend/data/doubao_tts.dart' show JsonObjectSplitter;
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/models/character_names.dart';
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

Future<Uint8List> _speechPcm(String key, String text) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
        Uri.parse('https://openspeech.bytedance.com/api/v3/tts/unidirectional'));
    request.headers
      ..set('Content-Type', 'application/json')
      ..set('X-Api-Key', key)
      ..set('X-Api-Resource-Id', 'seed-tts-2.0');
    request.add(utf8.encode(jsonEncode({
      'user': {'uid': 'probe'},
      'req_params': {
        'text': text,
        'speaker': 'zh_female_xiaohe_uranus_bigtts',
        'audio_params': {'format': 'pcm', 'sample_rate': 16000},
      },
    })));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    final out = BytesBuilder();
    for (final object in JsonObjectSplitter().add(body)) {
      final data = jsonDecode(object)['data'];
      if (data is String) out.add(base64Decode(data));
    }
    return out.toBytes();
  } finally {
    client.close();
  }
}

Future<String> _recognize(DoubaoAsr asr, Uint8List pcm) async {
  final session = asr.start();
  for (var offset = 0; offset < pcm.length; offset += 3200) {
    final end = offset + 3200 > pcm.length ? pcm.length : offset + 3200;
    session.addAudio(Uint8List.sublistView(pcm, offset, end));
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return session.finish();
}

void main() {
  test('her name as a hotword', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    final temp = await Directory.systemTemp.createTemp('asr_hotword_probe_');
    await File('$dataPath/settings.hive').copy('${temp.path}/settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    try {
      final key = ApiKeys(_BoxStorage(box)).read(ModelRole.asr, 'doubao_speech');
      if (key.isEmpty) {
        print('没有豆包语音密钥，跳过');
        return;
      }
      final presets = {for (final c in PresetCharacters.getPresets()) c.id: c};
      final lines = <(String, String)>[
        ('preset_03', '夏柠，你看这个怎么样'),
        ('preset_02', '小满，快过来帮我看看'),
        ('preset_01', '苏晚，你在干嘛呢'),
        ('preset_05', '温念，我先去睡了'),
        ('preset_04', '沈知意，你觉得呢'),
        ('preset_07', '蕾姆，帮我拿一下'),
      ];
      var plainHits = 0, hotHits = 0;
      for (final (id, text) in lines) {
        final character = presets[id]!;
        final pcm = await _speechPcm(key, text);
        final plain = await _recognize(DoubaoAsr(apiKey: () => key), pcm);
        final hot = await _recognize(
            DoubaoAsr(
                apiKey: () => key,
                hotwords: () => CharacterNames.hotwordsOf(character)),
            pcm);
        final plainOk = CharacterNames.isCalledIn(character, plain);
        final hotOk = CharacterNames.isCalledIn(character, hot);
        if (plainOk) plainHits++;
        if (hotOk) hotHits++;
        print('「$text」 不带热词：「$plain」${plainOk ? '认出' : '没认出'}'
            ' | 带热词：「$hot」${hotOk ? '认出' : '没认出'}');
      }
      print('认出在喊她：不带热词 $plainHits/${lines.length}，带热词 $hotHits/${lines.length}');
    } finally {
      await box.close();
      await Hive.close();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
