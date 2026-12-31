import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models/character.dart';
import 'qwen_realtime_tts.dart';
import 'qwen_tts.dart';
import 'voice_profiles.dart';

/// 千问语音合成 4.0（阿里云百炼 `qwen-audio-4-tts`）：千问实时语音的额度用完或到期后顶上的。
///
/// 协议和 [QwenTts] 一样，不同的是音色：官方不支持给它直接设计音色，只能拿录音复刻。
/// 预设角色用的就是 [QwenRealtimeTts] 选中的那段录音，所以换过来还是同一个声音。
///
/// 2026-12-31 用真实接口验证过：刚复刻好的音色第一句要 2.5～5 秒，之后 0.7～1.8 秒，
/// 所以音色要提前做好（[prepareAll]）。
class Qwen4Tts extends QwenTts {
  Qwen4Tts({
    required super.storage,
    required super.apiKey,
    required this.realtime,
    super.client,
    super.connector,
    super.httpBase,
    super.wsUrl,
    Future<Uint8List> Function(String asset)? loadSample,
  })  : _loadSample = loadSample ??
            ((asset) async =>
                (await rootBundle.load(asset)).buffer.asUint8List()),
        // 音色设计不支持 4.0，自定义角色先用 3.1 设计出一段录音
        _designer = QwenTts(
            storage: storage,
            apiKey: apiKey,
            client: client,
            httpBase: httpBase),
        super(modelId: model);

  static const model = 'qwen-audio-4-tts';

  /// 专属音色还没做好时用的系统音色（官方音色列表里的“龙安灵心”，社交陪伴）。
  static const fallbackVoice = 'longanlingxin_v4';

  /// 没做成时过这么久才再试，免得每句话都去试一次。
  static const _cooldown = Duration(minutes: 1);

  /// 用户在它那里挑的声音，这里跟着用。
  final QwenRealtimeTts realtime;
  final Future<Uint8List> Function(String asset) _loadSample;
  final QwenTts _designer;
  final Map<String, Future<String>> _making = {};
  final Map<String, DateTime> _failedAt = {};
  bool _disposed = false;

  @override
  String get id => 'qwen4';

  @override
  String get fallbackVoiceId => fallbackVoice;

  String _key(Character character) => 'qwen4_voice_v1:${character.id}';

  /// 音色是拿什么做的：预设角色是录音，自定义角色是声音描述。换了就要重新做。
  String _source(Character character) =>
      realtime.sampleOf(character) ??
      VoiceProfiles.forRealtime(character).prompt;

  @override
  String? cachedVoice(Character character) {
    final cached = storage.getSetting<dynamic>(_key(character));
    return cached is Map &&
            cached['prompt'] == QwenTts.promptHash(_source(character)) &&
            cached['voiceId'] is String
        ? cached['voiceId'] as String
        : null;
  }

  /// 有录音的几秒就能做好，等它；自定义角色要将近一分钟，先用系统音色说，做好了下一句换上。
  @override
  Future<String> ensureVoice(Character character) async {
    final cached = cachedVoice(character);
    if (cached != null) return cached;
    final failed = _failedAt[character.id];
    if (_making[character.id] == null &&
        failed != null &&
        DateTime.now().difference(failed) < _cooldown) {
      return fallbackVoice;
    }
    final making = _make(character)
        .then<String>((voice) => voice, onError: (Object _) => fallbackVoice);
    if (realtime.sampleOf(character) == null) return fallbackVoice;
    return await making;
  }

  /// 趁空把预设角色的音色都做好，轮到它说话时不用现做。官方：创建音色免费。
  Future<void> prepareAll(Iterable<Character> characters) async {
    for (final character in characters) {
      if (_disposed || !available) return;
      if (realtime.sampleOf(character) == null ||
          cachedVoice(character) != null) {
        continue;
      }
      try {
        await _make(character);
      } catch (_) {
        // 没做成的，她说话时会再试
      }
    }
  }

  Future<String> _make(Character character) =>
      _making.putIfAbsent(character.id, () async {
        try {
          final source = _source(character);
          final prefix = 'q4${QwenTts.voicePrefix(character.id, source).substring(2)}';
          final old = await clonedVoices(model, prefix);
          final String voiceId;
          if (old.isNotEmpty) {
            voiceId = old.first; // 换了电脑：账号里已经有了
          } else if (realtime.sampleOf(character) != null) {
            voiceId = await cloneVoice(await _loadSample(source), model, prefix,
                mime: 'audio/mpeg');
          } else {
            voiceId = await cloneVoice(
                await _designer.designSample(
                    VoiceProfiles.forRealtime(character), prefix),
                model,
                prefix);
          }
          await storage.setSetting(_key(character),
              {'prompt': QwenTts.promptHash(source), 'voiceId': voiceId});
          _failedAt.remove(character.id);
          return voiceId;
        } catch (error) {
          _failedAt[character.id] = DateTime.now();
          debugPrint('Qwen4Tts: voice not ready: $error');
          rethrow;
        } finally {
          _making.remove(character.id);
        }
      });

  /// 预设角色换成下一段录音；自定义角色重新设计一个。
  @override
  Future<Uint8List?> regenerateVoice(Character character) async {
    if (realtime.sampleOf(character) != null) {
      await realtime.useNextSample(character);
    } else {
      final cached = cachedVoice(character);
      if (cached != null) {
        await storage.setSetting(_key(character), null);
        await deleteVoices([cached]);
      }
    }
    _failedAt.remove(character.id);
    if (cachedVoice(character) == null) await _make(character);
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _designer.dispose();
    super.dispose();
  }
}
