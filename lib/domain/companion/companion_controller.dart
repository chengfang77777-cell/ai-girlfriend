import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../data/api_keys.dart';
import '../../data/deepseek_api.dart';
import '../../data/desktop_bridge.dart';
import '../../data/doubao_asr.dart';
import '../../data/free_quota.dart';
import '../../data/llm_provider.dart' show qwenFreeTierMessage;
import '../../data/mimo_asr.dart' show AsrException;
import '../../data/qwen_asr.dart';
import '../../data/preset_characters.dart';
import '../../data/storage_service.dart';
import '../../data/user_profile.dart';
import '../../data/voice_log.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../../models/message.dart';
import '../character_provider.dart';
import '../chat_provider.dart';
import '../voice_provider.dart';
import 'companion_settings.dart';
import 'companion_tools.dart';
import 'daily_life.dart';
import 'game_profile.dart';
import 'history_recall.dart';
import 'memory_service.dart';
import 'pet_layout.dart';
import 'mood_service.dart';
import 'proactive_policy.dart';
import 'reminder_service.dart';
import 'timetable_service.dart';
import 'room_sense.dart';
import 'scene_tone.dart';
import 'screen_journal.dart';
import 'screen_sense.dart';
import 'companion_mode.dart';
import 'game_state/game_state_models.dart';
import 'game_state/game_state_service.dart';
import 'voice_input.dart';
import 'voice_trouble.dart';
import 'work_context_sense.dart';
import 'work_rhythm.dart';
import 'world_context.dart';

/// 主页向陪伴控制器暴露的能力：谁在聊、现在忙不忙、怎么把一句话说出来。
abstract class CompanionHost {
  Character? get companionCharacter;

  /// 她正在回复或正在说话
  bool get companionBusy;

  /// 她的声音正在播放
  bool get companionSpeaking;

  /// 此刻不该主动开口（例如陪学专注中）
  bool get companionMuted;

  /// 你正在输入框里打字（话还没发出来）：这时候她不主动插话。
  bool get companionUserTyping;

  /// 把她主动说的一句话表现出来：刷新消息、做表情动作、朗读。
  Future<void> deliverProactive(Message message);

  /// 把识别出的语音当作一条用户消息发出。
  Future<void> submitVoiceText(String text);

  /// 你多半说完了，最终识别结果还没出来：先想着怎么回 [text]。
  void prepareVoiceReply(String text);

  /// 她马上要主动说一句：先把语音连接建好。
  void warmUpSpeech();

  /// 立刻让她停止说话（你开口打断时）。
  void interruptSpeech();

  /// 给用户一条简短提示。
  void showCompanionNotice(String message);

  /// 让她说一句和聊天内容无关的话（“没听到你的声音”）：只念出来，不进聊天记录。
  void sayAside(String line);
}

/// 聊天前由控制器准备好的附加信息。
/// [image] 始终为最新单帧（保持向后兼容），[images] 为按时间顺序排列的 1~3 帧因果画面。
typedef ChatPreparation = ({
  String? context,
  Uint8List? image,
  List<Uint8List> images,

  /// 这一轮请求的特别要求（游戏陪伴才有）
  ReplyTuning? tuning,
});

/// 桌面陪伴的总控：定时读取屏幕状态、决定要不要主动开口、处理语音输入、
/// 管理窗口（桌宠小窗、全屏时隐藏、托盘）和长期记忆。
///
/// 只有调用 [start] 之后才会真正运转；单元测试和非 Windows 平台不会启动它，
/// 此时所有入口都是空操作，既有的聊天流程不受影响。
class CompanionController extends ChangeNotifier {
  CompanionController({
    required this.bridge,
    required this.storage,
    required DeepSeekApi? Function() apiOf,
    DeepSeekApi? Function()? visionOf,
    required bool Function() autoPlayOf,
    DateTime Function()? clock,
    math.Random? random,
  })  : _apiOf = apiOf,
        // 没单独指定识图模型时，语言模型能看图就让它兼任
        _visionOf = visionOf ??
            (() {
              final api = apiOf();
              return api != null && api.supportsVision ? api : null;
            }),
        _autoPlayOf = autoPlayOf,
        _clock = clock ?? DateTime.now,
        _random = random ?? math.Random() {
    try {
      _settings = CompanionSettings.load(storage);
    } catch (error) {
      debugPrint('[Companion] settings unavailable: $error');
    }
    sense = ScreenSense(bridge: bridge, journal: journal, clock: _clock);
    workContext = WorkContextSense(bridge: bridge, clock: _clock);
    gameState = GameStateService(
      bridge: bridge,
      clock: _clock,
      onPushEvent: _onPushGameEvent,
    );
    memory = MemoryService(storage, clock: _clock);
    mood = MoodService(storage, clock: _clock);
    reminders = ReminderService(storage, clock: _clock);
    timetable = TimetableService(storage, clock: _clock);
    voice = VoiceInput(
      bridge: bridge,
      recognizer: recognizer,
      onText: (text) async {
        _trouble.solved();
        await host?.submitVoiceText(text);
      },
      onState: (state) {
        // 你一开口就先把画面留下：等你说完、识别完，画面往往已经变了
        if (state == VoiceInputState.recording && _mode == CompanionMode.game) {
          unawaited(sense.captureSpeechMoment(_effective));
        }
        notifyListeners();
      },
      onError: (message) => host?.showCompanionNotice(message),
      // 打游戏、收进托盘时看不到窗口里的提示，要她开口说
      onProblem: (problem) {
        final character = host?.companionCharacter;
        if (character == null || !_autoPlayOf()) return;
        final line = _trouble.line(problem, character.id);
        if (line != null) host?.sayAside(line);
      },
      onSpeechStart: () => host?.interruptSpeech(),
      onLikelyDone: (text) => host?.prepareVoiceReply(text),
      // 她说话时开放麦不会一听到声音就打断她，要连续说满两秒
      isSpeaking: () => host?.companionSpeaking ?? false,
      isBusy: () => host?.companionBusy ?? false,
      // 外放时她说话期间不听，否则会把自己的声音当成你在说话
      canListen: () =>
          _settings.headphones || !(host?.companionSpeaking ?? false),
      onLog: (line) => VoiceLog.write('[语音输入] $line'),
      // 游戏陪伴：开放麦听到的话要喊她名字（或者正接着她刚说的话）才发给她，
      // 你跟队友说的话不发给她，也不打断她
      nameRequired: () =>
          _mode == CompanionMode.game && _settings.gameNeedsName,
      callsHer: (text) {
        final character = host?.companionCharacter;
        return character != null && CharacterNames.isCalledIn(character, text);
      },
      onOverheard: (_) {
        _lastOverheardAt = _clock();
        // 界面上“没叫她”的提示几秒后收起
        notifyListeners();
        _overheardTimer?.cancel();
        _overheardTimer = Timer(const Duration(seconds: 4), notifyListeners);
      },
    );
    _sessionStartedAt = _clock();
    _jitter = _random.nextDouble();
  }

  final DesktopBridge bridge;
  final StorageService storage;
  final DeepSeekApi? Function() _apiOf;

  /// 识图模型：截图只发给它，由它写成文字记录。
  final DeepSeekApi? Function() _visionOf;
  final bool Function() _autoPlayOf;
  final DateTime Function() _clock;
  final math.Random _random;

  // ---- 语音输入用哪个识别服务 ----

  late final _mimoAsr = AsrService(
      apiKey: () => ApiKeys(storage).read(ModelRole.asr, 'mimo'));
  late final _mimoRecognizer = BatchRecognizer(_mimoAsr);
  /// 免费额度还剩多少：用完了就换下一个识别服务。
  late final _freeQuota = FreeQuota(storage, clock: _clock);

  FallbackRecognizer _withFallback(
          String engine, String name, SpeechRecognizer primary) =>
      FallbackRecognizer(
        primary,
        _mimoRecognizer,
        onUsed: (seconds) =>
            _freeQuota.add(AsrEngines.quotaId(engine), seconds),
        onFallback: (error) {
          if (error is AsrException && error.message == qwenFreeTierMessage) {
            _freeQuota.markOut(AsrEngines.quotaId(engine));
          }
          VoiceLog.write('[语音输入] $name 识别出错，改用 MiMo：$error');
        },
      );

  late final _doubaoRecognizer = _withFallback(
    AsrEngines.doubao,
    '豆包',
    DoubaoAsr(
        apiKey: () => ApiKeys(storage).read(ModelRole.asr, 'doubao_speech'),
        // 2.5 给了热词会把相近的词也听成她的名字，平时不给；游戏里要靠名字判断是不是在跟她说
        hotwords: () =>
            _mode == CompanionMode.game ? _hotwords() : const <String>[]),
  );

  late final _qwenRecognizer = _withFallback(
    AsrEngines.qwen4,
    '千问',
    QwenAsr(
        apiKey: () => ApiKeys(storage).read(ModelRole.asr, 'dashscope'),
        hotwords: _hotwords),
  );

  late final _paraformerRecognizer = _withFallback(
    AsrEngines.paraformer,
    'Paraformer',
    QwenAsr(
        modelId: QwenAsr.paraformerModel,
        apiKey: () => ApiKeys(storage).read(ModelRole.asr, 'dashscope')),
  );

  /// 她的名字当热词：你喊她时更容易认对（游戏陪伴里要靠名字判断是不是在跟她说）
  List<String> _hotwords() {
    final character = host?.companionCharacter;
    return character == null
        ? const <String>[]
        : [
            ...CharacterNames.hotwordsOf(character),
            // 打游戏时说的多是游戏里的词（“残血”“拆包”），也当热词
            if (_mode == CompanionMode.game) ...gameProfile.terms,
          ];
  }

  /// 设置里选的语音输入；选的是「自动」时按 [AsrEngines.resolve] 挑一个还免费的。
  /// 千问、豆包识别出错时这句话自动交给 MiMo 再识别一次（填了 MiMo 密钥的话）。
  SpeechRecognizer recognizer() {
    final id = AsrEngines.resolve(
        storage.getSetting<String>(AppConstants.asrEngineKey),
        ApiKeys(storage).has,
        _freeQuota.isFree);
    return switch (id) {
      AsrEngines.doubao => _doubaoRecognizer,
      AsrEngines.qwen4 => _qwenRecognizer,
      AsrEngines.paraformer => _paraformerRecognizer,
      _ => _mimoRecognizer,
    };
  }

  final ScreenJournal journal = ScreenJournal();
  late final ScreenSense sense;
  late final WorkContextSense workContext;
  late final GameStateService gameState;
  late final MemoryService memory;

  /// 她的心情和你们的亲密度
  late final MoodService mood;

  /// 你让她到点叫你的事
  late final ReminderService reminders;

  /// 课表和作业
  late final TimetableService timetable;
  late final VoiceInput voice;
  late final _trouble = VoiceTrouble(_clock);

  /// 游戏实时状态高速轮询定时器（1.5 秒一次，仅在游戏陪伴且开启游戏感知时运行）
  Timer? _gameStateTimer;
  DateTime? _lastUrgentGameSpeechAt;
  static const urgentGameEventGap = Duration(seconds: 10);
  static const gameStatePollInterval = Duration(milliseconds: 1500);

  /// 开放麦上一次听到你在跟别人说话（游戏陪伴里没叫她）的时间
  DateTime? _lastOverheardAt;
  Timer? _overheardTimer;

  /// 你刚跟队友说完话的这一会儿，她不主动插嘴
  static const overheardQuiet = Duration(seconds: 15);
  static const _policy = ProactivePolicy();

  /// 由主页在挂载时注册
  CompanionHost? host;

