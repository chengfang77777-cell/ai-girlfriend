import 'dart:typed_data';

import '../models/character.dart';

/// 语音合成出错时给用户看的提示。
class SpeechException implements Exception {
  const SpeechException(this.message, {this.retrySame = true});
  final String message;

  /// 同一个语音重新连一次有没有用；没用的（比如它就是不照着念）直接换别的语音。
  final bool retrySame;
  @override
  String toString() => message;
}

/// 一次流式合成：文字可以分段送入，音频（MP3）边合成边从 [audio] 流出。
abstract class SpeechSession {
  Stream<List<int>> get audio;

  /// 第一段音频到达时完成；合成失败时以 [SpeechException] 结束。
  Future<void> get ready;

  /// 送入一段文字。
  void addText(String text);

  /// 文字送完了：把剩下的内容合成完。
  void finish();

  /// 取消：不再要后面的音频。
  Future<void> cancel();
}

/// 能“边写边读”的语音引擎（千问语音、豆包语音）。
abstract class SpeechEngine {
  /// 存储/标识用的 id
  String get id;

  /// 填了密钥，可以用。
  bool get available;

  /// 提前把连接建好（用户开始打字或开始说话时调用），失败不报错。
  Future<void> warmUp();

  /// 这个角色当前记下的专属音色；还没有时为 null。
  String? cachedVoice(Character character);

  /// 取这个角色的专属音色，没有就创建。
  Future<String> ensureVoice(Character character);

  /// 重新生成这个角色的音色，返回试听音频（没有时为 null）。
  Future<Uint8List?> regenerateVoice(Character character);

  /// 专属音色用不了时临时顶上的现成音色。
  String get fallbackVoiceId;

  /// 写在一句话最前面的情感标签（不会被念出来）；不支持的引擎返回空串。
  String emotionTag(String? emotion);

  /// [SpeechSession.audio] 流出的音频格式：'mp3'，或 'pcm'（16 位小端单声道，
  /// 采样率见 [audioSampleRate]，播放器边收边排队播放，起播最快）。
  String get audioFormat;

  int get audioSampleRate;

  /// 用 [voice] 这个音色开始说一句话。
  Future<SpeechSession> start(
      {required Character character, required String voice});
}
