import 'dart:async';
import 'dart:io';
import 'dart:convert';
import '../../core/theme.dart';
import '../../data/app_log.dart';
import '../../data/custom_vrm_store.dart';
import '../../domain/audio_playback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shelf/shelf_io.dart' as io;

// Conditional import for webview
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_windows/webview_windows.dart';

final poseVersionProvider = StateProvider<int>((ref) => 0);

enum Emotion {
  happy,
  shy,
  angry,
  sad,
  surprised,
  neutral,
  refuse,
  thankful,
}

const Map<Emotion, String> emotionExprNames = {
  Emotion.happy: 'happy',
  Emotion.shy: 'shy',
  Emotion.angry: 'angry',
  Emotion.sad: 'sad',
  Emotion.surprised: 'surprised',
  Emotion.neutral: 'neutral',
  Emotion.refuse: 'refuse',
  Emotion.thankful: 'thankful',
};

const Map<Emotion, String> emotionToBodyLang = {
  Emotion.happy: 'happy',
  Emotion.shy: 'shy',
  Emotion.angry: 'angry',
  Emotion.sad: 'sad',
  Emotion.surprised: 'surprised',
  Emotion.neutral: 'neutral',
  Emotion.refuse: 'refuse',
  Emotion.thankful: 'thankful',
};

class AvatarDisplay extends StatefulWidget {
  final String characterName;
  final String? modelPath;
  final Emotion currentEmotion;
  final VoidCallback? onTap;
  final int poseVersion;
  final String? backgroundId;
  final String backgroundMotion;

  /// 她的 3D 房间（assets/scenes/ 下的目录名）；为空时用 2D 背景。
  final String? roomId;

  /// 房间里的光线：day / dusk / night / late。
  final String roomLight;

  /// 房间窗外的天气（RoomWeather 的名字）和今天的节日布置（RoomFestival 的名字，空的是平常日子）
  final String roomWeather;
  final String roomFestival;

  /// Action label (wave, nod, clap, …) that the AI returned with its reply.
  /// When this changes we play the matching motion clip in the VRM viewer.
  final String? action;
  final VoidCallback? onAudioStarted;
  final ValueChanged<String>? onInteractionState;
  final bool studyQuiet;

  /// 你正在打游戏：每秒少画一半，把性能让给游戏。
  final bool lowPower;

  /// 她说话的音量（0~1）：陪你工作、学习时压低一点。
  final double speechVolume;

  /// 画面右侧被面板盖住的宽度（逻辑像素）；形象会往左让出这块。
  final double stageInset;

  /// 去掉背景的桌宠：没有背景，镜头取到全身。
  final bool petView;

  /// 桌宠时她在画面里占的范围（逻辑像素），变了就告诉外面。
  final ValueChanged<Rect>? onPetBox;

  /// 窗口被藏起来了（打游戏时只留声音）：这时不渲染画面，不跟游戏抢显卡。
  final bool windowHidden;

  /// 窗口还开着，但被别的窗口整个盖住了：不画，也不放掉显存，露出来马上接着画
  final bool windowCovered;

  /// 你正在对她说话（按着说话键、开放麦正在收音）：她侧耳听、时不时点头。
  final bool listening;

  /// 你正在输入框里打字：她微微凑近、看着你。
  final bool attentive;

  /// 她这阵子的心情：-1（很低落）~ 1（很开心），脸上留一点底色、待机挑哪个小动作跟着变。
  final double moodValence;

  /// 心情带的是哪种：'happy' | 'sad' | 'angry'，平常时为空
  final String moodTone;

  /// 你摸了摸她的头（`pat`）、戳了戳她的脸（`poke`）、点了房间里的东西（`use`）；
  /// 第二个参数是这一小会儿里连着碰了几下，`use` 时第三个参数是她去做的那段动作（`sit_pet`……）。
  final void Function(String kind, int count, String deed)? onTouch;

  /// 她在自己房间里：画面上是哪间、什么光线、正在做什么（`<房间>|<时段>|<动作>`，不在房间里是空的）。
  final ValueChanged<String>? onRoomState;

  /// 3D 拍照棚生成的 `data:image/png;base64,...` 回调。
  final ValueChanged<String>? onPhotoData;

  const AvatarDisplay({
    super.key,
    required this.characterName,
    this.modelPath,
    this.currentEmotion = Emotion.neutral,
    this.onTap,
    this.poseVersion = 0,
    this.backgroundId,
    this.backgroundMotion = 'gentle',
    this.roomId,
    this.roomLight = 'day',
    this.roomWeather = 'clear',
    this.roomFestival = '',
    this.action,
    this.onAudioStarted,
    this.onInteractionState,
    this.studyQuiet = false,
    this.lowPower = false,
    this.speechVolume = 1,
    this.stageInset = 0,
    this.petView = false,
    this.onPetBox,
    this.windowHidden = false,
    this.windowCovered = false,
    this.listening = false,
    this.attentive = false,
    this.moodValence = 0,
    this.moodTone = '',
    this.onTouch,
    this.onRoomState,
    this.onPhotoData,
  });

  @override
  State<AvatarDisplay> createState() => _AvatarDisplayState();
}

