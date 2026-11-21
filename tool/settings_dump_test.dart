// 打印应用设置里与陪伴、语音相关的非密钥项（读临时副本，不改原文件、不打印密钥）。
//
//   flutter test tool/settings_dump_test.dart --dart-define=DATA_PATH=<“文档”目录>
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  test('dump companion / voice settings', () async {
    const dataPath = String.fromEnvironment('DATA_PATH');
    final temp = await Directory.systemTemp.createTemp('settings_dump_');
    await File('$dataPath/settings.hive').copy('${temp.path}/settings.hive');
    Hive.init(temp.path);
    final box = await Hive.openBox<dynamic>('settings');
    try {
      final keys = box.keys.map((k) => '$k').toList()..sort();
      for (final key in keys) {
        final secret = key.contains('api_key') || key.startsWith('apikey.');
        if (secret) {
          final value = '${box.get(key)}';
          print('$key = (密钥 ${value.isEmpty ? '空' : '已填'})');
          continue;
        }
        final value = '${box.get(key)}';
        if (value.length > 200) {
          print('$key = (${value.length} 字)');
        } else {
          print('$key = $value');
        }
      }
    } finally {
      await box.close();
      await Hive.close();
      await temp.delete(recursive: true);
    }
  });
}