  CompanionSettings _settings = const CompanionSettings();
  CompanionSettings get settings => _settings;

  /// 当前的陪伴方式。只存在内存里：每次启动都从普通聊天开始，不会一开机就截图。
  CompanionMode _mode = CompanionMode.chat;
  CompanionMode get mode => _mode;

  /// 此刻是否真的在把屏幕截图发给模型。
  bool get watchingScreen => _started && _mode.watchesScreen && !_settings.paused;

  /// 进入游戏陪伴后，过了这个时间点就把窗口藏起来。
  DateTime? _gameHideAt;

  /// 最近一次切换陪伴模式的时间（游戏/看剧高频互动用它计预热期）。
  DateTime? _modeEnteredAt;

  /// 看屏幕这件事只由陪伴模式决定，和存盘的设置无关。
  CompanionSettings get _effective =>
      _settings.copyWith(screenSense: _mode.watchesScreen);

  /// 切换陪伴方式。工作陪伴、游戏陪伴需要一个填好密钥的识图模型；不满足时
  /// 给出提示并返回 false。
  Future<bool> setMode(CompanionMode next) async {
    if (!_started) return false;
    if (next == _mode) return true;
    if (next.watchesScreen) {
      if (_apiOf() == null) {
        host?.showCompanionNotice('请先在设置中填写语言模型的 API Key');
        return false;
      }
      if (_visionOf() == null) {
        host?.showCompanionNotice(
            '${next.label}需要读取屏幕，请先在设置的「识图模型」中选择模型并填写密钥');
        return false;
      }
    }
    final previous = _mode;
    _mode = next;
    final now = _clock();
    _modeEnteredAt = now;
    // 换了场合，之前的节奏不再算数
    _ignoredCount = 0;
    _lastDeclinedAt = null;
    _appSwitchedAt = null;
    sense.resetNotes();
    // 她在上一个场合主动说过的话不再列给她看（列着“别重复”反而会让她想起游戏画面）
    _recentLines.clear();
    if (!next.watchesScreen) {
      // 退出陪伴：她看过的屏幕内容不再留着
      journal.clear();
    }
    _rhythm.clear();
    if (next != CompanionMode.work) {
      workContext.clear();
    }
    if (next != CompanionMode.game) {
      gameState.reset();
    }
    if (next == CompanionMode.game) {
      // 留三秒让界面上的提示被看到，然后藏起来，只剩声音
      _gameHideAt = now.add(const Duration(seconds: 3));
      _userForcedShow = false;
    } else {
      _gameHideAt = null;
      if (previous == CompanionMode.game && _hiddenByUs) {
        _hiddenByUs = false;
        await bridge.setWindowVisible(true);
      }
    }
    if (_settings.paused && next.watchesScreen) {
      // 点了陪伴就是想让她看着，顺手解除暂停
      _settings = _settings.copyWith(paused: false);
    }
    _restartTimer();
    _syncGameStateTimer();
    await _refreshTray();
    notifyListeners();
    await _tick();
    return true;
  }

  /// 现在的陪伴方式下，隔多久截一张图（用户在设置里调）。
  Duration get shotInterval => switch (_mode) {
        CompanionMode.game => Duration(seconds: _settings.gameShotSeconds),
        CompanionMode.watch => Duration(seconds: _settings.watchShotSeconds),
        _ => Duration(seconds: _settings.workShotSeconds),
      };

  /// 截图间隔设得比默认节拍还短时，节拍跟着缩短，否则来不及按时截图。
  Duration get _tickPeriod {
    if (!_mode.watchesScreen) return tickInterval;
    return shotInterval < tickInterval ? shotInterval : tickInterval;
  }

  void _restartTimer() {
    if (!_started) return;
    _timer?.cancel();
    _timer = Timer.periodic(_tickPeriod, (_) => unawaited(_tick()));
  }

  void _syncGameStateTimer() {
    _gameStateTimer?.cancel();
    _gameStateTimer = null;
    if (!_started ||
        _mode != CompanionMode.game ||
        !_settings.gameStateSense ||
        _settings.paused) {
      return;
    }
    _gameStateTimer = Timer.periodic(
      gameStatePollInterval,
      (_) => unawaited(_pollGameStateFast()),
    );
  }

  void _onPushGameEvent(GameLiveEvent event) {
    final snap = sense.last;
    if (snap == null || _mode != CompanionMode.game) return;
    notifyListeners();
    unawaited(_handleUrgentGameEvent(event, snap));
  }

  GameProfile? _seenGame;

  /// 你正在玩的是哪个游戏；切到她的窗口时还算刚才那个。
  GameProfile get gameProfile {
    final foreground = sense.last?.foreground;
    if (foreground != null &&
        !foreground.isSelf &&
        foreground.process.isNotEmpty) {
      _seenGame = GameProfile.of(foreground.process,
          foreground.fullscreen ? foreground.title : '');
    }
    return _seenGame ?? GameProfile.of('', '');
  }

  /// 战况过了这么久才轮到她说，就不说了：那一下已经过去了。
  static const gameEventFreshFor = Duration(seconds: 8);

  /// 游戏陪伴这一轮怎么问模型：旧聊天只带最近几句，说话稳一点、短一点。
  static ReplyTuning _gameTuning(String? imageNote) => ReplyTuning(
        imageNote: imageNote,
        historyLimit: 6,
        historyWindow: const Duration(minutes: 10),
        temperature: 0.5,
        maxTokens: 300,
      );

  /// 你正在说话，或者刚跟队友说过话。
  bool _userTalking(DateTime now) {
    final overheardAt = _lastOverheardAt;
    return (overheardAt != null &&
            now.difference(overheardAt) < overheardQuiet) ||
        voice.state != VoiceInputState.off &&
            voice.state != VoiceInputState.listening;
  }

  Future<void> _pollGameStateFast() async {
    if (!_started ||
        _mode != CompanionMode.game ||
        !_settings.gameStateSense ||
        _settings.paused) {
      return;
    }
    final snap = sense.last;
    if (snap == null || snap.blocked) return;
    final prevLabel = gameState.previewLabel;
    final events = await gameState.poll(snap, _settings);
    if (gameState.previewLabel != prevLabel) {
      notifyListeners();
    }
    if (events.isNotEmpty) {
      for (final event in events) {
        await _handleUrgentGameEvent(event, snap);
      }
    }
  }

  Future<void> _handleUrgentGameEvent(
    GameLiveEvent event,
    ScreenSnapshot snapshot,
  ) async {
    if (!event.worthSpeaking) return;
    if (!_settings.proactive || _settings.paused || _proactiveRunning) return;
    final currentHost = host;
    final api = _apiOf();
    final character = currentHost?.companionCharacter;
    if (currentHost == null || api == null || character == null) return;
    if (windowHidden && !_autoPlayOf()) return;
    if (_userTalking(_clock()) ||
        currentHost.companionBusy ||
        currentHost.companionUserTyping ||
        currentHost.companionMuted) {
      return;
    }
    final now = _clock();
    if (_lastUrgentGameSpeechAt != null &&
        now.difference(_lastUrgentGameSpeechAt!) < urgentGameEventGap) {
      return;
    }
    _lastUrgentGameSpeechAt = now;
    _proactiveRunning = true;
    try {
      Uint8List? image;
      List<Uint8List>? images;
      String? imageNote;
      final vision = _visionOf();
      if (_useDirectVision(api, vision)) {
        final view = await sense.captureGameView(_effective, gameProfile);
        images = view?.images;
        image = view?.current;
        imageNote = view?.note;
      }
      final spoken = await _sayUnprompted(
        character,
        api,
        reason: '${event.urgentPrompt}（实时战况事件：${event.summary}，直接开口 speak 填 true，18字以内短促有情绪）',
        insist: true,
        image: image,
        images: images,
        startedAt: now,
        tuning: _gameTuning(imageNote),
        freshFor: gameEventFreshFor,
      );
      _jitter = _random.nextDouble();
      if (spoken) {
        _lastProactiveAt = _clock();
      }
    } catch (error) {
      debugPrint('[Companion] urgent game speech failed: $error');
    } finally {
      _proactiveRunning = false;
    }
  }

  /// 语言模型和识图模型是不是同一个：是的话聊天时直接把截图给它看，
  /// 不是的话截图只给识图模型，语言模型读它写下的文字。
  static bool _sameModel(DeepSeekApi chat, DeepSeekApi vision) =>
      chat.provider.id == vision.provider.id;

  /// 游戏/看剧模式下若开启极速直看且语言模型自身支持识图，直接走单跳多帧直出，
  /// 砍掉“A看图写摘要 → B盲聊”的两跳延迟与二手信息失真。
  bool _useDirectVision(DeepSeekApi? chat, DeepSeekApi? vision) {
    if (chat == null) return false;
    if (vision != null && _sameModel(chat, vision)) return true;
    return chat.supportsVision &&
        _settings.directGameVision &&
        (_mode == CompanionMode.game || _mode == CompanionMode.watch);
  }

  ScreenDescriber _detailedLook(DeepSeekApi vision) =>
      (jpeg, hint) => vision.describeScreen(jpeg, hint: hint, detailed: true);

  bool _started = false;
  bool get started => _started;
  Timer? _timer;
  bool _ticking = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  // 窗口
  bool _hiddenByUs = false;
  bool _hiddenByUser = false;
  bool _userForcedShow = false;
  int _calmTicks = 0;

  /// 她在自己房间里：身边有什么、手上在做什么（形象页面报上来的）
  final RoomSense _room = RoomSense();
  void reportRoom(String state) => _room.report(state, _clock());

  /// 窗口当前是否被藏起来了（她只剩声音）
  bool get windowHidden => _hiddenByUs || _hiddenByUser;

  /// 她的窗口开着，但被别的窗口整个盖住了
  bool get windowCovered => _windowCovered;
  bool _windowCovered = false;

  /// 你正在打游戏、她又没藏起来：画面少画一半，把显卡和处理器留给游戏。
  bool get yieldToGame =>
      _started &&
      _mode == CompanionMode.game &&
      !windowHidden &&
      sense.last?.mode == ScreenMode.gaming;

  // 主动搭话
  bool _proactiveRunning = false;
  late DateTime _sessionStartedAt;
  DateTime? _awaySince;
  DateTime? _returnedAt;
  DateTime? _appSwitchedAt;
  DateTime? _seenSwitchAt;
  DateTime? _lastUserMessageAt;
  DateTime? _lastAssistantAt;
  DateTime? _lastProactiveAt;
  DateTime? _lastDeclinedAt;
  DateTime? _lastRestReminderAt;
  DateTime? _lastLateNightAt;
  int _ignoredCount = 0;
  late double _jitter;
  final List<String> _recentLines = [];

  /// 应用打开的时间；她打过招呼（或这次不用打）之后清掉。
  DateTime? _appOpenedAt;

  /// 上一次因为摸头、戳脸回话的时间。
  DateTime? _lastTouchReplyAt;

  /// 摸头、戳脸两次回话之间至少隔这么久；中间的只有画面上的反应。
  static const touchReplyGap = Duration(seconds: 20);

  /// 重新打开应用时，离上次聊天不到这么久就不再打招呼（刚关掉又打开）。
  static const openGreetingMinGap = Duration(minutes: 10);

  static const _dailyKey = 'companion_daily_v1';

  /// 工作时的节奏：卡住了、解决了、忙完一段
  final WorkRhythm _rhythm = WorkRhythm();
  DateTime? _lastWorkMomentAt;

  /// 工作时这几种话之间至少隔这么久
  static const workMomentGap = Duration(minutes: 8);

