/// 工作时值得她轻轻说一句的时刻。
enum WorkMoment {
  /// 同一个报错盯了好几分钟
  stuck,

  /// 盯了一阵的报错没了
  solved,

  /// 一口气忙了很久，刚停下来
  breather,
}

/// 工作陪伴里，从本机读到的窗口文字和键鼠空闲时间看出你的节奏：卡住了、解决了、忙完一段。
///
/// 只在本机判断，不联网。它只负责挑时机，说不说、说什么还是交给模型。
class WorkRhythm {
  /// 同一个报错在眼前这么久，才算卡住
  static const stuckAfter = Duration(minutes: 4);

  /// 报错在眼前待过这么久，消失了才值得替你高兴
  static const worthCheering = Duration(minutes: 2);

  /// 报错消失这么久才算真的解决（切个窗口、清个屏不算）
  static const goneFor = Duration(seconds: 25);

  /// 一口气忙这么久以后停下来，算忙完一段
  static const longStretch = Duration(minutes: 25);

  /// 停手这么久算停下来；再久就是人走开了
  static const _pauseFrom = 40, _pauseTo = 240;

  /// 停手不到这么久，仍算同一段
  static const _breakSeconds = 180;

  static final _error = RegExp(
      r'(\b\w*(?:Error|Exception)\b[^\n]{0,80}'
      r'|\b(?:error|fatal|FAILED|panic)\b\s*[:：][^\n]{0,80}'
      r'|Traceback \(most recent call last\)'
      r'|(?:编译|构建|运行|测试|提交|连接)(?:失败|出错|错误)[^\n]{0,40}'
      r'|报错[:：][^\n]{0,60})');

  String _problem = '';
  String _app = '';
  DateTime? _problemSince;
  DateTime? _problemSeen;
  final Set<String> _told = {};
  DateTime? _stretchSince;
  bool _restTold = false;

  void clear() {
    _problem = _app = '';
    _problemSince = _problemSeen = _stretchSince = null;
    _told.clear();
    _restTold = false;
  }

  /// 正在为哪个报错发愁（写进起因里），没有就是空串。
  String get problem => _problem;

  /// 从窗口文字里认出一个报错；数字、行号不同算同一个。
  static String problemIn(String text) {
    final all = _error.allMatches(text).toList();
    return all.isEmpty ? '' : all.last.group(0)!.trim();
  }

  static String _key(String problem) =>
      problem.replaceAll(RegExp(r'[\d\s]+'), '');

  /// 每次读完屏幕状态调用一次。[text] 是刚读到的窗口文字，没读到就给空串（不当作报错消失）。
  WorkMoment? update({
    required DateTime now,
    required String process,
    required int idleSeconds,
    required String text,
  }) {
    WorkMoment? moment;
    final seen = problemIn(text);
    if (seen.isNotEmpty) {
      if (_key(seen) != _key(_problem)) _problemSince = now;
      _problem = seen;
      _problemSeen = now;
      _app = process;
      if (now.difference(_problemSince!) >= stuckAfter &&
          idleSeconds < 120 &&
          _told.add(_key(seen))) {
        moment = WorkMoment.stuck;
      }
    } else if (_problem.isNotEmpty && text.isNotEmpty && process == _app) {
      // 还在出错的那个软件里、读到了别的文字：报错真的不见了
      if (now.difference(_problemSeen!) >= goneFor) {
        if (_problemSeen!.difference(_problemSince!) >= worthCheering) {
          moment = WorkMoment.solved;
        }
        _problem = '';
        _problemSince = _problemSeen = null;
      }
    }

    final since = _stretchSince;
    if (idleSeconds < 20) {
      _stretchSince ??= now;
    } else if (since != null) {
      if (moment == null &&
          !_restTold &&
          idleSeconds >= _pauseFrom &&
          idleSeconds <= _pauseTo &&
          now.difference(since) >= longStretch) {
        _restTold = true;
        moment = WorkMoment.breather;
      }
      if (idleSeconds >= _breakSeconds) {
        _stretchSince = null;
        _restTold = false;
      }
    }
    return moment;
  }
}
