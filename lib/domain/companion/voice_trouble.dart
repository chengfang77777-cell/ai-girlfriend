import 'voice_input.dart';

/// 你按着键说了话、但没成的时候，她开口告诉你。
///
/// 打游戏、收进托盘时窗口看不见，写在窗口里的提示没人看得到。话是写好的，不问模型：
/// 你正等着，再等两三秒就更像她没理你。
class VoiceTrouble {
  VoiceTrouble(this._clock);

  final DateTime Function() _clock;

  static const _silent = <String, String>{
    'preset_01': '我这边没听到声音，你看看麦克风是不是静音了？',
    'preset_02': '诶？一点声音都没有，你麦克风是不是没开！',
    'preset_03': '没有声音。你看一下麦克风是不是静音了。',
    'preset_04': '没听到你说话，麦克风好像静音了，你看一眼。',
    'preset_05': '唔，没有听到声音，麦克风是不是关着呀？',
    'preset_06': '什么都没听到。去看看你的麦克风开了没有。',
    'preset_07': '刚才没有听到声音，麦克风是不是静音了？',
  };
  static const _stillSilent = '还是没有声音。设置里可以换一个麦克风，也能测试音量。';
  static const _noMic = '麦克风打不开，你看看有没有插好。';
  static const _failed = '刚才那句没听清，你再说一遍？';

  /// 隔了这么久再出问题，算新的一回，从头说起
  static const _forget = Duration(minutes: 5);

  VoiceProblem? _last;
  DateTime? _at;
  int _times = 0;

  /// 这一次她该说什么；同一个问题说过两遍就不再念了，返回 null。
  String? line(VoiceProblem problem, String characterId) {
    final now = _clock();
    final at = _at;
    if (problem != _last || at == null || now.difference(at) > _forget) {
      _times = 0;
    }
    _last = problem;
    _at = now;
    _times++;
    if (_times > 2) return null;
    return switch (problem) {
      VoiceProblem.silent when _times == 2 => _stillSilent,
      VoiceProblem.silent => _silent[characterId] ?? _silent['preset_01'],
      VoiceProblem.noMic => _noMic,
      VoiceProblem.failed => _failed,
    };
  }

  /// 听到你说话了，问题没了。
  void solved() => _last = null;
}
