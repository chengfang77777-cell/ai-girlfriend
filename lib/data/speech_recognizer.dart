import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'free_quota.dart';
import 'mimo_asr.dart';

/// 一句话的识别：边说边送音频（16 kHz、单声道、16 位 PCM），说完拿到文字。
abstract class RecognitionSession {
  /// 送入一块音频。
  void addAudio(Uint8List pcm);

  /// 说完了：把剩下的音频送完，等最终文字（没听清时为空串）。
  /// 识别失败时抛 [AsrException]。
  Future<String> finish();

  /// 不要这句了（太短、是杂音）。
  void cancel();
}

/// 把你说的话变成文字的服务。
abstract class SpeechRecognizer {
  /// 存储 / 日志用的名字
  String get id;

  /// 填了密钥，可以用。
  bool get available;

  /// 是边说边识别（流式）还是说完整段上传。
  bool get streaming;

  /// 开始识别一句话。[onPartial] 收到边说边出的文字；
  /// [onEndpoint] 在服务端判定“这句话说完了”时回调（只有流式识别会有）。
  RecognitionSession start({
    void Function(String text)? onPartial,
    void Function()? onEndpoint,
  });

  /// 提前把连接准备好（可选）。
  Future<void> warmUp() async {}
}

/// 说完再整段上传识别（小米 MiMo）。
class BatchRecognizer implements SpeechRecognizer {
  BatchRecognizer(this.service);

  final AsrService service;

  @override
  String get id => 'mimo';

  @override
  bool get available => service.hasApiKey;

  @override
  bool get streaming => false;

  @override
  Future<void> warmUp() async {}

  @override
  RecognitionSession start({
    void Function(String text)? onPartial,
    void Function()? onEndpoint,
  }) =>
      _BatchSession(service);
}

class _BatchSession implements RecognitionSession {
  _BatchSession(this._service);

  final AsrService _service;
  final BytesBuilder _audio = BytesBuilder(copy: false);
  bool _closed = false;

  @override
  void addAudio(Uint8List pcm) {
    if (!_closed) _audio.add(pcm);
  }

  @override
  Future<String> finish() {
    _closed = true;
    return _service.transcribe(_audio.takeBytes());
  }

  @override
  void cancel() {
    _closed = true;
    _audio.clear();
  }
}

/// 先用 [primary]（流式）识别；它出错时把这句话的音频整段交给 [fallback] 再识别一次。
/// [primary] 连续出错几次后，这次运行里后面的话直接走 [fallback]，免得每句都多等一次失败。
class FallbackRecognizer implements SpeechRecognizer {
  FallbackRecognizer(this.primary, this.fallback,
      {this.onFallback, this.onUsed});

  final SpeechRecognizer primary;
  final SpeechRecognizer fallback;

  /// 退回 [fallback] 时回调（写日志用），参数是 [primary] 的错误。
  final void Function(Object error)? onFallback;

  /// 交给 [primary] 识别的一句话有多长（秒），记免费额度用。
  final void Function(double seconds)? onUsed;

  int _primaryFailures = 0;
  static const _giveUpAfter = 3;

  bool get _usePrimary =>
      primary.available && _primaryFailures < _giveUpAfter;

  @override
  String get id => _usePrimary ? primary.id : fallback.id;

  @override
  bool get available => primary.available || fallback.available;

  @override
  bool get streaming => _usePrimary && primary.streaming;

  @override
  Future<void> warmUp() =>
      _usePrimary ? primary.warmUp() : fallback.warmUp();

  @override
  RecognitionSession start({
    void Function(String text)? onPartial,
    void Function()? onEndpoint,
  }) {
    if (!_usePrimary) {
      return fallback.start(onPartial: onPartial, onEndpoint: onEndpoint);
    }
    return _FallbackSession(
      this,
      primary.start(onPartial: onPartial, onEndpoint: onEndpoint),
    );
  }

  void _primarySucceeded() => _primaryFailures = 0;
  void _primaryFailed() => _primaryFailures++;
}

class _FallbackSession implements RecognitionSession {
  _FallbackSession(this._owner, this._primary);

  final FallbackRecognizer _owner;
  final RecognitionSession _primary;
  final BytesBuilder _audio = BytesBuilder(copy: true);
  bool _counted = false;

  @override
  void addAudio(Uint8List pcm) {
    _audio.add(pcm);
    _primary.addAudio(pcm);
  }

  /// 16 kHz、单声道、16 位：每秒 32000 字节。
  void _count() {
    if (_counted) return;
    _counted = true;
    if (_audio.length > 0) _owner.onUsed?.call(_audio.length / 32000);
  }

  @override
  Future<String> finish() async {
    _count();
    try {
      final text = await _primary.finish();
      _owner._primarySucceeded();
      return text;
    } catch (error) {
      _owner._primaryFailed();
      final fallback = _owner.fallback;
      if (!fallback.available) rethrow;
      debugPrint('[ASR] ${_owner.primary.id} failed, using ${fallback.id}: $error');
      _owner.onFallback?.call(error);
      final session = fallback.start()..addAudio(_audio.takeBytes());
      return session.finish();
    }
  }

  @override
  void cancel() {
    _count();
    _audio.clear();
    _primary.cancel();
  }
}

/// 识别不出可用文字时的提示（给 [AsrException] 统一措辞用）。
const asrUnavailableMessage = '语音识别需要先在设置的「语音输入」里填好密钥';

/// 可选的语音输入（语音识别）服务。
class AsrEngines {
  AsrEngines._();
  static const doubao = 'doubao';
  static const qwen4 = 'qwen4';
  static const mimo = 'mimo';
  static const paraformer = 'paraformer';
  static const all = [qwen4, doubao, paraformer, mimo];

  /// 实际用哪个：选过就按选的；没选过或选了「自动」时，用第一个填了密钥、
  /// 还有免费额度的，都没有时是 MiMo。
  static String resolve(String? saved, bool Function(String vendor) hasKey,
          bool Function(String quotaId) isFree) =>
      all.contains(saved)
          ? saved!
          : FreeQuota.pick(
                free: const [qwen4, doubao, paraformer],
                paid: const [mimo],
                hasKey: (id) => hasKey(vendors[id]!),
                isFree: (id) => isFree(quotaId(id)),
              ) ??
              mimo;

  /// 在 [FreeQuota] 里的名字。
  static String quotaId(String id) => 'asr.$id';

  static const names = {
    qwen4: '千问流式语音识别 4.0',
    doubao: '豆包流式语音识别 2.5',
    paraformer: '百炼 Paraformer',
    mimo: '小米 MiMo 语音识别',
  };

  static const descriptions = {
    qwen4: '边说边识别，说完约 0.3 秒出字，认她的名字准；免费额度用完自动停',
    doubao: '边说边识别，说完约半秒出字；免费额度用完会扣费',
    paraformer: '边说边识别，每月 1 号自动送 10 小时；名字认得不如前两个准',
    mimo: '说完整段上传，约 2 秒出字',
  };

  /// 密钥归属的平台
  static const vendors = {
    qwen4: 'dashscope',
    doubao: 'doubao_speech',
    paraformer: 'dashscope',
    mimo: 'mimo',
  };
}