  /// 开口前等模型最多这么久：过了这一刻再说就不合时宜了
  static const proactivePatience = Duration(seconds: 15);

  ScreenSnapshot? get snapshot => sense.last;

  /// 两次读取屏幕状态的间隔
  static const tickInterval = Duration(seconds: 5);

  /// 启动陪伴循环。重复调用、或平台不支持时什么都不做。
  Future<void> start() async {
    if (_started || !bridge.isSupported) return;
    _started = true;
    _appOpenedAt = _clock();
    _subscriptions
      ..add(bridge.pttKey.listen((down) {
        unawaited(down ? voice.pushStart() : voice.pushEnd());
      }))
      ..add(bridge.pttCancel.listen((_) => voice.pushCancel()))
      ..add(bridge.windowCovered.listen((covered) {
        if (covered == _windowCovered) return;
        _windowCovered = covered;
        notifyListeners();
      }))
      ..add(bridge.trayCommands.listen(_onTrayCommand));
    await _refreshTray();
    await bridge.setCloseToTray(_settings.closeToTray);
    await _syncTalkKey();
    if (_settings.petMode) await _applyPetMode();
    await voice.setDevice(_settings.micDevice);
    if (_settings.openMic) await voice.setOpenMic(true);
    _restartTimer();
    notifyListeners();
    // 上次陪学完就退出了、还没来得及记的
    unawaited(settleStudyTalk());
  }

  /// 修改设置：写盘、应用到系统（小窗、按键、麦克风、托盘），并通知界面。
  Future<void> updateSettings(CompanionSettings next) async {
    final previous = _settings;
    _settings = next;
    notifyListeners();
    try {
      await next.save(storage);
    } catch (error) {
      debugPrint('[Companion] save settings failed: $error');
    }
    if (!_started) return;
    if (previous.workShotSeconds != next.workShotSeconds ||
        previous.gameShotSeconds != next.gameShotSeconds ||
        previous.watchShotSeconds != next.watchShotSeconds) {
      _restartTimer();
    }
    if (previous.gameStateSense != next.gameStateSense ||
        previous.paused != next.paused) {
      _syncGameStateTimer();
      if (!next.gameStateSense) gameState.reset();
    }
    if (previous.workNativeText && !next.workNativeText) {
      workContext.clear();
    }
    if (previous.petMode != next.petMode ||
        (next.petMode && previous.petSeeThrough != next.petSeeThrough)) {
      await _applyPetMode();
    }
    if (previous.pushToTalkKey != next.pushToTalkKey) await _syncTalkKey();
    if (previous.closeToTray != next.closeToTray) {
      await bridge.setCloseToTray(next.closeToTray);
    }
    if (previous.micDevice != next.micDevice) {
      await voice.setDevice(next.micDevice);
    }
    if (previous.openMic != next.openMic) {
      await voice.setOpenMic(next.openMic);
      if (next.openMic && !voice.openMic) {
        // 麦克风打不开：把开关拨回去，界面别显示成“已打开”
        _settings = _settings.copyWith(openMic: false);
        await _settings.save(storage);
        notifyListeners();
      }
    }
    if (previous.petMode != next.petMode ||
        previous.paused != next.paused ||
        previous.hideInFullscreen != next.hideInFullscreen) {
      await _refreshTray();
    }
    if (previous.hideInFullscreen && !next.hideInFullscreen && _hiddenByUs) {
      _hiddenByUs = false;
      await bridge.setWindowVisible(true);
    }
  }

  /// 你此刻是不是在打游戏（游戏陪伴，或者前台就是全屏游戏）
  bool get _gamingNow =>
      _mode == CompanionMode.game || sense.last?.mode == ScreenMode.gaming;

  /// 此刻按哪个键跟她说话，界面上提示用
  String get talkKeyName => CompanionSettings.talkKeyName(
      _settings.pushToTalkKey,
      gaming: _mode == CompanionMode.game);

  int? _talkKey;
  Future<void> _syncTalkKey() async {
    final key = CompanionSettings.effectiveTalkKey(_settings.pushToTalkKey,
        gaming: _gamingNow);
    if (key == _talkKey) return;
    _talkKey = key;
    await bridge.setPushToTalkKey(key);
  }

  /// 桌宠此刻是不是去掉了背景：界面上所有底色都不画。
  bool get seeThrough =>
      _started && _settings.petMode && _settings.petSeeThrough;

  double _pixelsPerCm = 96 / 2.54;

  /// 桌宠小窗此刻怎么摆（大小跟着设置里的厘米数走）
  PetLayout get petLayout => PetLayout(
      sizeCm: _settings.petSizeCm,
      pixelsPerCm: _pixelsPerCm,
      seeThrough: _settings.petSeeThrough);

  Future<void> _applyPetMode() async {
    if (_settings.petMode) {
      final measured = await bridge.pixelsPerCm();
      if (measured != _pixelsPerCm) {
        _pixelsPerCm = measured;
        notifyListeners();
      }
    }
    final layout = petLayout;
    await bridge.setPetMode(_settings.petMode,
        width: layout.window.width.round(),
        height: layout.window.height.round(),
        figure: layout.figure,
        seeThrough: _settings.petSeeThrough);
  }

  /// 改桌宠的大小（厘米），[factor] 是在现在的基础上放大几倍。
  Future<void> resizePet({double? cm, double factor = 1}) {
    final next = ((cm ?? _settings.petSizeCm) * factor)
        .clamp(CompanionSettings.minPetSizeCm, CompanionSettings.maxPetSizeCm)
        .toDouble();
    if ((next - _settings.petSizeCm).abs() < .01) return Future.value();
    _settings = _settings.copyWith(petSizeCm: next);
    notifyListeners();
    // 滚轮、滑块一口气改很多次：窗口马上跟着变，停下来再写盘、更新菜单
    _petSizeTimer?.cancel();
    _petSizeTimer = Timer(const Duration(milliseconds: 400), () {
      unawaited(_settings.save(storage));
      if (_started) unawaited(_refreshTray());
    });
    return _started ? _applyPetMode() : Future.value();
  }

  Timer? _petSizeTimer;

  /// 托盘菜单里能直接选的几档
  static const petSizes = {
    '小（4 厘米）': 4.0,
    '标准（6 厘米）': 6.0,
    '大（9 厘米）': 9.0,
    '特大（13 厘米）': 13.0,
  };

  Future<void> _refreshTray() => bridge.setTray(
        enabled: true,
        tooltip: _settings.paused
            ? 'AI 女友（陪伴已暂停）'
            : _mode.watchesScreen
                ? 'AI 女友（${_mode.label}中，正在读取屏幕）'
                : 'AI 女友',
        items: [
          const TrayItem('toggle', '显示 / 隐藏窗口'),
          TrayItem('work', '工作陪伴（读取屏幕）',
              checked: _mode == CompanionMode.work),
          TrayItem(
              'game',
              _settings.hideInFullscreen
                  ? '游戏陪伴（读取屏幕，隐藏窗口）'
                  : '游戏陪伴（读取屏幕）',
              checked: _mode == CompanionMode.game),
          TrayItem('pet', '桌宠小窗', checked: _settings.petMode),
          if (_settings.petMode) ...[
            for (final size in petSizes.entries)
              TrayItem('size:${size.value}', size.key,
                  group: '桌宠大小',
                  checked: (_settings.petSizeCm - size.value).abs() < .05),
            const TrayItem('petHome', '移回右下角'),
          ],
          TrayItem('pause', '暂停陪伴',
              checked: _settings.paused),
          const TrayItem('sep', '-'),
          const TrayItem('quit', '退出'),
        ],
      );

  void _onTrayCommand(String command) {
    switch (command) {
      case 'click' || 'toggle':
        unawaited(toggleWindow());
      case 'show':
        // 已经开着又点了一次图标：原生那边会把窗口叫到前面，这里把“藏起来”的记录清掉
        if (windowHidden) unawaited(toggleWindow());
      case 'closed':
        // 点了右上角的叉：窗口已经收起来了，这里记一笔，点托盘图标才叫得回来
        _hiddenByUs = false;
        _hiddenByUser = true;
        notifyListeners();
      case 'work':
        unawaited(setMode(_mode == CompanionMode.work
            ? CompanionMode.chat
            : CompanionMode.work));
      case 'game':
        unawaited(setMode(_mode == CompanionMode.game
            ? CompanionMode.chat
            : CompanionMode.game));
      case 'pet':
        unawaited(updateSettings(_settings.copyWith(petMode: !_settings.petMode)));
      case 'petHome':
        unawaited(bridge.resetPetPosition());
      case final size when size.startsWith('size:'):
        unawaited(resizePet(cm: double.tryParse(size.substring(5))));
      case 'pause':
        unawaited(updateSettings(_settings.copyWith(paused: !_settings.paused)));
      case 'quit':
        unawaited(bridge.quit());
    }
  }

  /// 手动显示或隐藏窗口（托盘、小窗上的按钮）。
  Future<void> toggleWindow() async {
    if (!windowHidden && (await bridge.foregroundInfo()).selfMinimized) {
      // 最小化在任务栏里：点托盘图标是想看她，不是想再藏一层
      await bridge.setWindowVisible(true);
      return;
    }
    if (windowHidden) {
      _hiddenByUs = false;
      _hiddenByUser = false;
      // 全屏应用还在前台时是你自己要看她，这一段不再自动藏回去
      _userForcedShow = sense.last?.immersive ?? false;
      await bridge.setWindowVisible(true);
    } else {
      _hiddenByUser = true;
      await bridge.setWindowVisible(false);
    }
    notifyListeners();
  }

  /// 立即执行一轮（测试用；正常运行时由定时器驱动）。
  @visibleForTesting
  Future<void> tickNow() => _tick();

  /// 主动开口的那次请求是否还在进行（测试用）。
  @visibleForTesting
  bool get proactiveRunning => _proactiveRunning;

  Future<void> _tick() async {
    // 放在最前面：别的事卡住了，到点的提醒也得响
    unawaited(_checkReminders());
    if (_ticking) return;
    _ticking = true;
    try {
      final api = _apiOf();
      final vision = _visionOf();
      final directFast = _useDirectVision(api, vision) &&
          (_mode == CompanionMode.game || _mode == CompanionMode.watch);
      final workUsesNativeText = _mode == CompanionMode.work &&
          _settings.workNativeText &&
          !_settings.paused &&
          workContext.hasFreshUsableText(_clock()) &&
          !WorkContextSense.isVisualApp(sense.last?.foreground.process ?? '');
      // 极速单跳直看开启或工作模式原生读字就绪时，跳过云端后台 describeScreen，省费用降延迟
      final canDescribe = _mode.watchesScreen &&
          !_settings.paused &&
          vision != null &&
          !directFast &&
          !workUsesNativeText;
      final snapshot = await sense.tick(
        _effective,
        describe: canDescribe
            ? (jpeg, hint) => vision.describeScreen(jpeg, hint: hint)
            : null,
        // 普通聊天：不截图，也不记窗口标题
        track: _mode.watchesScreen,
        assumeGaming: _mode == CompanionMode.game,
        noteInterval: _mode.watchesScreen ? shotInterval : null,
      );
      if (_mode == CompanionMode.work &&
          _settings.workNativeText &&
          !_settings.paused &&
          !snapshot.blocked) {
        await workContext.refresh(snapshot, _settings);
        _watchWork(snapshot);
      }
      if (directFast && !_settings.paused && !snapshot.blocked) {
        await sense.sampleFrameForBuffer(_effective);
      }
      await _syncTalkKey();
      await _syncWindow(snapshot);
      _trackPresence(snapshot);
      if (_mode == CompanionMode.game &&
          _settings.gameStateSense &&
          !_settings.paused &&
          !snapshot.blocked) {
        final gameEvents = await gameState.poll(snapshot, _settings);
        if (gameEvents.isNotEmpty) {
          for (final event in gameEvents) {
            await _handleUrgentGameEvent(event, snapshot);
          }
        }
      }
      _maybeSpeak(snapshot);
      notifyListeners();
    } catch (error) {
      debugPrint('[Companion] tick failed: $error');
    } finally {
      _ticking = false;
    }
  }

