import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;

import '../data/api_keys.dart';
import '../data/doubao_asr.dart';
import '../data/doubao_tts.dart';
import '../data/doubao_tts3.dart';
import '../data/mimo_asr.dart';
import '../data/preset_characters.dart';
import '../data/qwen4_tts.dart';
import '../data/qwen_asr.dart';
import '../data/qwen_realtime_tts.dart';
import '../data/speech_engine.dart';
import '../data/speech_recognizer.dart';
import '../data/storage_service.dart';
import '../data/tts_service.dart';
import 'voice_provider.dart' show TtsEngines;

typedef CheckResult = ({bool ok, String message});

String _seconds(Stopwatch watch) =>
    (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);

/// 豆包语音那一格填的其实是火山方舟的密钥（两个平台都属于火山引擎，很容易填混）。
CheckResult? _wrongVendor(String vendor, String key, StorageService storage) {
  if (vendor != 'doubao_speech') return null;
  final keys = ApiKeys(storage);
  final isArk = key.startsWith('ark-') ||
      keys.own(ModelRole.chat, 'ark') == key ||
      keys.own(ModelRole.vision, 'ark') == key;
  return isArk
      ? (
          ok: false,
          message: '这是火山方舟的密钥，豆包语音不认。请到豆包语音控制台的「API Key 管理」里另外创建一把'
        )
      : null;
}

/// 测试语音模型：用现成的音色真的合成一句话，收到声音才算通。不会新建音色。
Future<CheckResult> checkTts(
    String engineId, String key, StorageService storage,
    {SpeechEngine? engine, TtsService? mimo}) async {
  final wrong = _wrongVendor(TtsEngines.vendors[engineId] ?? '', key, storage);
  if (wrong != null) return wrong;
  const line = '你好呀，听得到我说话吗？';
  final watch = Stopwatch()..start();
  if (engineId == TtsEngines.mimo) {
    final tts = (mimo ?? TtsService())..apiKeyOverride = key;
    try {
      final audio = await tts.speak(line);
      return audio == null || audio.isEmpty
          ? (ok: false, message: '连上了，但没有返回声音')
          : (ok: true, message: '连接正常，${_seconds(watch)} 秒合成好一句');
    } on TtsException catch (error) {
      return (ok: false, message: error.message);
    }
  }
  final speech = engine ??
      switch (engineId) {
        TtsEngines.doubao3 => DoubaoTts3(apiKey: () => key),
        TtsEngines.doubao => DoubaoTts(storage: storage, apiKey: () => key),
        TtsEngines.qwen4 => Qwen4Tts(
            storage: storage,
            apiKey: () => key,
            realtime: QwenRealtimeTts(storage: storage, apiKey: () => key)),
        _ => QwenRealtimeTts(storage: storage, apiKey: () => key),
      };
  SpeechSession? session;
  try {
    session = await speech.start(
        character: PresetCharacters.getPresets().first,
        voice: speech.fallbackVoiceId);
    session
      ..addText(line)
      ..finish();
    await session.ready.timeout(const Duration(seconds: 20));
    return (ok: true, message: '连接正常，${_seconds(watch)} 秒开始出声');
  } on SpeechException catch (error) {
    return (ok: false, message: error.message);
  } on TimeoutException {
    return (ok: false, message: '等了 20 秒没有声音，请检查网络再试');
  } finally {
    await session?.cancel();
    switch (speech) {
      case QwenRealtimeTts():
        speech.dispose();
      case Qwen4Tts():
        speech.dispose();
      case DoubaoTts():
        speech.dispose();
      case DoubaoTts3():
        speech.dispose();
    }
  }
}

/// 测试语音输入用的录音：合成的一句“你好呀，听得到我说话吗？”（16 kHz 单声道 WAV）。
const asrCheckClip = 'assets/audio/asr_check.wav';

/// 测试语音输入：把一句录好的话按平时说话的速度送去识别，认出文字才算通。不用开麦克风。
Future<CheckResult> checkAsr(
    String engineId, String key, StorageService storage,
    {SpeechRecognizer? recognizer, Uint8List? clip}) async {
  final wrong = _wrongVendor(AsrEngines.vendors[engineId] ?? '', key, storage);
  if (wrong != null) return wrong;
  final wav =
      clip ?? Uint8List.sublistView(await rootBundle.load(asrCheckClip));
  final pcm = Uint8List.sublistView(wav, 44);
  final AsrService? mimo =
      engineId == AsrEngines.mimo ? AsrService(apiKey: () => key) : null;
  final service = recognizer ??
      switch (engineId) {
        AsrEngines.doubao => DoubaoAsr(apiKey: () => key),
        AsrEngines.qwen4 => QwenAsr(apiKey: () => key),
        AsrEngines.paraformer =>
          QwenAsr(modelId: QwenAsr.paraformerModel, apiKey: () => key),
        _ => BatchRecognizer(mimo!),
      };
  final session = service.start();
  try {
    if (service.streaming) {
      for (var at = 0; at < pcm.length; at += 6400) {
        session.addAudio(Uint8List.sublistView(
            pcm, at, at + 6400 < pcm.length ? at + 6400 : pcm.length));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } else {
      session.addAudio(pcm);
    }
    final watch = Stopwatch()..start();
    final text = await session.finish();
    return text.isEmpty
        ? (ok: false, message: '连上了，但没认出测试录音里的话')
        : (ok: true, message: '连接正常，说完 ${_seconds(watch)} 秒认出“$text”');
  } on AsrException catch (error) {
    if (engineId == AsrEngines.doubao && await _doubaoRejects(key)) {
      return (
        ok: false,
        message: '豆包语音的 API Key 无效：请到豆包语音控制台的「API Key 管理」里创建，火山方舟的密钥在这里不能用'
      );
    }
    return (ok: false, message: error.message);
  } finally {
    session.cancel();
    mimo?.dispose();
  }
}

/// WebSocket 握手失败时拿不到原因；用普通请求再问一次，看是不是密钥不对。
Future<bool> _doubaoRejects(String key) async {
  final asr = DoubaoAsr(apiKey: () => key);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client
        .getUrl(Uri.parse(asr.url.replaceFirst('wss://', 'https://')));
    request.headers.set('X-Api-Key', key);
    final response = await request.close().timeout(const Duration(seconds: 5));
    return response.statusCode == 401;
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