class _AvatarDisplayState extends State<AvatarDisplay>
    with WidgetsBindingObserver {
  static const _focusChannel = MethodChannel('ai_girlfriend/window_focus');

  /// 应用窗口此刻看不看得见（最小化、被藏起来时为 false）。
  bool _appVisible = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    if (visible == _appVisible) return;
    _appVisible = visible;
    unawaited(_applyRenderActive());
  }

  /// 看不见她的时候（最小化、打游戏时藏起来）页面不渲染画面，只让声音、口型和动作的
  /// 进度照常走；回来时接着渲染。
  static const normalFps = 60, lowPowerFps = 25;
  Future<void> _applyRenderActive() async {
    if (!_vrmReady) return;
    try {
      await _runScript(
          'window.setRenderActive?.(${_appVisible && !widget.windowHidden});');
      await _runScript(
          'window.setRenderCovered?.(${widget.windowCovered});');
      await _runScript(
          'window.setRenderCap?.(${widget.lowPower ? lowPowerFps : normalFps});');
    } catch (error) {
      debugPrint('VRM: Render switch unavailable: $error');
    }
  }

  Future<void> _restoreInputFocus() async {
    if (!Platform.isWindows || !mounted) return;
    try {
      await _focusChannel.invokeMethod<bool>('restoreInputFocus');
    } on PlatformException catch (error) {
      debugPrint('VRM: Could not restore input focus: $error');
    } on MissingPluginException {
      // Widget tests do not host the Windows runner.
    }
  }

  Future<bool> startHighFive() async {
    if (!_vrmReady) return false;
    if (_windowsCtrl != null) {
      return await _windowsCtrl!
              .executeScript('window.startHighFive?.() === true') ==
          true;
    } else if (_mobileCtrl != null) {
      final res = await _mobileCtrl!
          .runJavaScriptReturningResult('window.startHighFive?.() === true');
      return res == true || res == 'true';
    }
    return false;
  }

  /// 桌宠被拎起来了：这一下不算戳她
  Future<void> cancelTouch() => _runScript('window.cancelTouch?.();');

  Future<void> cancelHighFive() => _runScript('window.cancelHighFive?.();');

  Future<void> celebrateStudyCompletion(String? replyId) =>
      _runScript('window.celebrateStudyCompletion?.(${jsonEncode(replyId)});');

  Future<void> celebrateBackground() =>
      _runScript('window.companionBackground?.celebrate?.();');

  Future<void> setAmbientTrack(String id, bool enabled, double volume) =>
      _runScript(
          'window.ambientNoise?.setTrack(${jsonEncode(id)}, $enabled, ${volume.clamp(0.0, 1.0).toStringAsFixed(3)});');

  Future<void> setAmbientMaster(double volume) => _runScript(
      'window.ambientNoise?.setMasterVolume(${volume.clamp(0.0, 1.0).toStringAsFixed(3)});');

  Future<void> setAmbientTimer(int minutes) =>
      _runScript('window.ambientNoise?.setTimerMinutes($minutes);');

  Future<void> stopAllAmbient() =>
      _runScript('window.ambientNoise?.stopAll();');

  Future<void> setCameraPreset(String preset) =>
      _runScript('window.setCameraPreset?.(${jsonEncode(preset)});');

  Future<void> setStudio(bool on) => _runScript('window.setStudio?.($on);');

  /// 照相棚里换动作：她摆到最好看的那一下停住，表情一直保持着。
  Future<void> studioPose(String action, String emotion) => _runScript(
      'window.studioPose?.(${jsonEncode(action)}, ${jsonEncode(emotion)});');

  Future<void> studioFace(String emotion) =>
      _runScript('window.studioFace?.(${jsonEncode(emotion)});');

  Future<void> capturePhoto() => _runScript('window.capturePhoto?.();');

  Future<void> _applyStudyQuiet() async {
    try {
      await _runScript('window.setStudyQuiet?.(${widget.studyQuiet});');
      await _runScript('window.setSpeechVolume?.(${widget.speechVolume});');
    } catch (error) {
      debugPrint('VRM: Study mode unavailable: $error');
    }
  }

  Future<void> _applyStageInset() async {
    try {
      await _runScript('window.setStageInset?.(${widget.stageInset});');
    } catch (error) {
      debugPrint('VRM: Stage inset unavailable: $error');
    }
  }

  Future<void> _applyPetView() async {
    try {
      await _runScript('window.setPetView?.(${widget.petView});');
    } catch (error) {
      debugPrint('VRM: Pet view unavailable: $error');
    }
  }

  /// 页面发来的她的范围：`petbox:左,上,宽,高`。
  void _handlePetBox(String message) {
    final numbers = message
        .substring('petbox:'.length)
        .split(',')
        .map(double.tryParse)
        .toList();
    if (!mounted || numbers.length != 4 || numbers.contains(null)) return;
    widget.onPetBox?.call(Rect.fromLTWH(
        numbers[0]!, numbers[1]!, numbers[2]!, numbers[3]!));
  }

  Future<void> _applyBackgroundMotion() async {
    try {
      await _runScript(
          'window.companionBackground?.setMotionMode(${jsonEncode(widget.backgroundMotion)});');
    } catch (error) {
      debugPrint('[Avatar] Background motion unavailable: $error');
    }
  }

  /// 把“你在说话 / 你在打字”、她的心情告诉页面，她据此摆出在听的样子、脸上带点心情。
  Future<void> _applyAttention() async {
    if (!_vrmReady) return;
    try {
      await _runScript('window.setListening?.(${widget.listening});'
          'window.setAttentive?.(${widget.attentive});'
          'window.setMood?.(${widget.moodValence.toStringAsFixed(2)},'
          '${jsonEncode(widget.moodTone)});');
    } catch (error) {
      debugPrint('VRM: Attention state unavailable: $error');
    }
  }

  /// 页面发来的“摸头 / 戳脸 / 点了桌上的东西”：`touch:pat:2`、`touch:use:1:sit_pet`。
  void _handleTouchMessage(String message) {
    if (!mounted || !message.startsWith('touch:')) return;
    final parts = message.split(':');
    if (parts.length < 2) return;
    final kind = parts[1];
    if (!const {'pat', 'poke', 'use'}.contains(kind)) return;
    final count = parts.length > 2 ? int.tryParse(parts[2]) ?? 1 : 1;
    widget.onTouch?.call(kind, count, parts.length > 3 ? parts[3] : '');
  }

  void _handleInteractionMessage(String message) {
    if (message.startsWith('touch:')) return _handleTouchMessage(message);
    if (message.startsWith('petbox:')) return _handlePetBox(message);
    if (message.startsWith('room:')) {
      if (mounted) widget.onRoomState?.call(message.substring('room:'.length));
      return;
    }
    if (!mounted || !message.startsWith('interaction:')) return;
    final state = message.substring('interaction:'.length);
    if (const {'idle', 'preparing', 'raising', 'waiting', 'hit', 'returning'}
        .contains(state)) {
      widget.onInteractionState?.call(state);
      if (state == 'hit' || state == 'idle') unawaited(_restoreInputFocus());
    }
  }

  // For Windows
  WebviewController? _windowsCtrl;

  // For mobile
  WebViewController? _mobileCtrl;

  AudioPlayback? _playback;
  int _audioGeneration = 0;

  Future<void> _runScript(String script) async {
    if (_windowsCtrl != null) {
      await _windowsCtrl!
          .executeScript(script)
          .timeout(const Duration(seconds: 5));
    } else if (_mobileCtrl != null) {
      await _mobileCtrl!
          .runJavaScript(script)
          .timeout(const Duration(seconds: 5));
    } else {
      throw StateError('播放器尚未就绪，请等待角色加载后重试');
    }
  }

  Future<void> stopAudio() async {
    ++_audioGeneration;
    _playback?.cancel();
    _playback = null;
    if (_windowsCtrl != null || _mobileCtrl != null) {
      await _runScript('window.stopCurrentAudio?.();');
    }
  }

  Future<void> playAudio(Uint8List bytes, {String? reactionId}) async {
    final generation = ++_audioGeneration;
    _playback?.cancel();
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!_vrmReady &&
        mounted &&
        !_loadFailed &&
        generation == _audioGeneration &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted || generation != _audioGeneration) return;
    if (!_vrmReady) throw StateError('角色播放器加载未完成，请加载后重试语音');
    final directory = await getApplicationDocumentsDirectory();
    if (!mounted || generation != _audioGeneration) return;
    final id = '${DateTime.now().microsecondsSinceEpoch}_$generation';
    final file = File('${directory.path}/vrm/speech_$id.wav');
    AudioPlayback? playback;
    try {
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted || generation != _audioGeneration) return;
      playback = AudioPlayback(id, bytes, onStarted: () {
        if (mounted && generation == _audioGeneration) {
          widget.onAudioStarted?.call();
        }
      });
      _playback = playback;
      // Listen before dispatch: events can arrive while executeScript is pending.
      await Future.wait<void>([
        playback.done,
        _runScript(
            'window.playSpeech(${jsonEncode('http://127.0.0.1:$_port/speech_$id.wav')},${jsonEncode(id)},${jsonEncode(reactionId)});'),
      ], eagerError: true);
    } finally {
      playback?.cancel();
      if (identical(_playback, playback)) _playback = null;
      try {
        if (mounted) {
          await _runScript('window.stopAudioRequest?.(${jsonEncode(id)});');
        }
      } catch (_) {/* The original playback error is reported to the caller. */}
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  /// 正在边合成边播放的音频流，按文件名登记，由本地服务器以分块方式转发给播放器。
  static final Map<String, ({Stream<List<int>> audio, String mime})> _liveAudio =
      {};

  /// 播放一条边合成边到达的音频流。第一段音频已经到了再调用，
  /// 播放结束（或被打断）时完成。
  ///
  /// [format] 为 'pcm'（16 位小端单声道，采样率 [sampleRate]）时，播放器用
  /// Web Audio 把收到的每一块直接排队播放，第一块到了就出声；'mp3' 交给
  /// `<audio>` 元素，要先缓冲一段才开始播。
  Future<void> playAudioStream(Stream<List<int>> audio,
      {String? reactionId, String format = 'mp3', int sampleRate = 24000}) async {
    final generation = ++_audioGeneration;
    _playback?.cancel();
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!_vrmReady &&
        mounted &&
        !_loadFailed &&
        generation == _audioGeneration &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted || generation != _audioGeneration) return;
    if (!_vrmReady) throw StateError('角色播放器加载未完成，请加载后重试语音');
    final id = '${DateTime.now().microsecondsSinceEpoch}_$generation';
    final pcm = format == 'pcm';
    final name = pcm ? 'live_$id.pcm' : 'live_$id.mp3';
    _liveAudio[name] =
        (audio: audio, mime: pcm ? 'application/octet-stream' : 'audio/mpeg');
    AudioPlayback? playback;
    try {
      // 流的总时长事先不知道：传空数据，让播放超时按最长时长计算
      playback = AudioPlayback(id, Uint8List(0), onStarted: () {
        if (mounted && generation == _audioGeneration) {
          widget.onAudioStarted?.call();
        }
      });
      _playback = playback;
      await Future.wait<void>([
        playback.done,
        _runScript(pcm
            ? 'window.playSpeechPcm(${jsonEncode('http://127.0.0.1:$_port/$name')},${jsonEncode(id)},${jsonEncode(reactionId)},$sampleRate);'
            : 'window.playSpeech(${jsonEncode('http://127.0.0.1:$_port/$name')},${jsonEncode(id)},${jsonEncode(reactionId)});'),
      ], eagerError: true);
    } finally {
      playback?.cancel();
      if (identical(_playback, playback)) _playback = null;
      _liveAudio.remove(name);
      try {
        if (mounted) {
          await _runScript('window.stopAudioRequest?.(${jsonEncode(id)});');
        }
      } catch (_) {/* The original playback error is reported to the caller. */}
    }
  }

  bool _vrmReady = false;
  bool _loadFailed = false;
  String _lastError = '';
  static HttpServer? _server;
  static int _port = 0;

  /// Chromium 拒绝访问的端口里，可能落在系统动态端口范围内的那些。
  static const _browserBlockedPorts = {
    1719, 1720, 1723, 2049, 3659, 4045, 5060, 5061, 6000, 6566, 6665, 6666,
    6667, 6668, 6669, 6697, 10080,
  };
  StreamSubscription<dynamic>? _webMessageSub;

  /// Public accessors so parent can send JS commands to the WebView
  WebviewController? get windowsController => _windowsCtrl;
  WebViewController? get mobileController => _mobileCtrl;

  static const _charModels = {
    '温柔学姐': 'senpai.vrm',
    '活泼青梅': 'genki.vrm',
    '傲娇同桌': 'tsundere.vrm',
    '知性御姐': 'oneesan.vrm',
    '治愈邻家': 'iyashi.vrm',
    '拉姆': 'ram.vrm',
    '蕾姆': 'rem.vrm',
  };
  static const _jsFiles = [
    'three.module.js',
    'three-vrm.module.js',
    'three-vrm-animation.module.js',
    'GLTFLoader.js',
    'OrbitControls.js',
    'BufferGeometryUtils.js',
  ];
  static const _vrmaFiles = [
    'angry.vrma',
    'clapping.vrma',
    'happy idle.vrma',
    'Head Shake idle.vrma',
    'idle.vrma',
    'sad idle.vrma',
    'Shaking Head No.vrma',
    'Standing Greeting.vrma',
    'Thankful.vrma',
    'Yawn.vrma',
    // Mixamo 真人动作（tool/mixamo_to_vrma.py 转换），用法见 gesture-library.js 的 M
    'mx_agreeing.vrma',
    'mx_blow_a_kiss.vrma',
    'mx_cheering.vrma',
    'mx_hard_head_nod.vrma',
    'mx_laughing.vrma',
    'mx_pointing.vrma',
    'mx_quick_formal_bow.vrma',
    'mx_reacting.vrma',
    'mx_salute.vrma',
    'mx_shrugging.vrma',
    'mx_talking.vrma',
    'mx_thinking.vrma',
    'mx_waving.vrma',
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initVRM();
    if (Platform.isWindows) {
      _watchdog =
          Timer.periodic(watchEvery, (_) => unawaited(_checkAlive()));
    }
  }

  // ---- 她的画面崩掉了自己恢复 ----

  /// 每隔这么久问一次页面还活着没有；连着 [_badLimit] 次不对才重来，
  /// 电脑一时卡住不算。
  static const watchEvery = Duration(seconds: 5);
  static const _badLimit = 3;
  Timer? _watchdog;
  bool _checking = false;
  int _badChecks = 0;

  /// 最近自动恢复的时间：短时间里反复崩就不再自己来，改成显示“重新加载”
  final List<DateTime> _recoveries = [];

  Future<void> _checkAlive() async {
    final controller = _windowsCtrl;
    if (_checking || controller == null) return;
    if (!_vrmReady || _loadFailed) {
      _badChecks = 0;
      return;
    }
    _checking = true;
    Object? state;
    try {
      // 页面进程没了以后，里面会换成一张空白页：没有这个函数也算不对
      state = await controller
          .executeScript(
              'typeof window.pageHealth === "function" ? window.pageHealth() : "gone"')
          .timeout(const Duration(seconds: 4));
    } catch (error) {
      state = '没有反应';
    } finally {
      _checking = false;
    }
    if (!mounted || !_vrmReady || !identical(controller, _windowsCtrl)) return;
    if (state == 'ok') {
      _badChecks = 0;
      return;
    }
    // 画面已经确定丢了，不用再等
    if (++_badChecks < _badLimit && state != 'lost') return;
    _badChecks = 0;
    AppLog.error('形象', '画面丢了（$state），自动重新加载', null);
    final now = DateTime.now();
    _recoveries
      ..removeWhere((at) => now.difference(at) > const Duration(minutes: 10))
      ..add(now);
    if (_recoveries.length > 3) {
      setState(() {
        _vrmReady = false;
        _loadFailed = true;
        _pageReady = false;
        _lastError = '反复崩溃';
      });
      return;
    }
    await _rebuild();
  }

  /// 传给页面的字符串一律按 JSON 转义：自定义角色的名字里带引号、反斜杠时，
  /// 原来直接拼出来的脚本是坏的，形象永远加载不出来。
  static String _js(String? value) => jsonEncode(value);

  /// 页面本身（viewer.html）已经加载好、可以接受 loadModel。
  bool _pageReady = false;
  int _loadAttempt = 0;

  /// 开始加载一个模型时计时：太久没好就显示失败（可以点“重新加载”）。
  void _armLoadTimeout() {
    final attempt = ++_loadAttempt;
    Future.delayed(const Duration(seconds: 20), () {
      if (attempt == _loadAttempt && !_vrmReady && !_loadFailed && mounted) {
        debugPrint('VRM: Loading timeout');
        setState(() {
          _loadFailed = true;
          _lastError = '加载超时';
        });
      }
    });
  }

  /// 页面报了错。模型还没加载好时算加载失败；已经加载好之后的脚本报错只记日志——
  /// 一次偶发的报错不该把正常显示的她盖成“加载失败”。
  void _onViewerError(String message) {
    debugPrint('VRM: Error: $message');
    AppLog.error('形象', message, null);
    if (_vrmReady || !mounted) return;
    setState(() {
      _loadFailed = true;
      _lastError = message;
    });
  }

  /// 失败页上的“重新加载”。页面还在就只重新加载模型，页面都没起来就整个重来。
  /// 给你看的说法；原始错误写在 app.log 里。
  String get _friendlyError => _lastError.contains('WebView')
      ? 'WebView2 组件启动失败。请重新加载，如仍无效请重启电脑。'
      : _lastError.contains('超时')
          ? '加载超时，电脑可能正忙，请重试。'
          : _lastError.contains('反复崩溃')
          ? '显卡或内嵌浏览器多次出错。请关闭占用显存的程序后重新加载。文字和语音聊天不受影响。'
          : '模型加载失败，请重试。文字聊天不受影响。';

  Future<void> _retryLoad() async {
    if (_pageReady && (_windowsCtrl != null || _mobileCtrl != null)) {
      await _reloadModel();
      return;
    }
    await _rebuild();
  }

  /// 连同内嵌浏览器一起重来。
  Future<void> _rebuild() async {
    ++_audioGeneration;
    _playback?.cancel();
    _playback = null;
    final old = _windowsCtrl;
    setState(() {
      _vrmReady = false;
      _loadFailed = false;
      _lastError = '';
      _pageReady = false;
      _windowsCtrl = null;
      _mobileCtrl = null;
    });
    await _webMessageSub?.cancel();
    _webMessageSub = null;
    try {
      await old?.dispose().timeout(const Duration(seconds: 3));
    } catch (_) {/* 还没初始化好、或者已经崩掉的控制器 */}
    if (!mounted) return;
    await _initVRM();
  }

  /// Windows 上打包进应用的资源就是 exe 旁边 data/flutter_assets 里的普通文件，
  /// 可以直接比大小；其他平台（资源在安装包里）没法便宜地比，返回 null。
  static File? _bundledAsset(String assetKey) {
    if (!Platform.isWindows) return null;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final encoded = assetKey.split('/').map(Uri.encodeComponent).join('/');
    return File('$exeDir/data/flutter_assets/$encoded');
  }

  /// 把打包的资源复制到 [target]。已经有、而且和打包的那份一样时跳过（几十 MB 的
  /// 模型不用每次启动都重写）；打包的那份换过了（大小不同，或者 [checkTime] 时比
  /// 复制出来的那份新）就覆盖。
  ///
  /// 原来是“已存在就不复制”：重新转换的动作、换过的模型、升级的 three 库只要文件名
  /// 没变，装过一次的机器上就永远是旧的。
  static Future<void> _syncAsset(String assetKey, File target,
      {bool checkTime = false}) async {
    if (await target.exists()) {
      final bundled = _bundledAsset(assetKey);
      if (bundled == null || !await bundled.exists()) return;
      final same = await bundled.length() == await target.length();
      final newer = checkTime &&
          (await bundled.lastModified()).isAfter(await target.lastModified());
      if (same && !newer) return;
      debugPrint('VRM: Refreshing changed asset: $assetKey');
    }
    final data = await rootBundle.load(assetKey);
    await target.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true);
  }

  Future<void> _initVRM() async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final vrmDir = Directory('${appDir.path}/vrm');
      if (!await vrmDir.exists()) await vrmDir.create(recursive: true);

      debugPrint('VRM: Initializing VRM viewer...');

      // 停掉旧服务器，避免目录冲突
      if (_server != null) {
        await _server!.close(force: true);
        _server = null;
        debugPrint('VRM: Closed old server');
      }

      // 模型文件：没有、或者打包的那份换过了才复制（避免每次启动都覆盖几十MB的文件）
      for (final e in _charModels.entries) {
        await _syncAsset(
            'assets/models/${e.value}', File('${vrmDir.path}/${e.value}'));
      }
      // three 等库文件：同上
      final jsDir = Directory('${vrmDir.path}/js');
      if (!await jsDir.exists()) await jsDir.create(recursive: true);
      for (final f in _jsFiles) {
        await _syncAsset('assets/web/js/$f', File('${jsDir.path}/$f'),
            checkTime: true);
      }

      // Application-owned code must be refreshed so installed builds use new tuning.
      for (final name in [
        'lip-sync.js',
        'emotion-driver.js',
        'high-five.js',
        'gesture-library.js',
        'stand-motion.js',
        'eye-life.js',
        'presence.js',
        'scene-light.js',
        'gpu-textures.js',
        'room-weather.js',
        'room-decor.js',
        'room-scene.js',
        'companion-background.js',
        'ambient-noise.js',
      ]) {
        final data = await rootBundle.load('assets/web/js/$name');
        await File('${jsDir.path}/$name')
            .writeAsBytes(data.buffer.asUint8List());
      }

      // 动作文件：没有、或者打包的那份换过了（比如重新转换过）才复制
      final animDir = Directory('${vrmDir.path}/animations');
      if (!await animDir.exists()) await animDir.create(recursive: true);
      for (final f in _vrmaFiles) {
        await _syncAsset('assets/animations/$f', File('${animDir.path}/$f'),
            checkTime: true);
      }
      // 3D 房间：网格、每个时段的贴图、在这间房里做的动作。按清单来，房间里加了文件不用改这里
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      for (final key in manifest
          .listAssets()
          .where((key) => key.startsWith('assets/scenes/'))) {
        final file =
            File('${vrmDir.path}/${key.substring('assets/'.length)}');
        if (!await file.parent.exists()) {
          await file.parent.create(recursive: true);
        }
        await _syncAsset(key, file, checkTime: true);
      }
      // 环境白噪音真实立体声录音素材（按需供 Web Audio fetch 解码循环播放）
      final audioDir = Directory('${vrmDir.path}/audio');
      if (!await audioDir.exists()) await audioDir.create(recursive: true);
      for (final f in const [
        'rain.mp3',
        'fireplace.mp3',
        'ocean.mp3',
        'cafe.mp3',
        'forest.mp3',
      ]) {
        await _syncAsset('assets/web/audio/$f', File('${audioDir.path}/$f'),
            checkTime: true);
      }
      // 强制覆盖 HTML
      final html = await rootBundle.loadString('assets/web/vrm_viewer.html');
      await File('${vrmDir.path}/viewer.html').writeAsString(html);
      debugPrint('VRM: All files copied');

      // Start server
      if (_server == null) {
        final rootCanonical = vrmDir.resolveSymbolicLinksSync();
        Future<shelf.Response> handler(shelf.Request request) async {
          final corsOrigin = 'http://127.0.0.1:$_port';
          final live = _liveAudio.remove(request.url.path);
          if (live != null) {
            // 流式语音：收到一块转发一块，不等凑满缓冲区
            return shelf.Response.ok(live.audio, headers: {
              'Content-Type': live.mime,
              'Access-Control-Allow-Origin': corsOrigin,
              'Cache-Control': 'no-store',
            }, context: {
              'shelf.io.buffer_output': false
            });
          }
          final segments = request.url.pathSegments;
          if (segments.isEmpty ||
              segments.any((s) => s.isEmpty || s == '.' || s == '..' || s.contains(':') || s.contains('\\'))) {
            return shelf.Response.forbidden('');
          }
          final p = '${vrmDir.path}/${segments.join('/')}';
          final f = File(p);
          debugPrint('VRM Server: Request for: ${request.url.path}');
          if (await f.exists()) {
            final resolved = f.resolveSymbolicLinksSync();
            final prefix = rootCanonical.endsWith(Platform.pathSeparator)
                ? rootCanonical
                : '$rootCanonical${Platform.pathSeparator}';
            if (!resolved.startsWith(prefix)) {
              return shelf.Response.forbidden('');
            }
            final length = await f.length();
            final mime = p.endsWith('.vrm') || p.endsWith('.glb')
                ? 'application/octet-stream'
                : p.endsWith('.vrma')
                    ? 'application/octet-stream'
                    : p.endsWith('.js')
                        ? 'application/javascript'
                        : p.endsWith('.html')
                            ? 'text/html; charset=utf-8'
                            : p.endsWith('.wav')
                                ? 'audio/wav'
                                : p.endsWith('.mp3')
                                    ? 'audio/mpeg'
                                    : p.endsWith('.webp')
                                        ? 'image/webp'
                                        : p.endsWith('.json')
                                            ? 'application/json; charset=utf-8'
                                            : 'text/plain';
            return shelf.Response.ok(f.openRead(), headers: {
              'Content-Type': mime,
              'Content-Length': '$length',
              'Access-Control-Allow-Origin': corsOrigin,
              'Cache-Control': 'no-store',
            });
          }
          debugPrint('VRM Server: File not found: $p');
          return shelf.Response.notFound('');
        }

        // 端口由系统随机分配，偶尔会分到浏览器内核禁用的端口（例如 6000），
        // 页面会被直接拦掉、形象永远加载不出来：遇到就换一个。
        final rejected = <HttpServer>[];
        for (;;) {
          final server = await io.serve(
              handler, InternetAddress('127.0.0.1'), 0,
              shared: true);
          if (!_browserBlockedPorts.contains(server.port) ||
              rejected.length >= 8) {
            _server = server;
            break;
          }
          // 先占着不放，免得系统马上又分回同一个端口
          rejected.add(server);
        }
        for (final server in rejected) {
          await server.close(force: true);
        }
        _port = _server!.port;
        debugPrint('VRM: Server started on port: $_port');
      }

      // 优先使用 modelPath（支持内置与 custom/*.vrm 导入路径），否则按角色名查找
      final modelFile = CustomVrmStore.resolveServePath(
          widget.modelPath, widget.characterName, _charModels);
      final base = 'http://127.0.0.1:$_port';

      debugPrint('VRM: Loading viewer from: $base/viewer.html');
      debugPrint('VRM: Model file: $modelFile');

      if (Platform.isWindows) {
        // Use webview_windows for Windows
        try {
          _windowsCtrl = WebviewController();
          await _windowsCtrl!.initialize();
          // 页面自己画背景；底色透明，桌宠才能只留下她
          await _windowsCtrl!.setBackgroundColor(Colors.transparent);
          debugPrint('VRM: Windows WebView initialized');
        } catch (e) {
          debugPrint('VRM: WebView init failed: $e');
          setState(() {
            _loadFailed = true;
            _lastError = 'WebView init failed: $e';
          });
          return;
        }

        _webMessageSub = _windowsCtrl!.webMessage.listen((message) {
          if (message is String && message.startsWith('photo_data:')) {
            widget.onPhotoData?.call(message.substring('photo_data:'.length));
            return;
          }
          if (message is String) _handleInteractionMessage(message);
          debugPrint('VRM: Message from Windows WebView: $message');
          if (message is String) _playback?.handle(message);
          if (message == 'vrm_loaded') {
            debugPrint('VRM: Model loaded successfully!');
            setState(() {
              _vrmReady = true;
              _loadFailed = false;
            });
            _runScript(
                "setExpression('_emotion','${widget.currentEmotion.name}')");
            unawaited(_applyStudyQuiet());
            unawaited(_applyStageInset());
            unawaited(_applyPetView());
            unawaited(_applyRenderActive());
            unawaited(_applyAttention());
            // 设置背景
            if (widget.backgroundId != null) {
              _windowsCtrl
                  ?.executeScript('setBackground(${_js(widget.backgroundId)})');
            }
          } else if (message == 'vrm_ready') {
            _pageReady = true;
            unawaited(_applyBackgroundMotion());
            debugPrint('VRM: WebView ready, loading model: $base/$modelFile');
            // Set base URL in viewer
            _windowsCtrl!.executeScript('window._vrmBaseUrl = ${_js(base)};');
            _windowsCtrl!.executeScript(
                'window._characterName=${_js(widget.characterName)};'
                '$_roomScript'
                'loadModel(${_js('$base/$modelFile')})');
            // Add timeout to prevent infinite loading
            _armLoadTimeout();
          } else if (message is String && message.startsWith('vrm_error:')) {
            _onViewerError(message);
          }
        });

        await _windowsCtrl!.loadUrl('$base/viewer.html?wheelRouting=flutter'
            '${widget.roomId == null ? '' : '&room=1'}'
            '&background=${Uri.encodeQueryComponent(widget.backgroundId ?? 'dreamy_starry')}'
            '&motion=${Uri.encodeQueryComponent(widget.backgroundMotion)}');
      } else {
        // Use webview_flutter for mobile
        _mobileCtrl = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent)
          ..enableZoom(true)
          ..setNavigationDelegate(NavigationDelegate(
            onWebResourceError: (error) {
              debugPrint(
                  'VRM WebView Error: ${error.description} (${error.errorCode})');
            },
            onPageFinished: (url) {
              debugPrint('VRM WebView Page finished: $url');
            },
          ))
          ..addJavaScriptChannel('flutter', onMessageReceived: (msg) {
            if (msg.message.startsWith('photo_data:')) {
              widget.onPhotoData
                  ?.call(msg.message.substring('photo_data:'.length));
              return;
            }
            _handleInteractionMessage(msg.message);
            debugPrint('VRM: Message from Mobile WebView: ${msg.message}');
            _playback?.handle(msg.message);
            if (msg.message == 'vrm_loaded') {
              debugPrint('VRM: Model loaded successfully!');
              setState(() {
                _vrmReady = true;
                _loadFailed = false;
              });
              _runScript(
                  "setExpression('_emotion','${widget.currentEmotion.name}')");
              unawaited(_applyStudyQuiet());
              unawaited(_applyStageInset());
              unawaited(_applyPetView());
              unawaited(_applyRenderActive());
              unawaited(_applyAttention());
              // 设置背景
              if (widget.backgroundId != null) {
                _mobileCtrl?.runJavaScript(
                    'setBackground(${_js(widget.backgroundId)})');
              }
            } else if (msg.message == 'vrm_ready') {
              _pageReady = true;
              unawaited(_applyBackgroundMotion());
              debugPrint('VRM: WebView ready, loading model: $base/$modelFile');
              _mobileCtrl?.runJavaScript(
                  'window._characterName=${_js(widget.characterName)};'
                  'loadModel(${_js('$base/$modelFile')})');
              // Add timeout to prevent infinite loading
              _armLoadTimeout();
            } else if (msg.message.startsWith('vrm_error:')) {
              _onViewerError(msg.message);
            }
          })
          ..loadRequest(Uri.parse('$base/viewer.html'
              '?background=${Uri.encodeQueryComponent(widget.backgroundId ?? 'dreamy_starry')}'
              '&motion=${Uri.encodeQueryComponent(widget.backgroundMotion)}'));

        // 允许音频自动播放（口型/语音同步），无需用户手势触发
        final platformCtrl = _mobileCtrl!.platform;
        if (platformCtrl is AndroidWebViewController) {
          platformCtrl.setMediaPlaybackRequiresUserGesture(false);
        }
      }

      setState(() {});
    } catch (e) {
      debugPrint('VRM: Error initializing: $e');
      setState(() {
        _loadFailed = true;
        _lastError = e.toString();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _watchdog?.cancel();
    ++_audioGeneration;
    ++_loadAttempt;
    _playback?.cancel();
    _webMessageSub?.cancel();
    _windowsCtrl?.dispose();
    // webview_flutter 的 WebViewController 无公开 dispose，随 widget 销毁即可
    // 关闭本地 HTTP 服务器（单实例场景；重新进入页面时 _initVRM 会重新创建）
    if (_server != null) {
      _server!.close(force: true);
      _server = null;
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(AvatarDisplay old) {
    super.didUpdateWidget(old);
    if (old.backgroundMotion != widget.backgroundMotion && _vrmReady) {
      unawaited(_applyBackgroundMotion());
    }
    if (old.stageInset != widget.stageInset && _vrmReady) {
      unawaited(_applyStageInset());
    }
    if (old.petView != widget.petView && _vrmReady) {
      unawaited(_applyPetView());
    }
    if (old.windowHidden != widget.windowHidden ||
        old.windowCovered != widget.windowCovered ||
        old.lowPower != widget.lowPower) {
      unawaited(_applyRenderActive());
    }
    if (old.listening != widget.listening ||
        old.attentive != widget.attentive ||
        old.moodValence != widget.moodValence ||
        old.moodTone != widget.moodTone) {
      unawaited(_applyAttention());
    }
    if (old.speechVolume != widget.speechVolume && _vrmReady) {
      _runScript('window.setSpeechVolume?.(${widget.speechVolume});');
    }
    if (old.studyQuiet != widget.studyQuiet && _vrmReady) {
      unawaited(_applyStudyQuiet());
      unawaited(_applyStageInset());
    }
    if (old.characterName != widget.characterName ||
        old.modelPath != widget.modelPath) {
      _reloadModel();
      return;
    }
    if (old.currentEmotion != widget.currentEmotion && _vrmReady) {
      final e = emotionToBodyLang[widget.currentEmotion] ?? 'neutral';
      if (Platform.isWindows) {
        _windowsCtrl?.executeScript("setExpression('_emotion','$e')");
      } else {
        _mobileCtrl?.runJavaScript("setExpression('_emotion','$e')");
      }
    }
    // 进出房间、换光线
    if (_pageReady &&
        (old.roomId != widget.roomId ||
            old.roomLight != widget.roomLight ||
            old.roomWeather != widget.roomWeather ||
            old.roomFestival != widget.roomFestival)) {
      if (Platform.isWindows) {
        _windowsCtrl?.executeScript(_roomScript);
      } else {
        _mobileCtrl?.runJavaScript(_roomScript);
      }
    }
    // 背景变化时立即应用
    if (old.backgroundId != widget.backgroundId &&
        _vrmReady &&
        widget.backgroundId != null) {
      if (Platform.isWindows) {
        _windowsCtrl
            ?.executeScript('setBackground(${_js(widget.backgroundId)})');
      } else {
        _mobileCtrl?.runJavaScript('setBackground(${_js(widget.backgroundId)})');
      }
    }
  }

  /// 进她的房间（或者离开）。放在加载模型之前：页面会等房间好了再让她进场，直接坐在桌前。
  String get _roomScript => widget.roomId == null
      ? 'window.setRoom?.(null);'
      : 'window.setRoomOutside?.(${_js(widget.roomWeather)}, ${_js(widget.roomFestival)});'
          'window.setRoom?.(${_js(widget.roomId)}, ${_js(widget.roomLight)});';

  Future<void> _reloadModel() async {
    await stopAudio();
    if (!mounted) return;
    setState(() {
      _vrmReady = false;
      _loadFailed = false;
      _lastError = '';
    });
    _armLoadTimeout();
    final m = CustomVrmStore.resolveServePath(
        widget.modelPath, widget.characterName, _charModels);
    final url = 'http://127.0.0.1:$_port/$m';

    final script = 'window._characterName=${_js(widget.characterName)};'
        '$_roomScript'
        'loadModel(${_js(url)})';
    if (Platform.isWindows) {
      _windowsCtrl?.executeScript(script);
    } else {
      _mobileCtrl?.runJavaScript(script);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        HapticFeedback.lightImpact();
        unawaited(_restoreInputFocus());
        widget.onTap?.call();
      },
      child: Container(
        width: double.infinity,
        height: double.infinity,
        color: widget.petView ? Colors.transparent : AppTheme.bgLight,
        child: Stack(fit: StackFit.expand, children: [
          // WebView for Windows
          if (Platform.isWindows && _windowsCtrl != null)
            // 桌宠画得很小：按两倍细画再缩，头发丝和描边才不糊
            Webview(_windowsCtrl!,
                scaleFactor: widget.petView
                    ? MediaQuery.devicePixelRatioOf(context) * 2
                    : null,
                filterQuality:
                    widget.petView ? FilterQuality.medium : FilterQuality.none),
          // WebView for mobile
          if (!Platform.isWindows && _mobileCtrl != null)
            WebViewWidget(controller: _mobileCtrl!),
          // Loading indicator：加载时是一行柔和的小提示，加载好以后淡出
          // （页面那边她也是淡入的，不再是转圈一下子换成人）
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: !_vrmReady && !_loadFailed ? 1 : 0,
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOut,
              // 加载好以后转圈看不见了，但它的动画还会一直跑、让整个界面不停重画
              // （200 Hz 的屏上多占三成 CPU）：加载好就把它停掉
              child: TickerMode(
                enabled: !_vrmReady && !_loadFailed,
                child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppTheme.popup.withOpacity(.9),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x14000000),
                          blurRadius: 18,
                          offset: Offset(0, 6)),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 11),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppTheme.textSecondary)),
                      const SizedBox(width: 10),
                      Text('正在加载角色…',
                          style: TextStyle(
                              fontSize: 13, color: AppTheme.textPrimary)),
                    ]),
                  ),
                ),
              ),
              ),
            ),
          ),
          // Error indicator
          if (_loadFailed)
            Center(
                child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('加载失败',
                    style: TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(_friendlyError,
                    style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 13,
                        height: 1.6),
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                    onPressed: () => unawaited(_retryLoad()),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重新加载')),
              ]),
            )),
        ]),
      ),
    );
  }
}