  // ---------------------------------------------------------------- 到点叫你

  bool _reminding = false;

  /// 到点时她正说着话：最多等这么久，免得把话掐断
  static const reminderWait = Duration(seconds: 20);

  /// 有到点的就叫你，一次一条。
  Future<void> _checkReminders() async {
    if (!_started || _reminding || host?.companionCharacter == null) return;
    // 刚打开应用：等她的形象加载好，补响才听得见
    final opened = _appOpenedAt;
    if (opened != null &&
        _clock().difference(opened) < ProactivePolicy.openGreetingDelay) {
      return;
    }
    _reminding = true;
    try {
      final due = await reminders.takeDue();
      if (due != null) {
        await _remind(due);
        return;
      }
      // 上课、交作业的提醒；暂停陪伴时不出声
      if (_settings.paused) return;
      final notice = await timetable.takeDue();
      if (notice != null) {
        VoiceLog.write('[提醒] 课表或作业');
        await _announce(
            subject: notice.subject,
            reason: notice.reason,
            plain: notice.plain);
      }
    } catch (error) {
      debugPrint('[Companion] reminder failed: $error');
    } finally {
      _reminding = false;
    }
  }

  Future<void> _remind(Reminder reminder) async {
    final now = _clock();
    VoiceLog.write('[提醒] 到点：${ReminderService.whenText(reminder, now)}');
    await _announce(
        subject: reminder.text,
        reason: ReminderService.reasonFor(reminder, now),
        plain: ReminderService.plainLine(reminder, now));
  }

  /// 让她开口说这件事（用户要求不弹系统通知）。[subject] 是她那句话里一定要说到的；
  /// 她没说清、或者模型没来得及写时用 [plain]。
  Future<void> _announce(
      {required String subject,
      required String reason,
      required String plain}) async {
    final now = _clock();
    final waited = Stopwatch()..start();
    while ((_proactiveRunning || (host?.companionBusy ?? false)) &&
        waited.elapsed < reminderWait) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    final character = host?.companionCharacter;
    if (character == null) return;
    // 这一声就算打过招呼了
    _appOpenedAt = null;
    var spoken = false;
    final api = _apiOf();
    if (api != null) {
      _proactiveRunning = true;
      try {
        spoken = await _sayUnprompted(character, api,
            reason: reason,
            startedAt: now,
            insist: true,
            force: true,
            patience: const Duration(seconds: 6),
            // 光撒娇没说是什么事的不算
            accept: (reply) => mentions(reply, subject));
      } catch (error) {
        debugPrint('[Companion] reminder line failed: $error');
      } finally {
        _proactiveRunning = false;
      }
    }
    if (!spoken) {
      await _deliverLine(character, plain);
    }
    _lastProactiveAt = _clock();
  }

  /// 按课表你这会儿正在上课，她该安静（课表页可以关）。
  bool inClass(DateTime now) {
    final table = timetable.load();
    return table.quietInClass && table.current(now) != null;
  }

  /// [reply] 里有没有说到 [what] 这件事：说到一半以上的字就算（“关火”和“火关了没”）。
  static bool mentions(String reply, String what) {
    final chars = {
      for (final rune in what.runes)
        if (RegExp(r'[\u4e00-\u9fffA-Za-z0-9]').hasMatch(String.fromCharCode(rune)))
          String.fromCharCode(rune)
    };
    return chars.isEmpty ||
        chars.where(reply.contains).length * 2 >= chars.length;
  }

  /// 设提醒、取消提醒、记作业、交作业。返回给你看的说明，和怎么撤销（撤销不了的是 null）。
  Future<({String notice, Future<void> Function()? undo})> runReminderTool(
      CompanionToolCall call, String characterId) async {
    final now = _clock();
    final args = call.args;
    switch (call.name) {
      case 'set_timer':
        final minutes = args['minutes'] as int;
        final label = (args['label'] as String?) ?? '你定的时间到了';
        final reminder = await reminders.add(
            label, now.add(Duration(minutes: minutes)),
            minutes: minutes);
        return (
          notice: '$minutes 分钟后叫你：$label',
          undo: () => reminders.remove(reminder.id),
        );
      case 'cancel_reminder':
        final gone = await reminders.cancel(args['text'] as String);
        return (
          notice: gone.isEmpty
              ? '没有找到这条提醒，可以在「记忆管理」里看'
              : '已取消提醒：${gone.map((r) => r.text).join('、')}',
          undo: null,
        );
      case 'add_homework':
        final text = args['text'] as String;
        final day = ReminderService.fixYear(
            DateTime.parse(args['date'] as String), now);
        final minutes = Timetable.minutesOf((args['time'] as String?) ?? '') ??
            TimetableService.endOfDay;
        final due = DateTime(
            day.year, day.month, day.day, minutes ~/ 60, minutes % 60);
        if (!due.isAfter(now)) {
          return (notice: '这个截止时间已经过了，没有记：$text', undo: null);
        }
        // 本来就有这一项、只是改了截止时间的，撤销要改回去，不能删掉
        final before = timetable
            .homework()
            .where((w) => !w.done && w.text == text)
            .firstOrNull;
        final work = await timetable.addHomework(text, due);
        return (
          notice: '${before == null ? '记下作业' : '改了截止时间'}：$text，'
              '${TimetableService.dueText(due, now)}截止',
          undo: () async {
            if (before == null) {
              await timetable.removeHomework(work.id);
            } else {
              await timetable.addHomework(text, before.due);
            }
          },
        );
      case 'finish_homework':
        final done = await timetable.finish(args['text'] as String);
        return (
          notice: done == null
              ? '没对上是哪一项作业，可以在「课表和作业」里勾掉'
              : '已标成交了：${done.text}',
          undo: done == null ? null : () => timetable.setDone(done.id, false),
        );
      default:
        final text = args['text'] as String;
        final date = args['date'] as String?;
        final time = args['time'] as String?;
        if (time == null) {
          final day = date == null ? null : DateTime.tryParse(date);
          await memory.addEvent(characterId,
              text: text,
              date: day == null
                  ? date
                  : MemoryService.dateKey(ReminderService.fixYear(day, now)), part: (args['part'] as String?) ?? '');
          return (notice: '记进日程了：$text（没说几点，到时候她会提一句）', undo: null);
        }
        final repeat = ReminderRepeat.of(args['repeat']);
        final due = ReminderService.resolve(date, time, now, repeat: repeat);
        if (due == null) {
          return (notice: '这个时间已经过了，没有设提醒：$text', undo: null);
        }
        final reminder = await reminders.add(text, due, repeat: repeat);
        return (
          notice: '${ReminderService.whenText(reminder, now)} 提醒你：$text',
          undo: () => reminders.remove(reminder.id),
        );
    }
  }

  /// 你让她做一件她做得到的事、她的回复里却没带动作：再问一次模型该做什么。
  /// 本来就不是在让她做事时返回 null。
  Future<CompanionToolCall?> recoverTool(String userText, String reply) async {
    final api = _apiOf();
    if (api == null || !CompanionToolParser.seemsAsked(userText)) return null;
    final now = _clock();
    final pending = [reminders.render(now), timetable.render(now)]
        .where((part) => part.isNotEmpty)
        .join('\n');
    try {
      final raw = await _jsonCompleter(api, maxTokens: 200)(
          '你负责把用户的要求换成一条动作指令。只输出 JSON。',
          '现在是 ${MemoryService.dateKey(now)} 星期${_weekdays[now.weekday - 1]} '
              '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}。\n'
              '${pending.isEmpty ? '' : '$pending\n'}'
              '用户说：$userText\n对方回：$reply\n\n可用的动作：\n'
              '${CompanionToolParser.guide}\n\n'
              '用户明确要求做其中一件、需要的时间也说清楚了，就输出 {"tool": 那条动作}；'
              '只是聊到、在提问、或者没说清几点，就输出 {"tool": null}。');
      final start = raw.indexOf('{'), end = raw.lastIndexOf('}');
      if (start < 0 || end <= start) return null;
      final parsed = jsonDecode(raw.substring(start, end + 1));
      return parsed is Map ? CompanionToolParser.parse(parsed['tool']) : null;
    } catch (error) {
      debugPrint('[Companion] recover tool failed: $error');
      return null;
    }
  }

  /// 工作陪伴：看出你卡住了、解决了、忙完一段，就让她轻轻说一句（说不说由模型定）。
  void _watchWork(ScreenSnapshot snapshot) {
    final reading = workContext.latest;
    final fresh = reading != null &&
        reading.process == snapshot.foreground.process &&
        workContext.readWithin(const Duration(seconds: 12), snapshot.time);
    final moment = _rhythm.update(
      now: snapshot.time,
      process: snapshot.foreground.process,
      idleSeconds: snapshot.idleSeconds,
      text: fresh ? '${reading.focusedText}\n${reading.ocrText}'.trim() : '',
    );
    if (moment == null) return;
    final now = snapshot.time;
    final last = _lastWorkMomentAt;
    if (last != null && now.difference(last) < workMomentGap) return;
    final currentHost = host;
    final api = _apiOf();
    final character = currentHost?.companionCharacter;
    if (!_settings.proactive ||
        inClass(now) ||
        _proactiveRunning ||
        currentHost == null ||
        api == null ||
        character == null ||
        currentHost.companionBusy ||
        currentHost.companionUserTyping ||
        currentHost.companionMuted ||
        _userTalking(now) ||
        (windowHidden && !_autoPlayOf())) {
      return;
    }
    _lastWorkMomentAt = now;
    final trigger = switch (moment) {
      WorkMoment.stuck => ProactiveTrigger.workStuck,
      WorkMoment.solved => ProactiveTrigger.workSolved,
      WorkMoment.breather => ProactiveTrigger.workBreather,
    };
    unawaited(_speak(trigger, snapshot, character, api,
        detail: moment == WorkMoment.stuck
            ? WorkContextSense.sanitize(_rhythm.problem, maxChars: 120)
            : null));
  }

  /// 游戏或全屏视频在前台时把窗口藏起来，离开后再放回来。
  Future<void> _syncWindow(ScreenSnapshot snapshot) async {
    if (!snapshot.immersive) _userForcedShow = false;
    // 游戏陪伴：只要你不在看她的窗口，她就不出现在屏幕上。
    // “打游戏或全屏时藏起来”关掉后游戏陪伴也不藏，她一直留在屏幕上。
    final hideAt = _gameHideAt;
    final gameHide = _mode == CompanionMode.game &&
        _settings.hideInFullscreen &&
        hideAt != null &&
        !snapshot.time.isBefore(hideAt) &&
        !snapshot.foreground.isSelf;
    final shouldHide = !_userForcedShow &&
        (_mode == CompanionMode.game
            ? gameHide
            : _settings.hideInFullscreen && snapshot.immersive);
    if (shouldHide) {
      _calmTicks = 0;
      // 你自己最小化的：本来就不挡着，留在任务栏里
      if (!windowHidden && !snapshot.foreground.selfMinimized) {
        _hiddenByUs = true;
        await bridge.setWindowVisible(false);
      }
    } else if (_hiddenByUs) {
      // 连续两次都不在全屏状态才放回来，避免切窗口时一闪一闪
      if (++_calmTicks >= 2) {
        _hiddenByUs = false;
        await bridge.setWindowVisible(true);
      }
    }
  }

  void _trackPresence(ScreenSnapshot snapshot) {
    final now = snapshot.time;
    if (snapshot.mode == ScreenMode.away) {
      _awaySince ??= now.subtract(Duration(seconds: snapshot.idleSeconds));
    } else if (_awaySince != null) {
      final goneFor = now.difference(_awaySince!);
      _awaySince = null;
      if (goneFor >= const Duration(minutes: 10)) {
        _returnedAt = now;
        _sessionStartedAt = now;
        _lastRestReminderAt = null;
      }
    }
    final switchedAt = sense.lastSwitchAt;
    if (switchedAt != null && switchedAt != _seenSwitchAt) {
      _seenSwitchAt = switchedAt;
      _appSwitchedAt = switchedAt;
      // 每次换应用单独抽一次签，决定她要不要对这次切换说点什么
      _jitter = _random.nextDouble();
    }
  }

  void _maybeSpeak(ScreenSnapshot snapshot) {
    if (!_settings.proactive || _settings.paused || _proactiveRunning) return;
    final currentHost = host;
    final api = _apiOf();
    final character = currentHost?.companionCharacter;
    if (currentHost == null || api == null || character == null) return;
    // 窗口藏起来时声音是唯一的出口；关了自动朗读就别开口了
    if (windowHidden && !_autoPlayOf()) return;

    final now = snapshot.time;
    // 你正在上课：突然出声会吓到你，也会被别人听见
    if (inClass(now)) return;
    // 打开太久还没轮到她开口，这次招呼就不打了
    final opened = _appOpenedAt;
    if (opened != null &&
        (!_settings.greetOnOpen ||
            now.difference(opened) > ProactivePolicy.openGreetingWindow)) {
      _appOpenedAt = null;
    }
    final daily = _dailyDue(now);
    final due = _settings.memory ? memory.dueEvent(character.id, now) : null;
    // 她自己的作息、心情：普通聊天时，她在上课上班、或者正生着气，话少一些；按作息在睡觉时
    // 只说打招呼、早安晚安、记挂的事这几种一定要说的
    final life = _settings.dailyLife
        ? DailyLife.at(character, now, storage: storage)
        : null;
    final feeling = _settings.moods ? mood.load(character.id) : null;
    var talkativeness = _mode.talkativeness(_settings.talkativeness);
    if (_mode == CompanionMode.chat) {
      if (life?.busy ?? false) talkativeness--;
      if ((feeling?.valence ?? 0) <= -0.45) talkativeness--;
      talkativeness = math.max(0, talkativeness);
    }
    final activeScreen =
        _mode == CompanionMode.game || _mode == CompanionMode.watch;
    int? customMin;
    int? customMax;
    if (_mode != CompanionMode.work) {
      var (effMin, effMax) = PresetCharacters.effectiveProactiveRange(
        character.id,
        _settings.proactiveMinSeconds,
        _settings.proactiveMaxSeconds,
      );
      if (_mode == CompanionMode.chat) {
        var moodLifeScale = 1.0;
        if (life?.busy ?? false) moodLifeScale *= 1.4;
        if ((feeling?.valence ?? 0) <= -0.45) moodLifeScale *= 1.6;
        if (moodLifeScale != 1.0) {
          effMin = (effMin * moodLifeScale).round().clamp(8, 600);
          effMax = (effMax * moodLifeScale).round().clamp(effMin, 600);
        }
      }
      // 没自己设过间隔的话，打游戏时按游戏类型放慢：十几秒说一句太吵
      if (_mode == CompanionMode.game &&
          _settings.proactiveMinSeconds ==
              CompanionSettings.defaultProactiveMinSeconds &&
          _settings.proactiveMaxSeconds ==
              CompanionSettings.defaultProactiveMaxSeconds) {
        final quiet = gameProfile.quietSeconds;
        effMax = math.max(effMax, quiet * 3 ~/ 2);
        effMin = math.max(effMin, quiet);
      }
      customMin = effMin;
      customMax = effMax;
    }
    final trigger = _policy.decide(ProactiveInput(
      now: snapshot.time,
      mode: snapshot.mode,
      talkativeness: talkativeness,
      sessionStartedAt:
          activeScreen ? (_modeEnteredAt ?? _sessionStartedAt) : _sessionStartedAt,
      busy: currentHost.companionBusy ||
          currentHost.companionUserTyping ||
          // 你刚在跟队友说话：别插嘴
          _userTalking(now) ||
          // 正在交火：别找话说
          _mode == CompanionMode.game && gameState.fighting(now),
      muted: currentHost.companionMuted,
      lastUserMessageAt: _lastUserMessageAt,
      lastAssistantAt: _lastAssistantAt,
      lastProactiveAt: _lastProactiveAt,
      lastDeclinedAt: _lastDeclinedAt,
      // 游戏/看剧时你专心玩或看片，不因为没回话就越说越少
      ignoredCount: activeScreen ? 0 : _ignoredCount,
      returnedAt: _returnedAt,
      appSwitchedAt: _appSwitchedAt,
      lastRestReminderAt: _lastRestReminderAt,
      lastLateNightAt: _lastLateNightAt,
      jitter: _jitter,
      appOpenedAt: _appOpenedAt,
      dailyDue: daily != null,
      followUpDue: due != null,
      allowWatching: _mode == CompanionMode.watch,
      activeScreenCompanion: activeScreen,
      proactiveMinSeconds: customMin,
      proactiveMaxSeconds: customMax,
    ));
    if (trigger == null) return;
    if ((life?.asleep ?? false) &&
        _mode == CompanionMode.chat &&
        !ProactivePolicy.insists(trigger) &&
        !_stillWorried(character.id, now)) {
      return;
    }
    String? detail;
    Future<void> Function()? onSpoken;
    switch (trigger) {
      case ProactiveTrigger.appOpen:
        _appOpenedAt = null;
        final history = storage.getMessages(character.id);
        // 刚关掉又打开：不用再打一次招呼
        if (history.isNotEmpty &&
            now.difference(history.last.timestamp) < openGreetingMinGap) {
          return;
        }
        detail = _openGreetingReason(history, now, daily);
        // 招呼里已经带了早安 / 饭点 / 这么晚还不睡：这一次就不再单独说
        if (daily != null) onSpoken = () => _markDaily(daily, now);
      case ProactiveTrigger.daily:
        if (daily == null) return;
        detail = ProactivePolicy.dailyText(daily);
        onSpoken = () => _markDaily(daily, now);
      case ProactiveTrigger.followUp:
        if (due == null) return;
        detail = _followUpReason(due.event, due.phase, now);
        onSpoken = () => memory.markEvent(character.id, due.event.id, due.phase);
      default:
        break;
    }
    unawaited(_speak(trigger, snapshot, character, api,
        detail: detail, onSpoken: onSpoken));
  }

  /// 你刚说了件沉重的事、她还没主动追问过：这种时候她睡不着，会再问你一句。
  bool _stillWorried(String characterId, DateTime now) {
    final history = storage.getMessages(characterId);
    return history.isNotEmpty &&
        !history.last.id.endsWith('_ai_pro') &&
        DeepSeekApi.recentTrouble(history, now) != null;
  }

  /// 此刻所在的固定时刻（早安、饭点、晚安），今天已经说过或者关了开关时返回 null。
  DailyMoment? _dailyDue(DateTime now) {
    if (!_settings.dailyMoments) return null;
    final moment = DailyMoment.at(now);
    if (moment == null) return null;
    try {
      final saved = storage.getSetting<dynamic>(_dailyKey);
      final done = saved is Map &&
          saved[moment.name] == MemoryService.dateKey(moment.dayOf(now));
      return done ? null : moment;
    } catch (error) {
      debugPrint('[Companion] daily state unavailable: $error');
      return null;
    }
  }

  Future<void> _markDaily(DailyMoment moment, DateTime now) async {
    final saved = storage.getSetting<dynamic>(_dailyKey);
    final next = <String, String>{
      if (saved is Map)
        for (final entry in saved.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      moment.name: MemoryService.dateKey(moment.dayOf(now)),
    };
    await storage.setSetting(_dailyKey, next);
  }

  /// 打开应用时她先开口的起因：隔了多久、是不是第一次见面、是不是早上或深夜。
  static String _openGreetingReason(
      List<Message> history, DateTime now, DailyMoment? daily) {
    final buffer = StringBuffer('我刚打开应用，来到你面前。');
    if (history.isEmpty) {
      buffer.write('这是我们第一次见面：先打个招呼，用你自己的方式简单介绍一下自己。');
    } else {
      final gap = now.difference(history.last.timestamp);
      buffer.write('我们上一次说话是${DeepSeekApi.gapText(gap)}前。'
          '像见到人那样先跟我打个招呼，一句就好；');
      buffer.write(gap >= const Duration(hours: 20)
          ? '隔了这么久，可以说一句想我了，或者问问我这阵子怎么样。'
          : '可以接一句上次聊到的事，或者问问我现在在做什么。');
    }
    buffer.write(switch (daily) {
      DailyMoment.morning => '现在是早上，带一句早安。',
      DailyMoment.lunch => '正是午饭时间，可以顺口问一句吃了没。',
      DailyMoment.dinner => '正是晚饭时间，可以顺口问一句吃了没。',
      DailyMoment.night => '已经很晚了，可以提一句这么晚还没睡。',
      null => '',
    });
    return buffer.toString();
  }

  /// 你说过的一件事快到了、或者刚过去时，她主动开口的起因。
  static String _followUpReason(
      MemoryEvent event, EventPhase phase, DateTime now) {
    final when = MemoryService.whenText(event, now);
    return phase == EventPhase.ask
        ? '我之前跟你说过「${event.text}」（$when），这件事现在应该已经结束了，你还没问过我。'
            '主动问问我结果怎么样、顺不顺利。'
        : '我之前跟你说过「${event.text}」（$when），就快到了。'
            '提前关心我一句、给我打打气，不要说教。';
  }

  Future<void> _speak(ProactiveTrigger trigger, ScreenSnapshot snapshot,
      Character character, DeepSeekApi api,
      {String? detail, Future<void> Function()? onSpoken}) async {
    _proactiveRunning = true;
    final startedAt = _clock();
    // 一次性的起因用掉就清，免得同一件事说两遍
    switch (trigger) {
      case ProactiveTrigger.returned:
        _returnedAt = null;
      case ProactiveTrigger.appSwitch:
        _appSwitchedAt = null;
      case ProactiveTrigger.longSession:
        _lastRestReminderAt = startedAt;
      case ProactiveTrigger.lateNight:
        _lastLateNightAt = startedAt;
      default:
        break;
    }
    try {
      Uint8List? image;
      List<Uint8List>? images;
      String? imageNote;
      final vision = _visionOf();
      final skipWorkShot = _mode == CompanionMode.work &&
          _settings.workNativeText &&
          workContext.hasFreshUsableText(_clock()) &&
          !WorkContextSense.isVisualApp(snapshot.foreground.process);
      if (_mode.watchesScreen && !skipWorkShot) {
        if (_useDirectVision(api, vision) && _mode == CompanionMode.game) {
          final view = await sense.captureGameView(_effective, gameProfile);
          images = view?.images;
          image = view?.current;
          imageNote = view?.note;
        } else if (_useDirectVision(api, vision)) {
          final frames = await sense.captureSequenceForChat(
            _effective,
            maxFrames: _mode == CompanionMode.work ? 1 : 3,
          );
          if (frames.isNotEmpty) {
            images = frames;
            image = frames.last;
          }
        } else if (vision != null) {
          // 语言模型看不到截图：开口前让识图模型再看一眼，记进下面的情境里
          await sense.lookNow(_effective, _detailedLook(vision));
        }
      }
      final effectiveScreenMode = _mode == CompanionMode.game
          ? ScreenMode.gaming
          : (_mode.watchesScreen ? snapshot.mode : ScreenMode.normal);
      final spoken = await _sayUnprompted(
        character,
        api,
        // 普通聊天下不把“在打游戏”这类屏幕状态写进提示词
        reason: ProactivePolicy.reasonText(trigger, effectiveScreenMode,
            working: _mode == CompanionMode.work,
            watching: _mode == CompanionMode.watch,
            detail: detail),
        insist: ProactivePolicy.insists(trigger),
        image: image,
        images: images,
        startedAt: startedAt,
        tuning: _mode == CompanionMode.game ? _gameTuning(imageNote) : null,
        freshFor: _mode == CompanionMode.game ? gameEventFreshFor : null,
      );
      _jitter = _random.nextDouble();
      if (spoken) {
        _lastProactiveAt = _clock();
        _ignoredCount++;
        await onSpoken?.call();
      } else {
        _lastDeclinedAt = _clock();
      }
    } catch (error) {
      debugPrint('[Companion] proactive failed: $error');
      // 出错也按“这次不说”处理，避免每 5 秒重试一次
      _lastDeclinedAt = _clock();
    } finally {
      _proactiveRunning = false;
    }
  }

  /// 她最近说过的几句：主动说的，加上聊天里回你的。避免重复，也避免句句都用同一个称呼开头。
  List<String> _linesSaidLately(String characterId) => {
        ..._recentLines,
        for (final message in storage
            .getMessages(characterId)
            .reversed
            .where((m) => m.role == 'assistant')
            .take(3))
          message.content,
      }.toList();

  /// 让她自己说一句（主动搭话、摸头戳脸的反应都走这里）：问模型、存进聊天记录、
  /// 交给主页表现出来。真的说了返回 true。
  Future<bool> _sayUnprompted(
    Character character,
    DeepSeekApi api, {
    required String reason,
    required DateTime startedAt,
    bool insist = false,
    bool touch = false,
    bool keepHands = false,
    Uint8List? image,
    List<Uint8List>? images,
    ReplyTuning? tuning,
    Duration? freshFor,
    bool force = false,
    Duration patience = proactivePatience,
    bool Function(String reply)? accept,
  }) async {
    // 她写这句话的工夫把语音连接建好，写完就能出声
    if (_autoPlayOf()) host?.warmUpSpeech();
    final result = await api
        .proactiveMessage(
      character: character,
      history: storage.getMessages(character.id),
      situation: _withTone(buildSituation(character.id), character.id),
      reason: reason,
      recentLines: _linesSaidLately(character.id),
      imageJpeg: image,
      images: images,
      seesScreen: _seesScreen,
      insist: insist,
      touch: touch,
      tuning: tuning,
    )
        .timeout(patience);
    final now = _clock();
    final currentHost = host;
    final reply = result['reply']?.trim() ?? '';
    // 等模型的这一两秒里情况可能变了：你开始说话、切了角色、进了专注模式
    if (result['speak'] != 'true' ||
        reply.isEmpty ||
        currentHost == null ||
        !(accept?.call(reply) ?? true) ||
        currentHost.companionCharacter?.id != character.id) {
      return false;
    }
    // [force]：到点的提醒不管你在干什么都要说
    if (!force &&
        ((freshFor != null && now.difference(startedAt) > freshFor) ||
            currentHost.companionBusy ||
            currentHost.companionUserTyping ||
            currentHost.companionMuted ||
            (_lastUserMessageAt?.isAfter(startedAt) ?? false))) {
      return false;
    }
    await _deliverLine(character, reply,
        // 还在生你的气时不会突然笑着来找你
        emotion: moodEmotion(character.id, result['emotion'] ?? 'neutral', ''),
        action: keepHands ? 'talk' : result['action']);
    return true;
  }

  /// 把她自己说的一句话存进聊天记录、交给主页表现出来。
  Future<void> _deliverLine(Character character, String reply,
      {String emotion = 'neutral', String? action = 'talk'}) async {
    final currentHost = host;
    if (currentHost == null) return;
    final now = _clock();
    final message = Message(
      id: '${now.millisecondsSinceEpoch}_ai_pro',
      characterId: character.id,
      role: 'assistant',
      content: reply,
      timestamp: now,
      emotion: emotion,
      action: action,
    );
    await storage.addMessage(message);
    _lastAssistantAt = now;
    _recentLines.add(reply);
    if (_recentLines.length > 5) _recentLines.removeAt(0);
    await currentHost.deliverProactive(message);
    // 她这句话里提到了哪件记挂的事，就算关心过了
    if (_settings.memory) {
      unawaited(memory
          .markMentioned(character.id, reply)
          .catchError((Object error) {
        debugPrint('[Companion] mark mentioned failed: $error');
      }));
    }
  }

  /// 你摸了摸她的头、戳了戳她的脸、点了她手边的东西（页面上已经先做了表情和小动作）：让她按自己的性格回一句。
  /// 太频繁、她正忙、关了这个开关时只有画面上的反应，不说话。[kind] 是 `pat` 或 `poke`，
  /// [count] 是这一小会儿里连着碰了几下。
  ///
  /// `use` 是你点了房间里的东西（猫、杯子、窗户……），她已经去做 [deed] 这段动作了。
  Future<void> reactToTouch(String kind, int count, {String deed = ''}) async {
    if (!_started) return;
    // 摸摸头：心情好一点、亲近一点（关了回话也算）
    final touched = host?.companionCharacter;
    if (touched != null && _settings.moods && (kind == 'pat' || kind == 'poke')) {
      unawaited(mood
          .afterTouch(touched.id, kind)
          .then((_) => notifyListeners())
          .catchError((Object error) {
        debugPrint('[Companion] mood after touch failed: $error');
      }));
    }
    if (!_settings.touchReplies || _proactiveRunning) return;
    final currentHost = host;
    final api = _apiOf();
    final character = currentHost?.companionCharacter;
    if (currentHost == null || api == null || character == null) return;
    if (windowHidden ||
        currentHost.companionBusy ||
        currentHost.companionMuted ||
        currentHost.companionUserTyping) {
      return;
    }
    final many = count >= 3;
    final reason = switch (kind) {
      'pat' => many ? '我一直在摸你的头，已经摸了好几下了。' : '我刚刚伸手摸了摸你的头。',
      'poke' => many ? '我连着戳了你的脸好几下。' : '我刚刚用手指戳了戳你的脸。',
      'use' => RoomSense.askedTo(deed),
      _ => null,
    };
    if (reason == null) return;
    final startedAt = _clock();
    final last = _lastTouchReplyAt;
    if (last != null && startedAt.difference(last) < touchReplyGap) return;
    _lastTouchReplyAt = startedAt;
    _proactiveRunning = true;
    try {
      await _sayUnprompted(character, api,
          reason: reason,
          startedAt: startedAt,
          insist: true,
          touch: true,
          // 手上正做着这件事，别被这句话自带的动作打断
          keepHands: kind == 'use');
    } catch (error) {
      debugPrint('[Companion] touch reply failed: $error');
    } finally {
      _proactiveRunning = false;
    }
  }

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  String _modeText(ScreenSnapshot snapshot) {
    final app = ScreenJournal.friendlyName(snapshot.foreground.process);
    return switch (snapshot.mode) {
      ScreenMode.gaming => '在打游戏（$app）',
      ScreenMode.watching => '在全屏看视频（$app）',
      ScreenMode.quiet => '在开会或通话（$app）',
      ScreenMode.away => '不在电脑前',
      ScreenMode.normal => snapshot.foreground.isSelf ? '正看着你这边' : '在用$app',
    };
  }

  /// “此刻的情况”：时间、她看到的屏幕、她记得的事。放进提示词的第二条系统消息。
  String buildSituation(String characterId, {String query = ''}) {
    final now = _clock();
    final buffer = StringBuffer()
      ..writeln('=== 此刻的情况（只有你知道，不要照着念出来）===')
      ..writeln('现在是 ${now.year}年${now.month}月${now.day}日 星期${_weekdays[now.weekday - 1]} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}。');
    // 聊天记录里看不出隔了多久：久没说话时告诉她，免得把几小时前的话当成刚才
    final history = _saidBefore(characterId, query);
    if (history.isNotEmpty) {
      final gap = now.difference(history.last.timestamp);
      if (gap >= DeepSeekApi.quietGap) {
        buffer.writeln('我们上一次说话是${DeepSeekApi.gapText(gap)}前。');
      }
    }
    // 你在设置的「关于你」里填的：名字、她怎么叫你、生日、在一起的日子
    try {
      final about = UserProfile.load(storage).describe(now);
      if (about.isNotEmpty) buffer.writeln(about);
      final worldLine = WorldContext.buildContextLine(storage, now: now);
      if (worldLine.isNotEmpty) buffer.writeln(worldLine);
      if (WorldContext.configuredCity(storage).isNotEmpty &&
          WorldContext.cachedWeather(storage, now: now) == null) {
        unawaited(WorldContext.refreshWeather(storage, now: now));
      }
    } catch (error) {
      debugPrint('[Companion] user profile unavailable: $error');
    }
    final snapshot = sense.last;
    if (!_seesScreen) {
      buffer.writeln(notWatchingNote);
      if (_mode.brief != null) buffer.writeln(_mode.brief);
    }
    final character = storage.getCharacter(characterId);
    // 屏幕上的事只在工作陪伴、游戏陪伴里才告诉她
    if (_seesScreen && snapshot != null) {
      buffer.writeln(_mode.brief);
      if (_mode == CompanionMode.game &&
          _settings.gameNeedsName &&
          _settings.openMic &&
          character != null) {
        buffer.writeln('我开着麦打游戏，也会跟队友说话；'
            '喊你「${CharacterNames.nameOf(character)}」或者正接着你的话说时，才是在跟你说。');
      }
      final fastMode =
          _mode == CompanionMode.game || _mode == CompanionMode.watch;
      final lines = fastMode
          ? journal.render(
              now,
              window: const Duration(seconds: 90),
              max: 4,
              showAge: true,
              latestAppOnly: true,
            )
          : journal.render(
              now,
              window: const Duration(minutes: 10),
              max: 5,
              showAge: true,
            );
      if (lines.isNotEmpty) {
        buffer
          ..writeln('你能看到我的电脑屏幕（纯灰的一块是你自己的窗口，不用提）。我最近在做的事（按时间先后，注意距今时间，只聊当前最新进展）：')
          ..writeln(lines);
      }
      if (_mode == CompanionMode.work && _settings.workNativeText) {
        final nativeWork = workContext.render(now);
        if (nativeWork.isNotEmpty) {
          buffer
            ..writeln()
            ..writeln(nativeWork);
        }
      }
      if (_mode == CompanionMode.game && _settings.gameStateSense) {
        final liveGame = gameState.renderSituation(now);
        if (liveGame.isNotEmpty) {
          buffer
            ..writeln()
            ..writeln(liveGame);
        }
      }
      buffer.writeln('我现在${_modeText(snapshot)}。');
    }
    // 打游戏时只带和这一局有关的：她的作息、我的日程这些会把话带偏
    final gaming = _seesScreen && _mode == CompanionMode.game;
    if (windowHidden) buffer.writeln('你现在没有出现在屏幕上，我只能听到你的声音。');
    // 她身边的东西：看得见她的时候才说
    if (!windowHidden && !gaming && character != null) {
      final around = _room.describe(character, now);
      if (around.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln(around);
      }
    }
    // 她自己的生活和心情
    if (_settings.dailyLife && character != null && !gaming) {
      buffer
        ..writeln()
        ..writeln(DailyLife.describe(character, now,
            storage: storage,
            place: windowHidden ? null : _room.placeOf(character)));
    }
    if (_settings.moods) {
      buffer
        ..writeln()
        ..writeln(MoodService.describe(
            mood.load(characterId, history: history), now));
    }
    final promised = gaming ? '' : reminders.render(now);
    if (promised.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(promised);
    }
    final lessons = gaming ? '' : timetable.render(now, query: query);
    if (lessons.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(lessons);
    }
    if (_settings.memory) {
      // 你说过要发生的事：快到的、刚过去还没问过的
      final plans = gaming ? '' : memory.renderEvents(characterId, now);
      if (plans.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln(plans);
      }
      final recentQuery = [
        if (query.trim().isNotEmpty) query.trim(),
        for (final m in history.length > 4
            ? history.sublist(history.length - 4)
            : history)
          m.content,
      ].join(' ');
      final remembered = gaming && query.trim().isEmpty
          ? ''
          : memory.render(characterId, query: recentQuery);
      if (remembered.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln(remembered);
      }
    }
    if (gaming) {
      buffer
        ..writeln()
        ..write(gameProfile.rules);
      return buffer.toString();
    }
    buffer.write(_seesScreen
        ? '可以自然地结合这些情况说话，但不要每句都提屏幕，也不要复述窗口标题。'
        : '可以自然地结合这些情况说话。');
    return buffer.toString();
  }

  /// 最后补一段“这个场合里她会怎么说”，离你这句话最近。
  String _withTone(String situation, String characterId) {
    final scene = _seesScreen ? SceneTone.of(_mode) : null;
    return scene == null
        ? situation
        : '$situation\n\n${SceneTone.describe(characterId, scene)}';
  }

  /// 她说话该用多大的声音：陪你工作时压低一点，别吓你一跳。
  double get speechVolume => _mode == CompanionMode.work ? quietVolume : 1;
  static const quietVolume = 0.7;

  /// 她现在能不能看到屏幕：开着工作陪伴或游戏陪伴，并且没有暂停。
  bool get _seesScreen => _mode.watchesScreen && !_settings.paused;

  /// 看不到屏幕时补给她的说明：聊天记录里以前看着屏幕说的话都是当时的事。
  static const notWatchingNote = '你现在看不到我的电脑屏幕。'
      '聊天记录里你以前看着屏幕说过的那些（游戏比分、画面、窗口、视频）都是当时的事，已经过去了；'
      '我没提起就别再说，也别猜我现在在做什么。';

  /// 说到屏幕时才会用的词，一出现就算在问屏幕。
  static final _screenWords = RegExp(
      r'屏幕|画面|截图|帮我看|看得到|看到了吗|这局|这把|这关|这题|这段|这句|报错'
      r'|左上|右上|左下|右下|左边|右边|左侧|右侧|顶部|底部|角落|任务栏|弹窗|窗口|按钮|图标|标签页'
      r'|第[一二三四五六七八九十百\d]+行|这行|那行|这一行|写的什么|写着|显示的|什么字');

  /// “这个 / 这是 / 这里”“怎么样 / 怎么办 / 什么意思”单独出现不算在问屏幕
  /// （“这个周末去哪”“明天面试怎么办”）：要么前面是“你看 / 看看”，要么是在问“这个……是什么 / 怎么办”。
  /// 原来这些词单独出现就算，工作陪伴里随口一句话都会截高清图，回答还会跑到屏幕上去。
  static final _screenPointing = RegExp(
      r'(你看|看看|看一下|看下)[^，。！？,.!?]{0,4}[这那]'
      r'|(这个|这是|这里|这儿|这边|这块)(?!周|月|星期|礼拜|时候|年|假期|季|学期|人|事)'
      r'[^，。！？,.!?]{0,10}'
      r'(什么|啥|怎么办|怎么弄|怎么改|怎么回事|对不对|对吗|怎么样|为什么|为啥|哪里错)');

  /// 这一轮你在问屏幕上的东西、而截图直接附在消息里时，补给她的说明。
  static const askScreenWithImage = '=== 这句话在问屏幕 ===\n'
      '我这句话问的是屏幕上的东西，消息里附了一张当前屏幕的高清截图。'
      '先在截图里找到我说的那块（我提到的位置、窗口、按钮、文字、行号；没说位置就找和问题最相关的部分），'
      '看清楚再回答：具体说出那里是什么，文字、数字照原样说出来；看不清或找不到就直说，别编。'
      '$checkItYourself'
      '截图里纯灰的一块是你自己的窗口，别提它。'
      '这次可以多说几句，150字以内，还是用你平时的口吻。';

  /// 问的是对不对、结果是多少、为什么报错时：要给结论，不能只说“我不敢乱说”。
  static const checkItYourself = '我问对不对、结果是多少、哪里错了，你就自己把那一步重新算一遍、查一遍，'
      '直接告诉我结论和错在哪；不懂行也没关系，按你的性格说出来就行，别推给我自己去核对。';

  /// 识图模型替她仔细看过之后，补给她的说明。
  static String askScreenLooked(String answer) => '=== 你刚仔细看了屏幕 ===\n'
      '我这句话问的是屏幕上的东西，你刚刚凑近仔细看了一眼，看到的是：$answer\n'
      '用你自己的口吻把我问的那块告诉我：具体、准确，文字和数字照原样说；'
      '上面没提到的就说没看清，别编。$checkItYourself这次可以多说几句，150字以内。';

  static const askScreenMissed = '=== 这句话在问屏幕 ===\n'
      '我这句话问的是屏幕上的东西，但你这次没看清（可能是不让看的应用，或者截图失败了）。'
      '老实告诉我没看清，别编。';

  /// 这句话像不像在指屏幕上的东西。
  static bool mentionsScreen(String text) =>
      _screenWords.hasMatch(text) || _screenPointing.hasMatch(text);

  /// 你跟她说话了：主动搭话的节奏从这时重新算。
  void noteUserSpoke() {
    if (!_started) return;
    _lastUserMessageAt = _clock();
    _ignoredCount = 0;
    // 你已经先开口了，她不用再打“刚打开应用”的招呼
    _appOpenedAt = null;
  }

  /// 你多半说完了、但还没确定时，先把这一轮要带的东西备好。不留任何痕迹（不记时间、不写记忆）；
  /// 不适合提前想的返回 null。
  Future<ChatPreparation?> prepareAhead(
      String userText, String characterId) async {
    if (!_started) return null;
    // “记住……”要等确定的原话，听到一半就记会记错
    if (_settings.memory && MemoryService.rememberRequest(userText) != null) {
      return null;
    }
    // 要请另一个识图模型去看高清图的（三五秒、另算用量），等确定了再看
    if (_mode.watchesScreen &&
        mentionsScreen(userText) &&
        !_useDirectVision(_apiOf(), _visionOf())) {
      return null;
    }
    return _prepareReply(userText, characterId, ahead: true);
  }

  /// 用户发消息前调用：返回要附加的情境说明，以及需要时的当前截图序列。
  Future<ChatPreparation> prepareChat(
      String userText, String characterId) async {
    if (!_started) {
      return (
        context: null,
        image: null,
        images: const <Uint8List>[],
        tuning: null
      );
    }
    noteUserSpoke();
    return _prepareReply(userText, characterId);
  }

  /// 你说这句话之前的聊天记录：这句话多半已经先存进去了，要去掉。
  List<Message> _saidBefore(String characterId, String text) {
    final all = storage.getMessages(characterId);
    return text.trim().isNotEmpty &&
            all.isNotEmpty &&
            all.last.isUser &&
            all.last.content.trim() == text.trim()
        ? all.sublist(0, all.length - 1)
        : all;
  }

  /// 你问起以前的事：去全部聊天记录里把原话翻出来。没在说以前的事时是空串。
  Future<String> _recallPast(String userText, String characterId) async {
    if (!_settings.memory) return '';
    // 打游戏时“上次那把”这种随口一提不翻，明确在问才翻
    if (_mode == CompanionMode.game && !HistoryRecall.asksPast(userText)) {
      return '';
    }
    try {
      final api = _apiOf();
      final all = _saidBefore(characterId, userText);
      final seen = DeepSeekApi.recentWindow(all).length;
      return await HistoryRecall.recall(userText,
          older: all.sublist(0, all.length - seen),
          all: all,
          now: _clock(),
          complete: api == null ? null : _jsonCompleter(api, maxTokens: 120));
    } catch (error) {
      debugPrint('[Companion] recall failed: $error');
      return '';
    }
  }

  Future<ChatPreparation> _prepareReply(String userText, String characterId,
      {bool ahead = false}) async {
    // 和下面看屏幕的事同时做，不多等
    final recalling = _recallPast(userText, characterId);
    Uint8List? image;
    var images = const <Uint8List>[];
    String? extra;
    String? imageNote;
    // 你说“记住……”：当场记下，不等攒够一批对话再整理
    String? remembered;
    if (_settings.memory && !ahead) {
      final content = MemoryService.rememberRequest(userText);
      if (content != null) {
        try {
          await memory.remember(characterId, content,
              category: MemoryCategories.guess(content));
          remembered = MemoryService.rememberedNote(content);
        } catch (error) {
          debugPrint('[Companion] remember failed: $error');
        }
      }
    }
    final api = _apiOf();
    final vision = _visionOf();
    final asksScreen = mentionsScreen(userText);
    final activeVisualMode =
        _mode == CompanionMode.game || _mode == CompanionMode.watch;

    // 工作模式优先用本机 UI Automation + 离线 OCR + 剪贴板拿到清晰原文，延迟 < 150ms、免模糊猜字；
    // 仅在视觉/设计类软件、明确问视觉样式，或本机读不出正文时才回退上传截图。
    var skipWorkScreenshot = false;
    if (_mode == CompanionMode.work &&
        _settings.workNativeText &&
        !_settings.paused) {
      // 随口一句话用刚读过的就行；问到屏幕上的东西才现场再读一遍
      final recent = !asksScreen &&
          workContext.readWithin(const Duration(seconds: 8), _clock());
      final reading = recent
          ? workContext.latest
          : await workContext.refresh(sense.last, _settings, force: true);
      final process =
          reading?.process ?? sense.last?.foreground.process ?? '';
      // 问到屏幕上的字：只有直接读到了原文才不看截图，认图认出来的靠不住
      final hasText = asksScreen
          ? reading?.hasExactText ?? false
          : reading?.hasUsableText ?? workContext.hasFreshUsableText(_clock());
      if (hasText &&
          !WorkContextSense.isVisualApp(process) &&
          !WorkContextSense.asksVisualAppearance(userText)) {
        skipWorkScreenshot = true;
        if (asksScreen) {
          extra = '=== 已精准读取当前工作区原文 ===\n'
              '上方「工作区实时原文」来自本机原生读取（代码、报错或网页文字准确无误），'
              '请直接对照原文精准回答，150字以内，保持你的口吻。'
              '$checkItYourself';
        }
      }
    }

    // 只有开着工作/游戏/看剧陪伴才会看屏幕；游戏与看剧时随口一句也多半在指画面
    if (api != null &&
        _mode.watchesScreen &&
        !skipWorkScreenshot &&
        (activeVisualMode || asksScreen)) {
      final useDirect = _useDirectVision(api, vision);
      // 问到屏幕上的东西时截高清图：按模型会看的像素上限截，小字也能看清
      final maxPixels = (useDirect ? api.provider : (vision?.provider ?? api.provider))
          .fineCapturePixels;
      try {
        // 有放大图的游戏，问到小字也够看清；别的游戏问到画面细节时仍走下面的高清图
        if (useDirect &&
            _mode == CompanionMode.game &&
            (!asksScreen || gameProfile.crops.isNotEmpty)) {
          final view = await sense.captureGameView(_effective, gameProfile,
              keepSpeechFrame: ahead);
          if (view != null) {
            images = view.images;
            image = view.current;
            imageNote = view.note;
          }
        } else if (useDirect) {
          final frames = await sense.captureSequenceForChat(
            _effective,
            fine: asksScreen,
            maxPixels: maxPixels,
            maxFrames: asksScreen ? 1 : 3,
          );
          if (frames.isNotEmpty) {
            images = frames;
            image = frames.last;
          }
          if (asksScreen && image != null) extra = askScreenWithImage;
        } else if (vision != null && asksScreen) {
          // 语言模型看不到截图：让识图模型带着你的原话去看（约 3~5 秒）
          final answer = await sense.lookCloser(
              _effective,
              (jpeg, hint) =>
                  vision.lookCloser(jpeg, question: userText, hint: hint),
              maxPixels: maxPixels);
          extra = answer == null ? askScreenMissed : askScreenLooked(answer);
        } else if (vision != null) {
          // 独立识图模式下打游戏/看剧随口一句：刚看过就直接用记录，否则现看一眼
          await sense.lookNow(_effective, _detailedLook(vision),
              maxAge: const Duration(seconds: 8));
        }
      } catch (error) {
        debugPrint('[Companion] capture for chat failed: $error');
      }
    }
    final past = await recalling;
    final situation = buildSituation(characterId, query: userText);
    return (
      context: _withTone(
          [
            situation,
            if (extra != null) extra,
            if (remembered != null) remembered,
            if (past.isNotEmpty) past
          ].join('\n\n'),
          characterId),
      image: image,
      images: images,
      tuning: _mode == CompanionMode.game ? _gameTuning(imageNote) : null,
    );
  }

  /// 她回复完之后调用：记下时间，并在后台按需整理长期记忆。
  void afterReply(Character character) {
    if (!_started) return;
    _lastAssistantAt = _clock();
    final history = storage.getMessages(character.id);
    if (_settings.moods) unawaited(_moodAfterReply(character.id, history));
    final api = _apiOf();
    if (!_settings.memory || api == null) return;
    unawaited(_trackPlans(character.id, api, history));
    unawaited(memory.maybeConsolidate(
      characterId: character.id,
      characterName: CharacterNames.nameOf(character),
      messages: history,
      screenDigest: _settings.paused ? '' : journal.digest(_clock()),
      complete: _jsonCompleter(api, maxTokens: 1500),
    ));
  }

  // ---------------------------------------------------------------- 陪学

  static const _studyTalkKey = 'companion_study_talk_v1';

  /// 陪学里安静了这么久，就把刚说的整理进记忆
  static const studySettleAfter = Duration(seconds: 60);
  Timer? _studyTimer;

  /// 陪学时带上的：今天的日子、她记得的你的事、你的日程和课表。
  String studyBackground(String characterId, {String query = ''}) {
    if (!_started) return '';
    final now = _clock();
    final world = WorldContext.buildContextLine(storage, now: now);
    return [
      '现在是 ${now.year}年${now.month}月${now.day}日 星期${_weekdays[now.weekday - 1]} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}。$world',
      timetable.render(now, query: query),
      if (_settings.memory) ...[
        memory.renderEvents(characterId, now),
        memory.render(characterId, query: query),
      ],
    ].where((part) => part.isNotEmpty).join('\n\n');
  }

  /// 陪学里聊完一轮。陪学的对话不在聊天记录里：你说“记住……”和将来的安排当场记下，
  /// 其余的攒着，安静一会儿、收起陪学或者下次启动时整理进记忆。
  Future<void> studyTalked(
      Character character, Message said, Message reply) async {
    if (!_started || !_settings.memory) return;
    final pending = _studyTalk();
    final list = pending.putIfAbsent(character.id, () => [])
      ..addAll([said, reply]);
    if (list.length > 60) list.removeRange(0, list.length - 60);
    await _saveStudyTalk(pending);
    _studyTimer?.cancel();
    _studyTimer = Timer(studySettleAfter, () => unawaited(settleStudyTalk()));
    final content = MemoryService.rememberRequest(said.content);
    if (content != null) {
      await memory.remember(character.id, content,
          category: MemoryCategories.guess(content));
    }
    final api = _apiOf();
    if (api == null) return;
    await memory.noteEvents(
      characterId: character.id,
      userText: said.content,
      previousLine: list.length > 2 ? list[list.length - 3].content : '',
      complete: _jsonCompleter(api, maxTokens: 300),
    );
  }

  /// 把攒着的陪学对话整理进记忆；没整理成的留着下次再来。
  Future<void> settleStudyTalk() async {
    _studyTimer?.cancel();
    final api = _apiOf();
    if (!_started || !_settings.memory || api == null) return;
    try {
      for (final MapEntry(key: id, value: talk) in _studyTalk().entries) {
        final character = storage.getCharacter(id);
        // 只有“嗯”“开始吧”这种的不值得问一次模型，攒着
        final words = talk
            .where((m) => m.isUser)
            .fold<int>(0, (sum, m) => sum + m.content.trim().length);
        if (character == null || words < 6) continue;
        final done = await memory.absorbStudyTalk(
          characterId: id,
          characterName: CharacterNames.nameOf(character),
          talk: talk,
          complete: _jsonCompleter(api, maxTokens: 1500),
        );
        if (!done) continue;
        // 整理的这几秒里又说了新的：只去掉整理过的
        final latest = _studyTalk();
        final seen = {for (final m in talk) m.id};
        latest[id]?.removeWhere((m) => seen.contains(m.id));
        await _saveStudyTalk(latest);
      }
    } catch (error) {
      debugPrint('[Companion] study talk not settled: $error');
    }
  }

  /// 你清掉了陪学记录：还没整理的也不留。
  Future<void> forgetStudyTalk(String characterId) {
    _studyTimer?.cancel();
    return _saveStudyTalk(_studyTalk()..remove(characterId));
  }

  /// 清除她的长期记忆，连还没整理的陪学对话一起。
  Future<void> clearMemory(String characterId) async {
    await forgetStudyTalk(characterId);
    await memory.clear(characterId);
  }

  Map<String, List<Message>> _studyTalk() {
    final raw = storage.getSetting<dynamic>(_studyTalkKey);
    final result = <String, List<Message>>{};
    if (raw is! Map) return result;
    for (final entry in raw.entries) {
      final id = entry.key, list = entry.value;
      if (id is! String || list is! List) continue;
      result[id] = [
        for (final item in list)
          if (item is Map && item['text'] is String && item['ms'] is int)
            Message(
              id: '${item['id']}',
              characterId: id,
              role: item['user'] == true ? 'user' : 'assistant',
              content: item['text'] as String,
              timestamp: DateTime.fromMillisecondsSinceEpoch(item['ms'] as int),
            ),
      ];
    }
    return result;
  }

  Future<void> _saveStudyTalk(Map<String, List<Message>> talk) =>
      storage.setSetting(_studyTalkKey, {
        for (final entry in talk.entries)
          if (entry.value.isNotEmpty)
            entry.key: [
              for (final m in entry.value)
                {
                  'id': m.id,
                  'user': m.isUser,
                  'text': m.content,
                  'ms': m.timestamp.millisecondsSinceEpoch,
                },
            ],
      });

  /// 聊完一轮：按你这句话和她回复的表情改她的心情、涨亲密度。
  Future<void> _moodAfterReply(String characterId, List<Message> history) async {
    try {
      Message? reply, said;
      for (var i = history.length - 1; i >= 0; i--) {
        final message = history[i];
        if (reply == null) {
          if (!message.isUser) reply = message;
        } else if (message.isUser) {
          said = message;
          break;
        }
      }
      if (reply == null || said == null) return;
      await mood.afterExchange(characterId,
          userText: said.content, herEmotion: reply.emotion, history: history);
      notifyListeners();
    } catch (error) {
      debugPrint('[Companion] mood update failed: $error');
    }
  }

  /// 她这句话的表情按她现在的心情修一下：还在生你的气时，不会下一句就笑（你在道歉、哄她除外）。
  String moodEmotion(String characterId, String emotion, String userText) {
    if (!_started || !_settings.moods) return emotion;
    return MoodService.filterEmotion(mood.load(characterId), emotion, userText);
  }

  /// 她现在的心情（页面上表情的底色、待机挑哪个小动作）；没开这个功能、或者没启动时是 null。
  MoodState? moodOf(String characterId) =>
      _started && _settings.moods ? mood.load(characterId) : null;

  static JsonCompleter _jsonCompleter(DeepSeekApi api, {required int maxTokens}) =>
      (system, user) => api.completeText(
            messages: [
              {'role': 'system', 'content': system},
              {'role': 'user', 'content': user},
            ],
            maxTokens: maxTokens,
            json: true,
          );

  /// 她回完一句之后：你刚才那句话里要是提到了将来的事（“周五面试”），记进日程；
  /// 她这句回复里已经关心过的事，记成关心过了；过期的清掉。
  Future<void> _trackPlans(
      String characterId, DeepSeekApi api, List<Message> history) async {
    try {
      await memory.pruneEvents(characterId);
      Message? reply, said;
      var previous = '';
      for (var i = history.length - 1; i >= 0; i--) {
        final message = history[i];
        if (reply == null) {
          if (!message.isUser) reply = message;
        } else if (said == null) {
          if (message.isUser) said = message;
        } else {
          if (!message.isUser) previous = message.content;
          break;
        }
      }
      if (said != null) {
        await memory.noteEvents(
          characterId: characterId,
          userText: said.content,
          previousLine: previous,
          complete: _jsonCompleter(api, maxTokens: 300),
        );
      }
      if (reply != null) await memory.markMentioned(characterId, reply.content);
    } catch (error) {
      debugPrint('[Companion] track plans failed: $error');
    }
  }

  /// 点麦克风按钮：没在录就开始，在录就结束并发送。
  Future<void> toggleMic() async {
    if (!_started) return;
    if (voice.state == VoiceInputState.recording) {
      await voice.pushEnd();
    } else if (voice.state != VoiceInputState.transcribing) {
      await voice.pushStart();
    }
  }

  bool _disposed = false;

  /// 释放之后还在路上的异步回调（一轮 tick、语音状态变化）不再通知界面。
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _gameStateTimer?.cancel();
    _overheardTimer?.cancel();
    _petSizeTimer?.cancel();
    _studyTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(gameState.dispose());
    unawaited(voice.dispose());
    _mimoAsr.dispose();
    if (_started) unawaited(bridge.setTray(enabled: false));
    super.dispose();
  }
}

/// 系统能力桥。默认是空实现；真实应用在 `main()` 里换成 Windows 实现。
final desktopBridgeProvider =
    Provider<DesktopBridge>((ref) => const NoopDesktopBridge());

final companionControllerProvider =
    ChangeNotifierProvider<CompanionController>((ref) {
  return CompanionController(
    bridge: ref.watch(desktopBridgeProvider),
    storage: ref.watch(storageServiceProvider),
    apiOf: () => ref.read(llmApiProvider),
    visionOf: () => ref.read(visionApiProvider),
    autoPlayOf: () => ref.read(autoPlayVoiceProvider),
  );
});
