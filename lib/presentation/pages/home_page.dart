import 'dart:async';
import 'dart:io' show Directory, File, Platform;
import 'dart:convert';
import 'dart:math' show Random, max, min, sin;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/chat_search.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/constants.dart';
import '../../core/reply_bubbles.dart';
import '../../core/theme.dart';
import '../../data/backup_service.dart';
import '../../data/deepseek_api.dart'
    show ApiRequestException, CancelToken, CancelledException;
import '../../data/llm_provider.dart' show accountProblemMessages;
import '../../data/ambient_audio_mixer.dart';
import '../../data/weather_ambience.dart';
import '../../data/user_profile.dart';
import '../../data/voice_log.dart';
import '../../data/preset_characters.dart';
import '../../data/qwen_realtime_tts.dart' show QwenRealtimeTts;
import '../../domain/ahead_reply.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';
import '../../domain/voice_provider.dart';
import '../../core/rooms.dart';
import '../../domain/background_provider.dart';
import '../../domain/data_safety.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/companion_mode.dart';
import '../../domain/companion/companion_settings.dart';
import '../../domain/companion/companion_tools.dart';
import '../../domain/companion/voice_input.dart';
import '../../domain/companion/weather_sound.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../../models/message.dart';
import '../widgets/ambient_noise_panel.dart';
import '../widgets/weather_sound_button.dart';
import '../widgets/photo_studio_overlay.dart';
import '../widgets/avatar_display.dart'
    if (dart.library.html) '../widgets/avatar_display_web.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/character_portrait.dart';
import '../widgets/chat_input.dart';
import '../widgets/chat_search_bar.dart';
import '../widgets/chat_wheel_region.dart';
import '../widgets/glass.dart';
import '../widgets/confirm_dialog.dart';
import '../widgets/high_five_control.dart';
import '../widgets/mic_button.dart';
import '../widgets/page_route.dart';
import '../widgets/pet_window.dart';
import '../widgets/study_panel.dart';
import '../widgets/study_music_panel.dart';
import 'character_list_page.dart';
import 'settings_page.dart';

/// 主页顶部的陪伴方式。
enum _HomeMode { chat, work, game, watch, study }

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  static const _weekdayNames = ['一', '二', '三', '四', '五', '六', '日'];

  /// 聊天记录里隔天的地方插的那行字：“今天”“昨天”“11月12日 周四”。
  static String dayLabel(DateTime day, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(day.year, day.month, day.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return '今天';
    if (diff == 1) return '昨天';
    final text = '${day.month}月${day.day}日 周${_weekdayNames[day.weekday - 1]}';
    return day.year == now.year ? text : '${day.year}年$text';
  }

  /// 第 [index] 条消息是不是新的一天的第一条（它上面要插日期）。
  static bool startsNewDay(List<Message> messages, int index) {
    if (index == 0) return true;
    final a = messages[index - 1].timestamp, b = messages[index].timestamp;
    return a.year != b.year || a.month != b.month || a.day != b.day;
  }

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> implements CompanionHost {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocus = FocusNode(debugLabel: 'chat-input');

  // ---- 在聊天里查找 ----
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'chat-search');
  bool _searching = false;

  // ---- 去掉背景的桌宠 ----
  /// 她在小窗里占的范围
  Rect _petBox = Rect.zero;

  /// 按钮和输入框露出来了没有：鼠标在她身上、或者正在打字时露出来
  bool _petControls = false;
  Timer? _petControlsTimer;

  /// 小窗里开着输入框或大小滑块
  bool _petPanel = false;

  /// 小窗四边伸到屏幕外的部分
  EdgeInsets _petHidden = EdgeInsets.zero;
  StreamSubscription<EdgeInsets>? _petPlacedSub;
  StreamSubscription<bool>? _petHoverSub;
  List<Rect> _sentRegions = const [];

  /// 停在哪条命中上（消息 id）。按 id 记：查找时来了新消息，下标会变
  String? _searchHitId;
  final GlobalKey _searchHitKey = GlobalKey();

  /// 这一轮布局里列表造了哪几条，查找跳转时据此判断该往哪边滚
  int _builtFirst = 1 << 30, _builtLast = -1;

  /// 桌面陪伴总控（看屏幕、主动搭话、语音输入、桌宠小窗）
  late final CompanionController _companion;

  /// 桌宠小窗里显示的她最近说的一句话
  String? _petBubble;
  Timer? _petBubbleTimer;
  bool _wasPetMode = false;

  // ---- CompanionHost：让陪伴总控知道现在的状态，并能把一句话表现出来 ----

  @override
  Character? get companionCharacter =>
      mounted ? ref.read(currentCharacterProvider) : null;

  /// 她的声音此刻真的在播放（还在想回复、准备声音时不算）：开放麦只在这时
  /// 才要求你说满两秒才打断她、外放时才捂住耳朵。
  @override
  bool get companionSpeaking =>
      mounted && ref.read(voiceStatusProvider) == speakingStatus;

  @override
  bool get companionBusy =>
      !mounted ||
      ref.read(isSendingProvider) ||
      ref.read(voiceNotifierProvider) ||
      ref.read(voiceStatusProvider) != null;

  @override
  bool get companionMuted => !mounted || _studyMode;

  /// 你最近一次在输入框里敲字的时间。
  DateTime? _lastTypedAt;
  String _lastDraft = '';

  /// 敲完字这么久之内、草稿还没发出去，都算“正在打字”：她不主动插话。
  /// 草稿一直放着不发时，过了这段时间她照常可以开口。
  static const _typingWindow = Duration(seconds: 20);

  @override
  bool get companionUserTyping {
    final typedAt = _lastTypedAt;
    return mounted &&
        typedAt != null &&
        _inputController.text.trim().isNotEmpty &&
        DateTime.now().difference(typedAt) < _typingWindow;
  }

  /// 你这会儿正在敲字（停手几秒后就不算了）：她微微凑近、看着你。
  bool _attentive = false;
  Timer? _attentiveTimer;

  /// 停手这么久之后她不再保持“看着你打字”的样子。
  static const _attentiveWindow = Duration(seconds: 8);

  void _setAttentive(bool value) {
    _attentiveTimer?.cancel();
    if (value) {
      _attentiveTimer = Timer(_attentiveWindow, () => _setAttentive(false));
    }
    if (value != _attentive && mounted) setState(() => _attentive = value);
  }

  void _onDraftChanged() {
    final text = _inputController.text;
    // 光标、选区变化也会通知，这里只管文字真的变了
    if (text == _lastDraft) return;
    final wasEmpty = _lastDraft.trim().isEmpty;
    _lastDraft = text;
    if (text.trim().isEmpty) {
      _setAttentive(false);
      return;
    }
    _setAttentive(true);
    _lastTypedAt = DateTime.now();
    // 你刚开始打字：趁这会儿把连接建好，她回话时少等一次握手
    if (wasEmpty) _warmReply();
  }

  @override
  Future<void> deliverProactive(Message message) async {
    if (!mounted) return;
    ref.read(messageRefreshProvider.notifier).state++;
    final character = ref.read(currentCharacterProvider);
    if (character == null || character.id != message.characterId) return;
    final generation = ++_replyGeneration;
    _reactionId = '${character.id}:$generation';
    _triggerAction(message.action, message.emotion);
    _showPetBubble(message.content);
    if (ref.read(autoPlayVoiceProvider)) {
      _speakLine(character, message.content, emotion: message.emotion);
    }
    _scrollToBottom(force: true);
  }

  @override
  Future<void> submitVoiceText(String text) async {
    if (!mounted) return;
    if (_studyMode) {
      await _studyLink.send?.call(text);
      return;
    }
    await _sendMessage(text);
  }

  /// 你话音刚落她就开始想的那条回复；[lastId] 是开始想时聊天记录的最后一条。
  ({
    AheadReply reply,
    ChatPreparation preparation,
    String characterId,
    String? lastId,
    DateTime at
  })? _ahead;
  int _aheadTicket = 0;

  String? _lastMessageId(String characterId) =>
      ref.read(storageServiceProvider).getMessages(characterId).lastOrNull?.id;

  void _dropAhead() {
    _aheadTicket++;
    _ahead?.reply.cancel();
    _ahead = null;
  }

  @override
  void prepareVoiceReply(String text) {
    if (!mounted) return;
    if (_studyMode) {
      _studyLink.prepare?.call(text);
      return;
    }
    if (_sendsInFlight > 0) return;
    if (_ahead?.reply.matches(text) ?? false) return;
    unawaited(_thinkAhead(text));
  }

  Future<void> _thinkAhead(String text) async {
    _dropAhead();
    final ticket = _aheadTicket;
    final character = ref.read(currentCharacterProvider);
    if (character == null) return;
    try {
      final lastId = _lastMessageId(character.id);
      final preparation = await _companion.prepareAhead(text, character.id);
      if (preparation == null || !mounted || ticket != _aheadTicket) return;
      final reply = ref.read(chatNotifierProvider.notifier).thinkAhead(
          character, text,
          extraContext: preparation.context,
          imageJpeg: preparation.image,
          images: preparation.images.isEmpty ? null : preparation.images,
          tuning: preparation.tuning);
      if (reply == null) return;
      _ahead = (
        reply: reply,
        preparation: preparation,
        characterId: character.id,
        lastId: lastId,
        at: DateTime.now()
      );
    } catch (error) {
      debugPrint('[HomePage] think ahead failed: $error');
    }
  }

  /// 你真正发出来的是 [text]：和先想着的是同一句、这中间聊天也没变，就接着用。
  ({AheadReply reply, ChatPreparation preparation})? _takeAhead(
      String text, String characterId) {
    final ahead = _ahead;
    if (ahead != null &&
        ahead.reply.matches(text) &&
        ahead.characterId == characterId &&
        ahead.lastId == _lastMessageId(characterId) &&
        DateTime.now().difference(ahead.at) < const Duration(seconds: 8)) {
      _ahead = null;
      _aheadTicket++;
      return (reply: ahead.reply, preparation: ahead.preparation);
    }
    _dropAhead();
    return null;
  }

  /// 你开始打字、开始说话了：把语言模型和语音的连接都先建好。
  void _warmReply({bool model = true}) {
    if (model) unawaited(ref.read(llmApiProvider)?.warmUp());
    if (!ref.read(autoPlayVoiceProvider)) return;
    final engine = _voiceNotifier.engine;
    final character = ref.read(currentCharacterProvider);
    if (engine is QwenRealtimeTts && character != null) engine.expect(character);
    _voiceNotifier.warmUp();
  }

  @override
  void warmUpSpeech() {
    if (mounted) _warmReply(model: false);
  }

  @override
  void interruptSpeech() {
    if (!mounted) return;
    _dropAhead();
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    _stopAvatarAudio();
    // 你开口了：趁你说话这会儿把语音连接建好，她回话时少等一次握手
    _warmReply();
  }

  @override
  void showCompanionNotice(String message) {
    if (!mounted) return;
    VoiceLog.write('[提示] $message');
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void sayAside(String line) {
    final character = ref.read(currentCharacterProvider);
    if (!mounted || character == null) return;
    _reactionId = '${character.id}:${++_replyGeneration}';
    _triggerAction('talk', 'neutral');
    _showPetBubble(line);
    _speakLine(character, line);
  }

  /// 朗读一句她说的话（音色选择规则与普通回复一致）。
  void _speakLine(Character character, String content, {String? emotion}) {
    const supportedVoices = {'冰糖', '茉莉'};
    final settingVoice = ref
            .read(storageServiceProvider)
            .getSetting<String>(AppConstants.ttsVoiceKey) ??
        AppConstants.defaultVoice;
    final rawVoice =
        character.voiceName.isNotEmpty ? character.voiceName : settingVoice;
    final voice = supportedVoices.contains(rawVoice) ? rawVoice : settingVoice;
    ref.read(voiceNotifierProvider.notifier).speak(
          _filterBrackets(content),
          characterId: character.id,
          voice: voice,
          voiceDescription: character.voiceDescription,
          character: character,
          emotion: emotion,
        );
  }

  void _showPetBubble(String text) {
    // 只有桌宠小窗需要气泡；大窗口里右侧本来就有完整的聊天记录
    if (!_companion.started || !_companion.settings.petMode) return;
    _petBubbleTimer?.cancel();
    setState(() => _petBubble = text);
    _petBubbleTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _petBubble = null);
    });
  }

  /// 正在等回复的发送数（见 [_sendMessage]）。
  int _sendsInFlight = 0;

  /// 语言模型过了这么久还没写出第一个字，才轻声接一句缓冲语气（声音拉长、不生硬）。
  static const _thinkingSoundDelay = Duration(milliseconds: 3500);

  /// 先应的那一句拖长音。念出来的只是语气，不进聊天记录。
  static const _thinkingSounds = [
    '嗯——，让我想想～',
    '唔——，我想一下哦～',
    '嗯——，等我想一想～',
  ];
  final Random _random = Random();

  /// 上一句回复前面应过一声：这一句就不应了，免得句句都“嗯……”。
  bool _usedThinkingSound = false;

  /// 她正在写的这条回复已经出来的文字：边写边显示。没有时为空串。
  final ValueNotifier<String> _liveReply = ValueNotifier('');

  /// 每发一句话加一：只有最新这一句的回复才边写边显示。
  int _liveToken = 0;

  /// 刚刚边写边显示过的那条回复：换成正式气泡时不再做一次出现动画。
  String? _streamedMessageId;

  /// 发出去但没收到回复的消息（只在本次运行内标记）。
  final Set<String> _failedMessageIds = {};

  /// 首次加载消息后自动跳到底部
  bool _didInitialScroll = false;
  String? _lastCharacterId;
  int _scrollRetries = 0;
  int _replyGeneration = 0;
  String? _reactionId;
  String _interactionState = 'idle';
  bool _studyMode = false;
  bool _studyQuiet = false;
  bool _musicOpen = false;
  bool _musicMinimized = false;

  /// 聊天面板收起：只留最新一句和输入框，把舞台让给她
  bool _chatCollapsed = false;

  /// 流式请求取消令牌（点停止按钮中断正在进行的生成）
  CancelToken? _activeCancelToken;

  /// 环境白噪音、节日纪念日庆祝与 3D 拍照棚状态
  final AmbientNoiseController _ambientController = AmbientNoiseController();
  late final AmbientAudioMixer _ambientMixer = AmbientAudioMixer(
    onStoppedByTimer: () {
      if (mounted) _ambientController.stopAllLocal();
    },
  );

  /// 跟着窗外天气自己响的声音
  final WeatherAmbience _weatherAmbience = WeatherAmbience();
  late final AppLifecycleListener _lifecycle;
  bool _onScreen = true;

  /// 看得见她的房间、又没有别的声音在放时才响；你自己开的白噪音、音乐优先。
  void _syncWeatherSound() {
    if (!mounted) return;
    final settings = _companion.settings;
    final audible = _companion.started &&
        (settings.weatherSound || _weatherVolumeNow != null) &&
        !settings.petMode &&
        _onScreen &&
        !_companion.windowHidden &&
        !_musicOpen &&
        !_ambientController.anyPlaying &&
        _companion.mode != CompanionMode.game &&
        _companion.mode != CompanionMode.watch &&
        ref.read(currentRoomProvider) != null;
    final speaking = ref.read(voiceStatusProvider) == speakingStatus;
    _weatherAmbience.update(
        audible
            ? WeatherSound.of(ref.read(roomWeatherProvider),
                ref.read(roomLightProvider), DateTime.now().month)
            : WeatherSound.silent,
        volume: _weatherVolumeNow ?? settings.weatherVolume,
        ducked: speaking ||
            _companion.voice.state == VoiceInputState.recording,
        // 开放麦、又是外放：雷声鸟叫会被当成你在说话
        quietEvents: settings.openMic && !settings.headphones);
  }

  /// 顶栏的环境音按钮：一点就关，再点恢复。音量被拉到 0 时再打开，回到默认音量。
  Future<void> _toggleWeatherSound() {
    final settings = _companion.settings;
    final on = !settings.weatherSound;
    return _companion.updateSettings(settings.copyWith(
        weatherSound: on,
        weatherVolume: on && settings.weatherVolume == 0
            ? CompanionSettings.defaultWeatherVolume
            : null));
  }

  /// 正在拖顶栏那条音量：马上听得到，松手才存
  double? _weatherVolumeNow;
  void _setWeatherVolume(double volume, {required bool done}) {
    _weatherVolumeNow = done ? null : volume;
    if (!done) return _syncWeatherSound();
    // 拉到底就是关掉，记住原来的音量，再点喇叭还能回来
    final settings = _companion.settings;
    unawaited(_companion.updateSettings(volume == 0
        ? settings.copyWith(weatherSound: false)
        : settings.copyWith(weatherSound: true, weatherVolume: volume)));
  }

  bool _celebrationDismissed = false;
  bool _celebratedOnce = false;
  bool _photoStudioMode = false;
  String _studioCamera = 'half';
  String _studioEmotion = 'happy';
  String _studioAction = 'talk';
  bool _capturingPhoto = false;
  bool _subpageOpen = false;

  /// 子页已经完全盖住主页。转场的时候主页还看得见，不能提前停画面：
  /// 她会突然定住，看着像卡了一下。
  bool _covered = false;

  Future<void> _openSubpage(Widget page) async {
    if (_subpageOpen) return;
    // 出门前停在最新一条，回来还停在最新一条（这期间她可能又说了话）
    final atLatest = !_scrollController.hasClients ||
        _scrollController.position.maxScrollExtent -
                _scrollController.position.pixels <
            240;
    setState(() => _subpageOpen = true);
    final route = SoftPageRoute<void>(page);
    void onStatus(AnimationStatus status) {
      final covered = status == AnimationStatus.completed;
      if (mounted && covered != _covered) setState(() => _covered = covered);
    }

    try {
      final closed = Navigator.of(context).push(route);
      route.animation?.addStatusListener(onStatus);
      await closed;
    } finally {
      if (mounted) {
        setState(() {
          _subpageOpen = false;
          _covered = false;
          if (atLatest) {
            _didInitialScroll = false;
            _scrollRetries = 0;
            _lastJumpExtent = null;
          }
        });
      }
    }
  }

  _HomeMode get _homeMode => _studyMode
      ? _HomeMode.study
      : switch (_companion.mode) {
          CompanionMode.work => _HomeMode.work,
          CompanionMode.game => _HomeMode.game,
          CompanionMode.watch => _HomeMode.watch,
          CompanionMode.chat => _HomeMode.chat,
        };

  /// 切换陪伴方式。工作/游戏/看剧会看屏幕。
  Future<void> _selectMode(_HomeMode next) async {
    if (next == _homeMode || ref.read(isSendingProvider)) return;
    if (next == _HomeMode.study) {
      if (_companion.started) await _companion.setMode(CompanionMode.chat);
      if (mounted && !_studyMode) _toggleStudy();
      return;
    }
    final target = switch (next) {
      _HomeMode.work => CompanionMode.work,
      _HomeMode.game => CompanionMode.game,
      _HomeMode.watch => CompanionMode.watch,
      _ => CompanionMode.chat,
    };
    if (_companion.started && !await _companion.setMode(target)) return;
    if (!mounted) return;
    if (_studyMode) _toggleStudy();
    final talkKey = _companion.talkKeyName;
    switch (target) {
      case CompanionMode.game:
        showCompanionNotice(!_companion.settings.hideInFullscreen
            ? '已开启游戏陪伴，窗口会保留在屏幕上。按住$talkKey说话。'
            : ref.read(autoPlayVoiceProvider)
                ? '已开启游戏陪伴。窗口将在 3 秒后隐藏，仅保留语音。按住$talkKey说话，点击托盘图标可恢复窗口。'
                : '已开启游戏陪伴，但自动朗读处于关闭状态，窗口隐藏后将没有声音。请在设置中打开自动朗读。');
      case CompanionMode.work:
        showCompanionNotice('已开启工作陪伴，将按设定的间隔读取屏幕。');
      case CompanionMode.watch:
        showCompanionNotice('已开启看剧陪伴，将按设定的间隔读取画面。');
      case CompanionMode.chat:
        showCompanionNotice('已停止读取屏幕。');
    }
  }

  void _togglePhotoStudio() {
    if (!_photoStudioMode && _studyMode) _toggleStudy();
    setState(() => _photoStudioMode = !_photoStudioMode);
    final dynamic avatar = _avatarKey.currentState;
    if (avatar != null) unawaited(avatar.setStudio(_photoStudioMode) as Future<void>);
    _setCamera(_photoStudioMode ? _studioCamera : 'home');
    if (_photoStudioMode) {
      _poseForPhoto();
    } else {
      restoreBackgroundChoice(ref);
    }
  }

  void _poseForPhoto() {
    final dynamic avatar = _avatarKey.currentState;
    if (avatar == null) return;
    unawaited(avatar.studioPose(_studioAction, _studioEmotion) as Future<void>);
  }

  void _setCamera(String preset) {
    final state = _avatarKey.currentState;
    if (state == null) return;
    unawaited((state as dynamic).setCameraPreset(preset) as Future<void>);
  }

  void _openAmbientNoiseSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: AmbientNoiseSheet(
          controller: _ambientController,
          onTrackChanged: (id, enabled, volume) =>
              _ambientMixer.setTrack(id, enabled, volume),
          onMasterChanged: (volume) => _ambientMixer.setMasterVolume(volume),
          onTimerChanged: (minutes) => _ambientMixer.setTimerMinutes(minutes),
          onStopAll: () => _ambientMixer.stopAll(),
        ),
      ),
    );
  }

  Future<void> _onPhotoData(String dataUrl) async {
    if (!mounted) return;
    setState(() => _capturingPhoto = false);
    try {
      final clean =
          dataUrl.replaceFirst(RegExp(r'^data:image/[^;]+;base64,'), '');
      final bytes = base64Decode(clean);
      final ts = DateTime.now().millisecondsSinceEpoch;
      final defaultName = 'ai_girlfriend_$ts.png';
      String? targetPath;
      if (_companion.bridge.isSupported) {
        targetPath = await _companion.bridge.saveFile(
          title: '保存 3D 合影照片',
          defaultName: defaultName,
          filter: 'PNG 图片 (*.png)|*.png',
        );
        if (targetPath == null || targetPath.isEmpty) return;
      } else {
        final docs = await getApplicationDocumentsDirectory();
        final dir = Directory(
            '${docs.path}${Platform.pathSeparator}ai_girlfriend_photos');
        if (!await dir.exists()) await dir.create(recursive: true);
        targetPath = '${dir.path}${Platform.pathSeparator}$defaultName';
      }
      await File(targetPath).writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('照片已保存：$targetPath')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('保存照片失败：$e')),
      );
    }
  }

  Future<void> _executeToolCall(
      CompanionToolCall call, Character character) async {
    if (!mounted) return;
    switch (call.name) {
      case 'set_timer' ||
            'add_reminder' ||
            'cancel_reminder' ||
            'add_homework' ||
            'finish_homework':
        final result = await _companion.runReminderTool(call, character.id);
        if (!mounted) return;
        final undo = result.undo;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(result.notice),
            action: undo == null
                ? null
                : SnackBarAction(
                    label: '撤销', onPressed: () => unawaited(undo()))));
      case 'change_background':
        saveBackgroundChoice(ref, call.args['id'] as String);
      case 'switch_mode':
        final target = switch (call.args['mode'] as String) {
          'work' => _HomeMode.work,
          'game' => _HomeMode.game,
          'watch' => _HomeMode.watch,
          'study' => _HomeMode.study,
          _ => _HomeMode.chat,
        };
        if (target == _homeMode) return;
        if (const {_HomeMode.work, _HomeMode.game, _HomeMode.watch}
            .contains(target)) {
          // 看屏幕这件事必须你自己点：听错一句话就开始截屏不行
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              duration: const Duration(seconds: 12),
              content: Text('${switch (target) {
                _HomeMode.work => '工作',
                _HomeMode.game => '游戏',
                _ => '看剧',
              }}陪伴会看你的屏幕'),
              action: SnackBarAction(
                  label: '开始',
                  onPressed: () => unawaited(_selectMode(target)))));
          return;
        }
        await _selectMode(target);
      case 'toggle_white_noise':
        final track = call.args['track'] as String;
        final enabled = call.args['enabled'] as bool;
        if (track == 'all') {
          if (!enabled) {
            _ambientController.stopAllLocal();
            unawaited(_ambientMixer.stopAll());
          } else {
            _ambientController.setTrackLocal('rain', enabled: true, volume: 0.6);
            unawaited(_ambientMixer.setTrack('rain', true, 0.6));
          }
        } else {
          final vol = _ambientController.trackOf(track).volume;
          _ambientController.setTrackLocal(track, enabled: enabled);
          unawaited(_ambientMixer.setTrack(track, enabled, vol));
        }
    }
  }

  String? _celebrationText() {
    if (_celebrationDismissed) return null;
    final profile = UserProfile.load(ref.read(storageServiceProvider));
    final now = DateTime.now();
    if (profile.hasBirthday && profile.daysToBirthday(now) == 0) {
      return '今天是你的生日，生日快乐！';
    }
    final days = profile.daysTogether(now);
    final ann = profile.anniversary;
    if (days != null &&
        days > 0 &&
        (days % 100 == 0 ||
            (ann != null && ann.month == now.month && ann.day == now.day))) {
      return '今天是你们在一起的第 $days 天，纪念日快乐！';
    }
    return null;
  }
  final ScrollController _studyScrollController = ScrollController();

  void _stopStudyReply() {
    if (!mounted) return;
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    _stopAvatarAudio();
  }

  final _studyLink = StudyPanelLink();
  final _studyPanelKey = GlobalKey();

  /// 陪学时她要回话了：边写边念。
  SpeechFeed? _beginStudySpeech() {
    final character = ref.read(currentCharacterProvider);
    if (!mounted || !_studyMode || character == null) return null;
    _reactionId = 'study:${character.id}:${++_replyGeneration}';
    return ref.read(autoPlayVoiceProvider)
        ? _voiceNotifier.beginSpeech(character)
        : null;
  }

  void _setStudyQuiet(bool quiet) {
    _stopStudyReply();
    setState(() => _studyQuiet = quiet);
  }

  void _toggleStudy() {
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    _stopAvatarAudio();
    _cancelHighFive();
    if (_studyMode) unawaited(_companion.settleStudyTalk());
    setState(() {
      _studyMode = !_studyMode;
      if (!_studyMode) _musicOpen = false;
      _studyQuiet = false;
      _interactionState = 'idle';
    });
  }

  Future<void> _studyReply(
      String text, String emotion, bool celebrate, String action) async {
    final character = ref.read(currentCharacterProvider);
    if (!_studyMode || character == null) return;
    final generation = ++_replyGeneration;
    _reactionId = 'study:${character.id}:$generation';
    ref.read(voiceNotifierProvider.notifier).stop();
    // Local sound and gesture start immediately; remote speech can follow later.
    final dynamic avatar = _avatarKey.currentState;
    if (celebrate && avatar != null) {
      try {
        await avatar.celebrateStudyCompletion(_reactionId);
      } catch (error) {
        debugPrint('[Study] Completion effect unavailable: $error');
      }
    } else {
      _triggerAction(action, emotion);
    }
    if (!mounted ||
        !_studyMode ||
        generation != _replyGeneration ||
        ref.read(currentCharacterIdProvider) != character.id) return;
    if (ref.read(autoPlayVoiceProvider)) {
      final settingVoice = ref
              .read(storageServiceProvider)
              .getSetting<String>(AppConstants.ttsVoiceKey) ??
          AppConstants.defaultVoice;
      final rawVoice =
          character.voiceName.isNotEmpty ? character.voiceName : settingVoice;
      final voice =
          const {'冰糖', '茉莉'}.contains(rawVoice) ? rawVoice : settingVoice;
      ref.read(voiceNotifierProvider.notifier).speak(
            _filterBrackets(text),
            characterId: character.id,
            voice: voice,
            voiceDescription: character.voiceDescription,
            character: character,
            emotion: emotion,
          );
    }
  }

  Future<void> _sendAudioToLipSync(Uint8List wavBytes) async {
    final dynamic state = _avatarKey.currentState;
    if (state == null) throw StateError('播放器尚未就绪，请重试');
    await state.playAudio(wavBytes, reactionId: _reactionId);
  }

  /// 流式语音：音频边合成边播，口型同步方式不变。
  Future<void> _sendAudioStream(Stream<List<int>> audio,
      {String format = 'mp3', int sampleRate = 24000}) async {
    final dynamic state = _avatarKey.currentState;
    if (state == null) throw StateError('播放器尚未就绪，请重试');
    await state.playAudioStream(audio,
        reactionId: _reactionId, format: format, sampleRate: sampleRate);
  }

  /// GlobalKey to look up the AvatarDisplay's state (Windows only).
  /// The concrete type differs per-platform (web uses iframe, no controller),
  /// so we keep this dynamic and only deref on Windows.
  final GlobalKey _avatarKey = GlobalKey();

  late final VoiceNotifier _voiceNotifier;

  @override
  void initState() {
    super.initState();
    _companion = ref.read(companionControllerProvider);
    _companion.host = this;
    // dispose() 里不能再用 ref（Riverpod 会抛“Cannot use ref after the widget
    // was disposed”），所以在这里先取好
    _voiceNotifier = ref.read(voiceNotifierProvider.notifier);
    _inputController.addListener(_onDraftChanged);
    _petHoverSub = _companion.bridge.petHover.listen(_onPetHover);
    _petPlacedSub = _companion.bridge.petPlaced.listen(_onPetPlaced);
    _ambientController.addListener(_syncWeatherSound);
    _lifecycle = AppLifecycleListener(onStateChange: (state) {
      _onScreen = state == AppLifecycleState.resumed ||
          state == AppLifecycleState.inactive;
      _syncWeatherSound();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final restored = ref.read(restoredBackupProvider);
      if (restored != null) {
        ref.read(restoredBackupProvider.notifier).state = null;
        final t = restored.time;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('已恢复 ${t.month} 月 ${t.day} 日 '
                '${t.hour}:${t.minute.toString().padLeft(2, '0')} 的备份')));
      }
      final speech = ref.read(speechEngineProvider);
      if (speech is QwenRealtimeTts) {
        final current = ref.read(currentCharacterProvider);
        final all = [
          if (current != null) current,
          ...PresetCharacters.getPresets()
        ];
        // 实时语音的做完了，再把顶替它的那个也做好：换过去时还是同一个声音
        final next = ref.read(qwen4TtsProvider);
        unawaited(
            speech.prepareAll(all).then((_) => next.prepareAll(all)));
      }
      final voiceNotifier = ref.read(voiceNotifierProvider.notifier);
      voiceNotifier.lipSyncSender = _sendAudioToLipSync;
      voiceNotifier.streamSender = _sendAudioStream;
      voiceNotifier.stopPlayback = _stopAvatarAudio;
      voiceNotifier.onNotice = (message) {
        VoiceLog.write('[语音] $message');
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      };
      voiceNotifier.onTtsError = (message) {
        VoiceLog.write('[语音] 出错：$message');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text(message),
                action: SnackBarAction(
                    label: '重试语音',
                    onPressed: () {
                      voiceNotifier.retry();
                    })),
          );
        }
      };
    });
  }

  @override
  void dispose() {
    if (identical(_companion.host, this)) _companion.host = null;
    _activeCancelToken?.cancel();
    _petBubbleTimer?.cancel();
    _attentiveTimer?.cancel();
    _scrollController.dispose();
    _studyScrollController.dispose();
    _searchController.dispose();
    _lifecycle.dispose();
    unawaited(_weatherAmbience.dispose());
    _ambientController.dispose();
    unawaited(_ambientMixer.dispose());
    _inputController.removeListener(_onDraftChanged);
    _inputController.dispose();
    _petHoverSub?.cancel();
    _petPlacedSub?.cancel();
    _petControlsTimer?.cancel();
    _inputFocus.dispose();
    _searchFocus.dispose();
    _liveReply.dispose();
    final voiceNotifier = _voiceNotifier;
    voiceNotifier.stop();
    voiceNotifier.stopPlayback = null;
    voiceNotifier.lipSyncSender = null;
    voiceNotifier.streamSender = null;
    voiceNotifier.onNotice = null;
    voiceNotifier.onTtsError = null;
    super.dispose();
  }

  /// 首次进入/切换角色后跳到最底部对话。
  /// ListView.builder 首帧 maxScrollExtent 可能不准（懒加载 item），需反复跳
  /// 直到 maxScrollExtent 连续两帧不变为止。
  double? _lastJumpExtent;
  void _jumpToBottomIfNeeded() {
    if (!mounted || _studyMode || _didInitialScroll || _scrollRetries > 60) {
      return;
    }
    _scrollRetries++;
    if (!_scrollController.hasClients) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _jumpToBottomIfNeeded());
      return;
    }
    final max = _scrollController.position.maxScrollExtent;
    _scrollController.jumpTo(max);
    if (max == _lastJumpExtent || _scrollRetries > 20) {
      // extent 已稳定（或重试够多），完成初始滚动
      _didInitialScroll = true;
    } else {
      _lastJumpExtent = max;
      // 下一帧再跳一次，catch 懒加载导致 extent 增长的情况
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _jumpToBottomIfNeeded());
    }
  }

  void _scrollToBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;

      final position = _scrollController.position;
      final isNearBottom = position.maxScrollExtent - position.pixels < 200;

      if (force || isNearBottom || position.pixels == 0) {
        _scrollController.animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _zoomModel(double delta) async {
    if (!delta.isFinite) return;
    // 按着左 Ctrl 滚轮是在缩放，不是在说话
    if (HardwareKeyboard.instance.isControlPressed) {
      unawaited(_companion.voice.pushCancel());
    }
    final dynamic state = _avatarKey.currentState;
    if (state == null) return;
    try {
      final script = 'window.zoomModelByWheel?.($delta);';
      if (Platform.isWindows) {
        await state.windowsController?.executeScript(script);
      } else {
        await state.mobileController?.runJavaScript(script);
      }
    } catch (error) {
      debugPrint('[HomePage] Model zoom failed: $error');
    }
  }

  Future<void> _stopAvatarAudio() async {
    final dynamic state = _avatarKey.currentState;
    if (state == null) return;
    try {
      await state.stopAudio();
    } catch (error) {
      debugPrint('[HomePage] Stop audio failed: $error');
    }
  }

  Future<bool> _startHighFive() async {
    if (ref.read(isSendingProvider) ||
        ref.read(voiceStatusProvider) != null ||
        ref.read(currentCharacterProvider) == null) {
      return false;
    }
    final dynamic state = _avatarKey.currentState;
    if (state == null) return false;
    try {
      return await state.startHighFive() == true;
    } catch (error) {
      debugPrint('[HomePage] High five unavailable: $error');
      return false;
    }
  }

  Future<void> _cancelHighFive() async {
    final dynamic state = _avatarKey.currentState;
    if (state == null) return;
    try {
      await state.cancelHighFive();
    } catch (error) {
      debugPrint('[HomePage] Cancel high five failed: $error');
    }
  }

  /// 回复边写边变长时，原本就在底部的话跟着滚到底（往上翻看旧消息时不抢滚动条）。
  void _followLiveReply() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (position.maxScrollExtent - position.pixels < 240) {
        _scrollController.jumpTo(position.maxScrollExtent);
      }
    });
  }

  Future<Uint8List?> _pickChatImage() async {
    final path = await _companion.bridge.pickFile(
      title: '选择要发送的图片',
      filter: '图片文件 (*.png;*.jpg;*.jpeg;*.webp)|*.png;*.jpg;*.jpeg;*.webp',
    );
    if (path == null || path.isEmpty) return null;
    try {
      final bytes = await File(path).readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _pasteChatImage() async {
    if (!_companion.bridge.isSupported) return null;
    return _companion.bridge.readClipboardImage();
  }

  void _stopGeneration() {
    _activeCancelToken?.cancel();
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    _stopAvatarAudio();
  }

  Future<String?> _saveChatImage(String id, Uint8List bytes) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final imgDir =
          Directory('${dir.path}${Platform.pathSeparator}chat_images');
      if (!await imgDir.exists()) await imgDir.create(recursive: true);
      final file = File('${imgDir.path}${Platform.pathSeparator}$id.jpg');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (e) {
      debugPrint('[HomePage] Save chat image failed: $e');
      return null;
    }
  }

  /// 重发、重说时把当时随消息发的图片再读出来。
  Future<Uint8List?> _loadChatImage(Message message) async {
    final path = message.imagePath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    return await file.exists() ? file.readAsBytes() : null;
  }

  /// 把没发出去的那句话重新发一次：原来那条撤掉，按现在的时间重新发。
  Future<void> _resendFailed(Message message) async {
    if (!mounted || ref.read(isSendingProvider)) return;
    _failedMessageIds.remove(message.id);
    await ref
        .read(chatNotifierProvider.notifier)
        .deleteMessage(message.characterId, message.id);
    if (!mounted) return;
    ref.read(messageRefreshProvider.notifier).state++;
    await _sendMessage(message.content,
        attachedImage: await _loadChatImage(message));
  }

  /// 她最新的那条回复能不能重说：最后一条是她的，前面有你说的话。
  /// （她主动开口的那句没有对应的问题，不能重说。）
  ({Message reply, Message said})? _regeneratable(List<Message> messages) {
    if (messages.length < 2) return null;
    final reply = messages.last, said = messages[messages.length - 2];
    return reply.isAssistant && said.isUser ? (reply: reply, said: said) : null;
  }

  /// 让她把最新那句换个说法重说。原来那句先撤掉；没成功就放回去。
  Future<void> _regenerate() async {
    if (_studyMode || ref.read(isSendingProvider)) return;
    final target = _regeneratable(ref.read(currentMessagesProvider));
    if (target == null || ref.read(llmApiProvider) == null) return;
    await _sendMessage(target.said.content,
        said: target.said,
        replacing: target.reply,
        attachedImage: await _loadChatImage(target.said));
  }

  /// 打开设置页并直接到某一类。
  void _openSettings([SettingsSection? section]) =>
      unawaited(_openSubpage(SettingsPage(initial: section)));

  /// [said] / [replacing]：重说时用。你那句已经在记录里，不再存一遍；
  /// [replacing] 是要换掉的那条回复。
  Future<void> _sendMessage(String text,
      {Message? said, Message? replacing, Uint8List? attachedImage}) async {
    final character = ref.read(currentCharacterProvider);
    if (character == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择一个角色')),
      );
      return;
    }

    // 未配置 API Key 时给出明确引导，而不是发消息后无响应
    final api = ref.read(llmApiProvider);
    if (api == null) {
      final providerName = ref.read(llmProviderProvider).name;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('尚未填写 $providerName 的密钥，无法生成回复'),
            action: SnackBarAction(
                label: '去填写',
                onPressed: () => _openSettings(SettingsSection.models))),
      );
      return;
    }

    // 语音插话时会同时有两条在等回复：按个数算，先结束的那条不会把状态提前清掉
    _sendsInFlight++;
    ref.read(isSendingProvider.notifier).state = true;
    final cancelToken = CancelToken();
    _activeCancelToken = cancelToken;
    final replyWatch = Stopwatch()..start();
    var loggedFirstWords = false;
    VoiceLog.write('[回复] 发出：${text.length} 个字');

    final generation = ++_replyGeneration;
    final liveToken = ++_liveToken;
    _liveReply.value = '';
    // 这一轮的表情、动作、声音都带同一个编号：声音真正开始播时表情会续上
    _reactionId = '${character.id}:$generation';
    final chat = ref.read(chatNotifierProvider.notifier);
    Message? userMessage;
    Message? answered;
    SpeechFeed? feed;
    Timer? thinkingTimer;
    final ahead = said == null && replacing == null && attachedImage == null
        ? _takeAhead(text, character.id)
        : null;
    if (ahead != null) VoiceLog.write('[回复] 你话音刚落时就开始想了，接着往下说');

    try {
      String? savedImagePath;
      if (said == null && attachedImage != null && attachedImage.isNotEmpty) {
        savedImagePath = await _saveChatImage(
            '${DateTime.now().millisecondsSinceEpoch}_img', attachedImage);
      }
      // 先把你这句话存下来、显示出来，再去准备别的（看屏幕、等回复都要好几秒）
      if (replacing != null) {
        await chat.deleteMessage(character.id, replacing.id);
      }
      userMessage = said ??
          await chat.addUserMessage(character.id, text,
              imagePath: savedImagePath);
      if (!mounted || userMessage == null) return;
      ref.read(messageRefreshProvider.notifier).state++;
      _scrollToBottom(force: true);

      ref.read(voiceNotifierProvider.notifier).stop();
      await _stopAvatarAudio();
      if (!mounted) return;
      // 通知WebView用户发送消息，停止待机动作
      _notifyUserSendMessage();

      // 边写边读：选了流式语音时，对话模型每写出一小段就送去合成，
      // 第一句写完就能出声，不用等整段回复。
      final voiceNotifier = ref.read(voiceNotifierProvider.notifier);
      final streaming =
          ref.read(autoPlayVoiceProvider) && voiceNotifier.streamingAvailable;
      String? earlyAction, earlyEmotion;
      var metaSeen = false;
      var wroteAny = false;
      if (streaming) {
        // 发出消息的同时就把语音合成任务开好（建连接、取音色、开任务），
        // 等她第一句话写出来时可以直接合成，不再排队等这些准备工作
        feed = voiceNotifier.beginSpeech(character);
      }

      // 桌面陪伴：带上“此刻的情况”（时间、屏幕日志、长期记忆），
      // 这句话在指屏幕上的东西时再附一张当前截图。未启用时两者都为空。
      final ChatPreparation preparation;
      if (ahead == null) {
        preparation = await _companion.prepareChat(text, character.id);
      } else {
        preparation = ahead.preparation;
        _companion.noteUserSpoke();
      }
      if (!mounted) return;

      Uint8List? finalImage = attachedImage ?? preparation.image;
      List<Uint8List>? finalImages = attachedImage != null
          ? null
          : (preparation.images.isNotEmpty ? preparation.images : null);
      String? extraContext = preparation.context;
      if (attachedImage != null && !api.supportsVision) {
        final visionApi = ref.read(visionApiProvider);
        if (visionApi != null) {
          final desc = await visionApi.lookCloser(attachedImage, question: text);
          if (desc != null && desc.trim().isNotEmpty) {
            extraContext = [
              if (extraContext != null && extraContext.isNotEmpty) extraContext,
              '=== 我随消息发了一张图片 ===\n你看到了图片内容：$desc\n请自然结合这张图的内容来回答我。',
            ].join('\n\n');
          }
        }
        finalImage = null;
        finalImages = null;
      }
      // 她想得久的时候才先应一声：超过 3.5 秒模型还没写出第一个字，才往语音前面送一段拖长的
      // 轻声缓冲音（避免正常首字稍慢时打断）。只在边写边读时有，且不会连着两句都应。
      final speech = feed;
      final fill = speech != null &&
          _companion.settings.thinkingSound &&
          !_usedThinkingSound &&
          _random.nextDouble() < 0.45;
      _usedThinkingSound = false;
      if (fill) {
        thinkingTimer = Timer(_thinkingSoundDelay, () {
          if (!mounted || generation != _replyGeneration || wroteAny) return;
          _usedThinkingSound = true;
          speech.add(_thinkingSounds[_random.nextInt(_thinkingSounds.length)]);
          VoiceLog.write('[回复] 等得久，先应一声');
        });
      }
      final aiMessage = await chat.requestReply(
        userMessage,
        extraContext: replacing == null
            ? extraContext
            : [
                if (extraContext != null) extraContext,
                '你刚才回的是“${replacing.content}”，我想听你换个说法：'
                    '意思和说法都别重复它，也别提你在重说。',
              ].join('\n\n'),
        imageJpeg: finalImage,
        images: finalImages,
        cancelToken: cancelToken,
        ahead: ahead?.reply,
        tuning: attachedImage == null ? preparation.tuning : null,
        // 她还在生你的气时，不会下一句就笑着回你（你在道歉、哄她除外）
        emotionFilter: (emotion) =>
            _companion.moodEmotion(character.id, emotion, text),
        onMeta: (emotion, action) {
          if (!mounted || generation != _replyGeneration) return;
          // 表情和动作先于第一句话到达，和文字、声音一起出现
          metaSeen = true;
          earlyEmotion = emotion;
          earlyAction = action;
          _triggerAction(action, emotion);
          feed?.emotion = emotion;
        },
        onReplyDelta: (delta) {
          if (!mounted) return;
          if (!loggedFirstWords) {
            loggedFirstWords = true;
            VoiceLog.write('[回复] 语言模型首字 +${replyWatch.elapsedMilliseconds}ms');
          }
          // 文字边写边显示（开没开语音都一样）
          if (liveToken == _liveToken) {
            _liveReply.value += delta;
            _followLiveReply();
          }
          if (generation != _replyGeneration) return;
          wroteAny = true;
          feed?.add(delta);
        },
      );
      VoiceLog.write('[回复] 写完 +${replyWatch.elapsedMilliseconds}ms'
          '${generation == _replyGeneration ? '' : '（已被新的一句顶掉）'}');
      if (feed != null && generation == _replyGeneration) {
        // 流式没走通（退回了整段请求）时，这里把整句补给她念
        if (!wroteAny && aiMessage != null) {
          feed.emotion = aiMessage.emotion;
          feed.add(aiMessage.content);
        }
        feed.finish();
      } else {
        feed?.cancel();
      }
      if (!mounted) return;
      // 边写边显示的那条换成正式的气泡（文字一样，不再做一次出现动画）
      if (liveToken == _liveToken) {
        if (aiMessage != null && _liveReply.value.trim().isNotEmpty) {
          _streamedMessageId = aiMessage.id;
        }
        _liveReply.value = '';
      }
      // 触发消息刷新
      ref.read(messageRefreshProvider.notifier).state++;
      if (aiMessage != null) {
        // 重说不算新的一轮：心情、亲密度已经按你那句话算过了
        if (replacing == null) _companion.afterReply(character);
        if (generation == _replyGeneration) _showPetBubble(aiMessage.content);
        // 重说只是换个说法，已经设好的不再设一遍
        if (replacing == null) answered = aiMessage;
      }

      // TTS + 情绪/动作触发动画
      if (aiMessage != null &&
          generation == _replyGeneration &&
          ref.read(currentCharacterIdProvider) == character.id) {
        // 已经在流式元信息阶段触发过有效动作且表情未变时，不再半途重复加载动作切片（防止播音期掉帧/卡顿）
        final alreadyActed = metaSeen &&
            earlyAction != null &&
            earlyAction != 'talk' &&
            earlyEmotion == aiMessage.emotion;
        if (!alreadyActed &&
            (!metaSeen ||
                earlyAction != aiMessage.action ||
                earlyEmotion != aiMessage.emotion)) {
          _triggerAction(aiMessage.action, aiMessage.emotion);
        }

        final autoPlay = ref.read(autoPlayVoiceProvider);
        if (autoPlay && feed == null) {
          // MiMo TTS 支持的有效语音名（与设置页一致）
          const supportedVoices = {'冰糖', '茉莉'};
          final settingVoice = ref
                  .read(storageServiceProvider)
                  .getSetting<String>(AppConstants.ttsVoiceKey) ??
              AppConstants.defaultVoice;
          final rawVoice = character.voiceName.isNotEmpty
              ? character.voiceName
              : settingVoice;
          // 兜底：历史数据可能存过无效语音名（如 zh-CN-XiaoxiaoNeural），
          // 或自定义角色未设置有效语音时，回退到设置里的语音
          final voice =
              supportedVoices.contains(rawVoice) ? rawVoice : settingVoice;
          final voiceDescription = character.voiceDescription;
          // 过滤掉括号内容后再TTS
          final filteredContent = _filterBrackets(aiMessage.content);
          ref.read(voiceNotifierProvider.notifier).speak(
                filteredContent,
                characterId: character.id,
                voice: voice,
                voiceDescription: voiceDescription,
                character: character,
                emotion: aiMessage.emotion,
              );
        }
      }
    } on CancelledException {
      feed?.cancel();
      if (liveToken == _liveToken) {
        final partial = _liveReply.value.trim();
        _liveReply.value = '';
        if (partial.isNotEmpty) {
          final partialMsg = Message(
            id: '${DateTime.now().millisecondsSinceEpoch}_ai_part',
            characterId: character.id,
            role: 'assistant',
            content: partial,
            timestamp: DateTime.now(),
          );
          await ref.read(storageServiceProvider).addMessage(partialMsg);
        } else if (replacing != null) {
          // 重说还没写出字就停了：把原来那句放回去
          await chat.restoreMessages(character.id, [replacing]);
          _streamedMessageId = replacing.id;
        }
        if (mounted) ref.read(messageRefreshProvider.notifier).state++;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已停止生成'), duration: Duration(seconds: 1)),
        );
      }
    } catch (e) {
      // 回复中途失败：已经开始念的那半句也停下，写了一半的字收掉
      debugPrint('[HomePage] send failed: $e');
      VoiceLog.write('[回复] 失败：$e');
      feed?.cancel();
      if (liveToken == _liveToken) _liveReply.value = '';
      if (mounted) {
        // 这句话没发出去：在气泡下面标出来，可以点“重发”
        final failed = userMessage;
        if (replacing != null) {
          // 重说没成功：把原来那句放回去
          await chat.restoreMessages(character.id, [replacing]);
          if (!mounted) return;
          _streamedMessageId = replacing.id;
          ref.read(messageRefreshProvider.notifier).state++;
        } else if (failed != null) {
          setState(() => _failedMessageIds.add(failed.id));
        }
        // 将底层异常映射为友好提示，避免把原始堆栈/响应体直接展示给用户
        final err = e.toString();
        String tip;
        final account = accountProblemMessages.where(err.contains).firstOrNull;
        if (account != null) {
          tip = account;
        } else if (err.contains('认证') || err.contains('401')) {
          tip = 'API Key 无效或已过期，请在设置中检查';
        } else if (e is ApiRequestException && e.statusCode != null) {
          tip = '模型服务拒绝了本次请求（${e.statusCode}），请在设置中检查模型和账户余额';
        } else if (err.contains('超时') || err.contains('Timeout')) {
          tip = '请求超时，请检查网络后重试';
        } else if (err.contains('客户端') || err.contains('Client')) {
          tip = '网络连接异常，请检查网络后重试';
        } else {
          tip = '发送失败，请稍后重试';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tip)),
        );
      }
    } finally {
      thinkingTimer?.cancel();
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
      _sendsInFlight--;
      if (_sendsInFlight <= 0) {
        _sendsInFlight = 0;
        if (mounted) ref.read(isSendingProvider.notifier).state = false;
      }
    }

    _scrollToBottom(force: true);
    // 等这一轮收了尾再去做：回复还没算完时切换陪伴方式会被挡掉
    if (answered != null) unawaited(_doWhatSheSaid(answered, text, character));
  }

  /// 她答应了的事真的去做；嘴上答应了却没带动作的，再核对一遍。
  Future<void> _doWhatSheSaid(
      Message reply, String userText, Character character) async {
    try {
      final call = CompanionToolParser.parseJsonString(reply.toolJson) ??
          await _companion.recoverTool(userText, reply.content);
      if (call != null) await _executeToolCall(call, character);
    } catch (error) {
      debugPrint('[HomePage] tool failed: $error');
    }
  }

  /// 清除当前角色的聊天记录（带二次确认，仅影响该角色）
  Future<void> _showClearChatConfirmation() async {
    final character = ref.read(currentCharacterProvider);
    if (character == null) return;

    final name = CharacterNames.nameOf(character);
    final confirmed = await confirmAction(context,
        title: '清除聊天记录',
        message: '确定要清除和$name的全部聊天记录吗？其他角色不受影响。\n'
            '清除前会自动备份，可在「设置 - 数据」中恢复。',
        confirmLabel: '清除',
        danger: true);
    if (!confirmed || !mounted) return;

    final chat = ref.read(chatNotifierProvider.notifier);
    final removed = ref.read(currentMessagesProvider).toList();
    await backupNow(ProviderScope.containerOf(context, listen: false),
        BackupReason.beforeClear);
    await chat.clearChat(character.id);
    _failedMessageIds.clear();
    if (!mounted) return;
    _closeSearch();
    ref.read(messageRefreshProvider.notifier).state++;
    _showUndo(
        '已清除和$name的聊天记录', () => chat.restoreMessages(character.id, removed));
  }

  /// 删除类操作之后的提示，带“撤销”。
  void _showUndo(String message, Future<void> Function() undo) {
    final messenger = ScaffoldMessenger.of(context)..clearSnackBars();
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text(message),
      action: SnackBarAction(
          label: '撤销',
          onPressed: () async {
            await undo();
            if (mounted) ref.read(messageRefreshProvider.notifier).state++;
          }),
    ));
  }

  // ---- 在聊天里查找 ----

  void _openSearch() {
    if (_studyMode || ref.read(currentCharacterProvider) == null) return;
    setState(() {
      _searching = true;
      _chatCollapsed = false;
    });
    _searchFocus.requestFocus();
  }

  void _closeSearch() {
    if (!_searching) return;
    setState(() {
      _searching = false;
      _searchHitId = null;
      _searchController.clear();
    });
    _inputFocus.requestFocus();
  }

  void _onSearchChanged(String query) {
    final messages = ref.read(currentMessagesProvider);
    final hits = searchMessages(messages, query);
    _goToHit(hits.isEmpty ? null : messages[hits.first].id);
  }

  /// 往更早（[step] = 1）或更近（-1）的一条命中跳。
  void _moveHit(int step) {
    final messages = ref.read(currentMessagesProvider);
    final hits = searchMessages(messages, _searchController.text);
    if (hits.isEmpty) return;
    final at = hits.indexWhere((i) => messages[i].id == _searchHitId);
    _goToHit(messages[hits[(at + step).clamp(0, hits.length - 1)]].id);
  }

  void _goToHit(String? id) {
    setState(() => _searchHitId = id);
    if (id != null) unawaited(_revealHit(id));
  }

  /// 滚到某条消息。列表是边滚边造的、每条高度不一样，没法直接算出位置：
  /// 看这一屏造了哪几条，离目标还差几条就按平均高度跳过去，跳几次就到了。
  Future<void> _revealHit(String id) async {
    for (var attempt = 0; attempt < 24; attempt++) {
      _builtFirst = 1 << 30;
      _builtLast = -1;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _searchHitId != id || !_scrollController.hasClients) {
        return;
      }
      final hit = _searchHitKey.currentContext;
      if (hit != null && hit.mounted) {
        await Scrollable.ensureVisible(hit,
            alignment: .4,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic);
        return;
      }
      final messages = ref.read(currentMessagesProvider);
      final target = messages.indexWhere((m) => m.id == id);
      if (target < 0) return;
      final position = _scrollController.position;
      double next;
      if (_builtLast < _builtFirst) {
        // 这一帧列表没有重造（没动过）：按比例估一个位置
        next = position.maxScrollExtent * target / messages.length;
        if ((next - position.pixels).abs() < 1) next += attempt.isEven ? 8 : -8;
      } else {
        final average = ((position.viewportDimension + 500) /
                (_builtLast - _builtFirst + 1))
            .clamp(40.0, 400.0);
        final gap = target < _builtFirst
            ? target - _builtFirst - 1
            : target - _builtLast + 1;
        next = position.pixels + gap * average;
      }
      position.jumpTo(
          next.clamp(position.minScrollExtent, position.maxScrollExtent));
      // 一帧里可能什么都没变，主动要一帧，免得一直等
      setState(() {});
    }
  }

  /// 让她停下：声音、口型都停，正在写的回复照常写完但不再念。
  void _stopSpeaking() {
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    unawaited(_stopAvatarAudio());
  }

  /// Esc：先关查找，再让她停下。
  void _onEscape() {
    if (_searching) {
      _closeSearch();
    } else if (ref.read(voiceStatusProvider) != null) {
      _stopSpeaking();
    } else if (_fullscreen) {
      unawaited(_setFullscreen(false));
    }
  }

  bool _fullscreen = false;
  Future<void> _setFullscreen(bool value) async {
    final actual = await _companion.bridge.setFullscreen(value);
    if (mounted && actual != _fullscreen) {
      setState(() => _fullscreen = actual);
    }
  }

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): () =>
            unawaited(_regenerate()),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            unawaited(_openSubpage(const CharacterListPage())),
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            _openSettings,
        const SingleActivator(LogicalKeyboardKey.keyM, control: true): () {
          if (_companion.started) _companion.toggleMic();
        },
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true): () =>
            setState(() => _chatCollapsed = !_chatCollapsed),
        const SingleActivator(LogicalKeyboardKey.f11): () =>
            unawaited(_setFullscreen(!_fullscreen)),
        const SingleActivator(LogicalKeyboardKey.escape): _onEscape,
      };

  void _notifyUserSendMessage() {
    final dynamic state = _avatarKey.currentState;
    final dynamic ctrl =
        Platform.isWindows ? state?.windowsController : state?.mobileController;
    if (ctrl == null) return;
    if (Platform.isWindows) {
      ctrl.executeScript('onUserSendMessage()');
    } else {
      ctrl.runJavaScript('onUserSendMessage()');
    }
  }

  /// 状态条上只放得下一行：边说边出的文字只显示最后 18 个字。
  static String _tailOf(String text) =>
      text.length <= 18 ? text : '…${text.substring(text.length - 18)}';

  // 过滤掉括号内容，用于TTS
  String _filterBrackets(String text) {
    return text.replaceAll(RegExp(r'[（(][^）)]*[）)]'), '').trim();
  }

  void _triggerAction(String? action, String? emotion) {
    final dynamic state = _avatarKey.currentState;
    final dynamic ctrl =
        Platform.isWindows ? state?.windowsController : state?.mobileController;
    if (ctrl == null) return;

    final a = (action ?? 'talk').trim().toLowerCase();
    final e = (emotion ?? 'neutral').trim().toLowerCase();
    // 修正常见拼写错误
    final normalizedA = (a == 'netural' || a == 'natrual') ? 'talk' : a;
    final normalizedE = (e == 'netural' || e == 'natrual') ? 'neutral' : e;

    // 按动作名触发身体动画；未命中（talk/未知）时 webview 内部保持待机+口型
    final js = 'triggerAction(${jsonEncode(normalizedA)},'
        '${jsonEncode(normalizedE)},${jsonEncode(_reactionId)})';
    if (Platform.isWindows) {
      ctrl.executeScript(js);
    } else {
      ctrl.runJavaScript(js);
    }
  }

  /// 聊天记录里的一条消息。她的长回复按句子拆成几条气泡（只是显示上拆，
  /// 存的、发给模型的还是完整的一条）；你没发出去的话下面带“未送达 · 重发”。
  Widget _buildMessage(Character? character, Message message) {
    Future<void> delete() async {
      if (character == null) return;
      final failed = _failedMessageIds.remove(message.id);
      final chat = ref.read(chatNotifierProvider.notifier);
      await chat.deleteMessage(character.id, message.id);
      if (!mounted) return;
      ref.read(messageRefreshProvider.notifier).state++;
      _showUndo('已删除一条消息', () async {
        if (failed) _failedMessageIds.add(message.id);
        await chat.restoreMessages(character.id, [message]);
      });
    }

    final highlight = _searching ? _searchController.text : null;
    final onRegenerate = !_studyMode &&
            !ref.read(isSendingProvider) &&
            _regeneratable(ref.read(currentMessagesProvider))?.reply.id ==
                message.id
        ? () => unawaited(_regenerate())
        : null;

    if (message.role == 'user') {
      final failed = _failedMessageIds.contains(message.id);
      return Column(
          key: ValueKey(message.id),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ChatBubble(
                message: message.content,
                type: MessageType.user,
                timestamp: message.timestamp,
                imagePath: message.imagePath,
                highlight: highlight,
                onCopy: () {},
                onDelete: delete),
            if (failed)
              _FailedNote(
                  onRetry: ref.read(isSendingProvider)
                      ? null
                      : () => unawaited(_resendFailed(message))),
          ]);
    }

    final replayVoice = character == null
        ? null
        : () => _speakLine(character, message.content, emotion: message.emotion);
    final parts = splitReplyBubbles(message.content);
    // 刚刚边写边显示过的回复：文字已经在屏幕上了，换成正式气泡时不再动一次
    final animateIn = message.id != _streamedMessageId;
    if (parts.length <= 1) {
      return ChatBubble(
          key: ValueKey(message.id),
          message: message.content,
          type: MessageType.ai,
          timestamp: message.timestamp,
          animateIn: animateIn,
          highlight: highlight,
          onReplayVoice: replayVoice,
          onRegenerate: onRegenerate,
          onCopy: () {},
          onDelete: delete);
    }
    return Column(
        key: ValueKey(message.id),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < parts.length; i++)
            ChatBubble(
                key: ValueKey('${message.id}:$i'),
                message: parts[i],
                type: MessageType.ai,
                timestamp: message.timestamp,
                showTime: i == parts.length - 1,
                animateIn: animateIn,
                copyText: message.content,
                highlight: highlight,
                onReplayVoice: replayVoice,
                onRegenerate: onRegenerate,
                onCopy: () {},
                onDelete: delete),
        ]);
  }

  /// 她正在写的这条回复：写到哪显示到哪，句子多了就一条一条地冒出来。
  Widget _buildLiveReply(String live) {
    final parts = splitReplyBubbles(live);
    final now = DateTime.now();
    return Column(
        key: const ValueKey('live-reply'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < parts.length; i++)
            ChatBubble(
                key: ValueKey('live:$i'),
                message: parts[i],
                type: MessageType.ai,
                timestamp: now,
                showTime: false),
          const SizedBox(height: 6),
        ]);
  }

  /// 桌宠小窗：整个窗口就是她，顶部一条可拖动的栏，底部是气泡和输入框。
  void _onPetHover(bool inside) {
    _petControlsTimer?.cancel();
    if (inside) {
      if (!_petControls) setState(() => _petControls = true);
      return;
    }
    // 移开以后过一会儿才收：从她身上移到输入框的路上不会闪掉
    _petControlsTimer =
        Timer(Duration(milliseconds: _petPanel ? 6000 : 900), () {
      if (!mounted || !_petControls) return;
      if (_inputController.text.isNotEmpty) return _onPetHover(false);
      setState(() {
        _petControls = false;
        _petPanel = false;
      });
    });
  }

  /// 告诉系统小窗里哪些地方能点：她身上，和露出来的按钮、输入框。
  void _sendHitRegions(List<Rect> regions) {
    if (listEquals(regions, _sentRegions)) return;
    _sentRegions = regions;
    unawaited(_companion.bridge.setHitRegions(regions));
  }

  void _onPetPlaced(EdgeInsets hidden) {
    if (mounted && hidden != _petHidden) setState(() => _petHidden = hidden);
  }

  void _dragPet(String phase) {
    if (phase == 'start') {
      final dynamic avatar = _avatarKey.currentState;
      if (avatar != null) unawaited(avatar.cancelTouch() as Future<void>);
    }
    unawaited(_companion.bridge.petDrag(phase));
  }

  Widget _buildPetWindow({
    required Widget avatar,
    required Character? character,
    required bool isSending,
    required String? status,
    required VoiceInputState voiceState,
    required bool seeThrough,
    required Widget? study,
  }) {
    final recording = voiceState == VoiceInputState.recording;
    // 你正在说话、正在识别时显示这边的状态；其余时候优先显示她的话
    // （原来开着开放麦时，气泡里一直是“开放麦已打开”，看不到她说了什么）
    final userSpeaking =
        recording || voiceState == VoiceInputState.transcribing;
    String? saying(String live) {
      final words = live.trim().isNotEmpty ? live.trim() : _petBubble;
      return userSpeaking ? status : words ?? status;
    }

    final clock = ValueListenableBuilder<String?>(
        valueListenable: _studyLink.clock,
        builder: (context, left, _) => left == null
            ? const SizedBox.shrink()
            : PetBubble(text: left, icon: Icons.timer_outlined));
    final chat = ChatInput(
        controller: _inputController,
        onSend: _sendMessage,
        isLoading: isSending);
    // 陪学的面板在小窗里不显示，但计时照走、到点照样开口
    final studying = study == null
        ? const SizedBox.shrink()
        : Offstage(child: TickerMode(enabled: false, child: study));
    if (seeThrough) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        // 输入法、键盘不会来挤这扇小窗
        resizeToAvoidBottomInset: false,
        body: Stack(children: [
          Positioned.fill(child: studying),
          Positioned.fill(
            child: PetWindow(
              layout: _companion.petLayout,
              hidden: _petHidden,
              petBox: _petBox,
              controls: _petControls,
              avatar: avatar,
              bubble: ValueListenableBuilder<String>(
                  valueListenable: _liveReply,
                  builder: (context, live, _) {
                    final text = saying(live);
                    return text == null
                        ? const SizedBox.shrink()
                        : PetBubble(text: text);
                  }),
              clock: study == null ? null : clock,
              chat: chat,
              recording: recording,
              sizeCm: _companion.settings.petSizeCm,
              onRegions: _sendHitRegions,
              onDrag: _dragPet,
              onMenu: () => unawaited(_companion.bridge.showMenu()),
              onResize: ({double? cm, double factor = 1}) =>
                  unawaited(_companion.resizePet(cm: cm, factor: factor)),
              onBig: () => _companion.updateSettings(
                  _companion.settings.copyWith(petMode: false)),
              onHide: _companion.toggleWindow,
              onPanel: (open) => _petPanel = open,
              onMic: character == null ? null : _companion.toggleMic,
            ),
          ),
        ]),
      );
    }
    _sendHitRegions(const []);
    return Scaffold(
      backgroundColor: AppTheme.bgLight,
      body: Stack(children: [
        Positioned.fill(child: studying),
        Positioned.fill(child: avatar),
        Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // 按住顶栏拖动整个小窗，右键出菜单
              onPanStart: (_) => _dragPet('start'),
              onPanUpdate: (_) => _dragPet('move'),
              onPanEnd: (_) => _dragPet('end'),
              onPanCancel: () => _dragPet('end'),
              onSecondaryTapUp: (_) => unawaited(_companion.bridge.showMenu()),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: GlassSurface(
                  radius: 20,
                  color: Glass.bar,
                  shadow: false,
                  padding: const EdgeInsets.only(left: 10, right: 2),
                  child: SizedBox(
                    height: 38,
                    child: Row(children: [
                      Icon(Icons.drag_indicator_rounded,
                          size: 16, color: AppTheme.textSecondary),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(
                              character == null
                                  ? '选择角色'
                                  : CharacterNames.nameOf(character),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600))),
                      _PetButton(
                          icon: recording
                              ? Icons.stop_circle_outlined
                              : Icons.mic_none_rounded,
                          color: recording ? AppTheme.angry : null,
                          tooltip: recording ? '结束并发送' : '语音输入',
                          onTap:
                              character == null ? null : _companion.toggleMic),
                      _PetButton(
                          icon: Icons.open_in_full_rounded,
                          tooltip: '回到大窗口',
                          onTap: () => _companion.updateSettings(
                              _companion.settings.copyWith(petMode: false))),
                      _PetButton(
                          icon: Icons.visibility_off_outlined,
                          tooltip: '隐藏（点击托盘图标恢复）',
                          onTap: _companion.toggleWindow),
                    ]),
                  ),
                ),
              ),
            )),
        Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (study != null)
                Padding(
                    padding: const EdgeInsets.only(bottom: 8), child: clock),
              ValueListenableBuilder<String>(
                  valueListenable: _liveReply,
                  builder: (context, live, _) {
                    final bubble = saying(live);
                    if (bubble == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassSurface(
                          radius: 18,
                          shadow: false,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 10),
                          child: SizedBox(
                              width: double.infinity,
                              child: Text(bubble,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 13,
                                      height: 1.5,
                                      color: AppTheme.textPrimary)))),
                    );
                  }),
              GlassSurface(radius: 24, shadow: false, child: chat),
            ])),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(currentCharacterIdProvider, (previous, next) {
      if (previous == next) return;
      ++_replyGeneration;
      // 上一个角色还没写完的回复不显示在新角色这边
      ++_liveToken;
      _liveReply.value = '';
      _reactionId = null;
      // 陪学不跟着换人停：计时、目标都留着，换她接着陪
      if (next == null) {
        _studyMode = false;
        _musicOpen = false;
        _studyQuiet = false;
      }
      _triggerAction('talk', 'neutral');
      ref.read(voiceNotifierProvider.notifier).stop();
      _stopAvatarAudio();
    });
    final character = ref.watch(currentCharacterProvider);
    final messages = ref.watch(currentMessagesProvider);
    final isSending = ref.watch(isSendingProvider);
    final voiceStatus = ref.watch(voiceStatusProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final background = ref.watch(currentBackgroundProvider);
    // 夜空、黄昏这类偏暗的背景上，玻璃要更实一些，上面的深色文字才清楚
    final barColor = background.dark ? Glass.barOnDark : Glass.bar;
    final panelColor = background.dark ? Glass.panelOnDark : Glass.panel;
    final backgroundMotion = ref.watch(backgroundMotionProvider);
    final companion = ref.watch(companionControllerProvider);
    final petMode = companion.started && companion.settings.petMode;
    final voiceState = companion.voice.state;
    if (petMode && !_wasPetMode) {
      // 切进小窗时回到主页，免得把设置页挤在小窗口里
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
      });
    }
    _wasPetMode = petMode;

    // 进入应用/切换角色后，首帧直接跳到对话最底部
    if (character?.id != _lastCharacterId) {
      _lastCharacterId = character?.id;
      _interactionState = 'idle';
      _didInitialScroll = false;
      _scrollRetries = 0;
      _lastJumpExtent = null;
      // 换了人，声音也换了：先把连接建好，第一句才不会多等一次握手
      if (character != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _warmReply();
        });
      }
    }
    if (!_studyMode && !_didInitialScroll && messages.isNotEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _jumpToBottomIfNeeded());
    }

    ref.watch(currentRoomProvider);
    ref.watch(roomWeatherProvider);
    ref.watch(roomLightProvider);
    _syncWeatherSound();

    final Widget? mic = companion.started && character != null
        ? MicButton(
            state: voiceState,
            talkKey: companion.settings.pushToTalkKey == 0
                ? ''
                : companion.talkKeyName,
            onPressed: () => unawaited(_companion.toggleMic()))
        : null;

    final celebrationText = _celebrationText();
    if (celebrationText != null && !_celebratedOnce && character != null) {
      _celebratedOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final avatar = _avatarKey.currentState;
        if (avatar != null) {
          unawaited((avatar as dynamic).celebrateBackground() as Future<void>);
        }
      });
    }

    final activeScroll =
        _studyMode ? _studyScrollController : _scrollController;
    final studyPanel = !_studyMode || character == null
        ? null
        : StudyPanel(
            // 换角色、切成小窗时还是同一个面板，计时不断
            key: _studyPanelKey,
            scrollController: _studyScrollController,
            onClose: _toggleStudy,
            onQuietChanged: _setStudyQuiet,
            onMessageStart: _stopStudyReply,
            onReply: _studyReply,
            link: _studyLink,
            onSpeechBegin: _beginStudySpeech,
            onReplyMeta: _triggerAction,
            background: (id, query) =>
                _companion.studyBackground(id, query: query),
            onTalked: _companion.studyTalked,
            onCleared: _companion.forgetStudyTalk,
            onOpenMusic: () => setState(() {
              if (_musicOpen && _musicMinimized) {
                _musicMinimized = false;
              } else {
                _musicOpen = !_musicOpen;
                _musicMinimized = false;
              }
            }),
            musicOpen: _musicOpen,
            mic: mic,
          );
    final panel = studyPanel ??
        GlassSurface(
            radius: 26,
            color: panelColor,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 10, 10),
                child: Row(children: [
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text('聊天记录',
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 4),
                        Text(
                            '与${character == null ? '她' : CharacterNames.nameOf(character)}的对话',
                            style: Theme.of(context).textTheme.bodySmall),
                      ])),
                  GlassIconButton(
                      onPressed: messages.isEmpty
                          ? null
                          : _searching
                              ? _closeSearch
                              : _openSearch,
                      tooltip: '查找聊天记录（Ctrl + F）',
                      active: _searching,
                      size: 36,
                      icon: Icons.search_rounded),
                  _ChatMenu(
                      canRegenerate:
                          !isSending && _regeneratable(messages) != null,
                      canClear: messages.isNotEmpty,
                      onRegenerate: () => unawaited(_regenerate()),
                      onShortcuts: () => showDialog<void>(
                          context: context,
                          builder: (_) => const _ShortcutsDialog()),
                      onClear: _showClearChatConfirmation),
                  GlassIconButton(
                      onPressed: () => setState(() => _chatCollapsed = true),
                      tooltip: '收起聊天',
                      size: 36,
                      icon: Icons.keyboard_arrow_down_rounded),
                ]),
              ),
              if (celebrationText != null)
                _CelebrationBanner(
                    text: celebrationText,
                    onClose: () =>
                        setState(() => _celebrationDismissed = true)),
              Divider(color: Glass.hairline, height: 1),
              if (_searching)
                Builder(builder: (context) {
                  final hits = searchMessages(messages, _searchController.text);
                  final at =
                      hits.indexWhere((i) => messages[i].id == _searchHitId);
                  return ChatSearchBar(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      total: hits.length,
                      current: max(0, at),
                      onChanged: _onSearchChanged,
                      onOlder: () => _moveHit(1),
                      onNewer: () => _moveHit(-1),
                      onClose: _closeSearch);
                }),
              Expanded(
                  child: messages.isEmpty && !isSending
                      ? Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 30),
                          // 面板很矮时（小屏、半屏）可以滚动，不溢出
                          child: Center(
                              child: SingleChildScrollView(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 24),
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.forum_outlined,
                                            size: 38,
                                            color: colorScheme.primary
                                                .withOpacity(.5)),
                                        const SizedBox(height: 18),
                                        Text(
                                            character == null
                                                ? '选择角色'
                                                : '开始对话',
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleMedium),
                                        const SizedBox(height: 8),
                                        Text(
                                            character == null
                                                ? '点击右上角打开角色列表。'
                                                : '输入文字，或使用语音输入。',
                                            textAlign: TextAlign.center,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(height: 1.8)),
                                      ]))))
                      : Scrollbar(
                          controller: _scrollController,
                          thumbVisibility: true,
                          child: ListView.builder(
                            key: PageStorageKey('chat:${character?.id}'),
                            controller: _scrollController,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 18),
                            itemCount:
                                messages.length + (isSending ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index == messages.length) {
                                // 还没出字时是“正在输入”的三个点，出字以后边写边显示
                                return ValueListenableBuilder<String>(
                                    valueListenable: _liveReply,
                                    builder: (context, live, _) => live
                                            .trim()
                                            .isEmpty
                                        ? _TypingIndicator(character: character)
                                        : _buildLiveReply(live));
                              }
                              _builtFirst = min(_builtFirst, index);
                              _builtLast = max(_builtLast, index);
                              Widget bubble =
                                  _buildMessage(character, messages[index]);
                              if (messages[index].id == _searchHitId) {
                                bubble = KeyedSubtree(
                                    key: _searchHitKey, child: bubble);
                              }
                              // 隔天的地方插一行日期
                              if (!HomePage.startsNewDay(
                                  messages, index)) {
                                return bubble;
                              }
                              return Column(
                                  key: ValueKey(
                                      'day:${messages[index].id}'),
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _DayDivider(HomePage.dayLabel(
                                        messages[index].timestamp,
                                        DateTime.now())),
                                    bubble,
                                  ]);
                            },
                          ))),
              ChatInput(
                  controller: _inputController,
                  focusNode: _inputFocus,
                  onStopSpeaking:
                      voiceStatus == speakingStatus ? _stopSpeaking : null,
                  onSend: _sendMessage,
                  onSendWithImage: (t, img) =>
                      _sendMessage(t, attachedImage: img),
                  onPickImage: _companion.bridge.isSupported
                      ? _pickChatImage
                      : null,
                  onPasteImage: _companion.bridge.isSupported
                      ? _pasteChatImage
                      : null,
                  onStop: _stopGeneration,
                  mic: mic,
                  isLoading: isSending),
            ]),
          );

    // 大窗口和桌宠小窗共用同一个形象组件（同一个 GlobalKey），切换时不会重新加载模型
    final screenSize = MediaQuery.sizeOf(context);
    final wideScreen = screenSize.width >= 900;
    final sidebarWidth = min(420.0, screenSize.width * .35).clamp(360.0, 420.0);
    final chatOpen = !_photoStudioMode && (_studyMode || !_chatCollapsed);
    // 她这阵子的心情（脸上的底色、待机小动作）：按 0.05 取整，心情慢慢回落时不用每次都通知页面
    final feeling = character == null ? null : companion.moodOf(character.id);
    final seeThrough = petMode && companion.seeThrough;
    if (!petMode) _sendHitRegions(const []);
    final avatar = AvatarDisplay(
      key: _avatarKey,
      petView: seeThrough,
      onPetBox: (box) {
        if (box != _petBox) setState(() => _petBox = box);
      },
      stageInset: !petMode && wideScreen && chatOpen ? sidebarWidth + 16 : 0,
      // 子页盖住以后看不见她了，暂停 WebView 的动画
      windowHidden: _covered || (companion.started && companion.windowHidden),
      windowCovered: companion.started && companion.windowCovered,
      lowPower: companion.yieldToGame,
      // 你正在对她说话时她侧耳听；你在打字时她看着你
      listening: voiceState == VoiceInputState.recording,
      attentive: _attentive && !_studyMode,
      moodValence: feeling == null ? 0 : (feeling.valence * 20).round() / 20,
      moodTone: feeling?.tone ?? '',
      // 摸头、戳脸：页面上已经有了表情和小动作，这里让她再回一句话
      // 点桌上的东西：她已经去做了，做的时候顺口说一句
      onTouch: (kind, count, deed) =>
          unawaited(_companion.reactToTouch(kind, count, deed: deed)),
      // 她在自己房间里的样子：身边有什么、手上在做什么，说话时要对得上
      onRoomState: _companion.reportRoom,
      onPhotoData: _onPhotoData,
      characterName: character?.name ?? '选择角色',
      modelPath: character?.avatarModelPath,
      currentEmotion: Emotion.neutral,
      backgroundId: ref.watch(flatBackgroundIdProvider),
      backgroundMotion: backgroundMotion.name,
      roomId: ref.watch(currentRoomProvider)?.id,
      roomLight: ref.watch(roomLightProvider).name,
      roomWeather: ref.watch(roomWeatherProvider).name,
      roomFestival: ref.watch(roomFestivalProvider)?.name ?? '',
      studyQuiet: _studyQuiet,
      speechVolume: _studyMode
          ? CompanionController.quietVolume
          : companion.started
              ? companion.speechVolume
              : 1,
      onAudioStarted: () {
        VoiceLog.write('[语音] 开始出声');
        ref.read(voiceStatusProvider.notifier).state = speakingStatus;
      },
      onInteractionState: (state) {
        if (mounted &&
            ref.read(currentCharacterIdProvider) == character?.id &&
            state != _interactionState) {
          setState(() => _interactionState = state);
        }
      },
    );
    final voiceHint = switch (voiceState) {
      VoiceInputState.recording => companion.voice.partialText.isEmpty
          ? '正在聆听…'
          : '正在聆听：${_tailOf(companion.voice.partialText)}',
      VoiceInputState.transcribing => '正在识别…',
      VoiceInputState.listening => companion.voice.recentOverheard != null
          ? '未叫到${character == null ? '她' : CharacterNames.nameOf(character)}的名字，已忽略'
          : companion.mode == CompanionMode.game &&
                  companion.settings.gameNeedsName
              ? '开放麦已打开 · 说话时请带上${character == null ? '她' : CharacterNames.nameOf(character)}的名字'
              : '开放麦已打开 · 可直接说话',
      VoiceInputState.off => null,
    };

    if (petMode) {
      return _buildPetWindow(
        avatar: avatar,
        character: character,
        isSending: isSending,
        status: voiceStatus ?? voiceHint,
        voiceState: voiceState,
        seeThrough: seeThrough,
        study: studyPanel,
      );
    }

    final padding = MediaQuery.paddingOf(context);
    final watching = companion.watchingScreen;
    final lastLine = messages.lastWhere((m) => m.role == 'assistant',
        orElse: () => Message(
            id: '',
            characterId: '',
            role: 'assistant',
            content: '',
            timestamp: DateTime.fromMillisecondsSinceEpoch(0)));
    final segments = <GlassSegment<_HomeMode>>[
      const GlassSegment(
          value: _HomeMode.chat,
          label: '聊天',
          icon: Icons.chat_bubble_outline_rounded,
          tooltip: '聊天：不读取屏幕'),
      if (companion.started) ...[
        const GlassSegment(
            value: _HomeMode.work,
            label: '工作陪伴',
            icon: Icons.laptop_mac_rounded,
            tooltip: '工作陪伴：读取屏幕内容，减少主动发言'),
        GlassSegment(
            value: _HomeMode.game,
            label: '游戏陪伴',
            icon: Icons.sports_esports_outlined,
            tooltip: companion.settings.hideInFullscreen
                ? '游戏陪伴：读取游戏画面，窗口隐藏，仅保留语音'
                : '游戏陪伴：读取游戏画面，窗口保留'),
        const GlassSegment(
            value: _HomeMode.watch,
            label: '看剧',
            icon: Icons.movie_outlined,
            tooltip: '看剧陪伴：读取播放画面，交流剧情'),
      ],
      if (character != null)
        const GlassSegment(
            value: _HomeMode.study,
            label: '陪学',
            icon: Icons.menu_book_rounded,
            tooltip: '陪学：番茄钟和专注音乐'),
    ];
    final modeSwitch = GlassSegmented<_HomeMode>(
      segments: segments,
      selected: _homeMode,
      compact: screenSize.width < 480,
      accent: watching ? AppTheme.accentRose : null,
      onSelected: (mode) => unawaited(_selectMode(mode)),
    );
    final scrollableModeSwitch = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: modeSwitch,
    );
    final topBar = GlassSurface(
      radius: 28,
      color: barColor,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(children: [
        if (character == null)
          Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                  color: Color(0x24E8627F), shape: BoxShape.circle),
              child: Icon(Icons.favorite_rounded,
                  size: 17, color: AppTheme.accentPink))
        else
          CharacterPortrait.of(character, size: 38),
        const SizedBox(width: 10),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
              Text(
                  character == null
                      ? '未选择角色'
                      : CharacterNames.nameOf(character),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary)),
              Text(
                  _studyMode
                      ? '专注陪学'
                      : watching
                          ? '${companion.mode.label}中'
                          : companion.started && companion.settings.paused
                              ? '陪伴已暂停'
                              : '在线',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11.5,
                      height: 1.3,
                      color: AppTheme.textSecondary)),
            ])),
        if (wideScreen) ...[
          Expanded(
              flex: 2,
              child: Align(
                  alignment: Alignment.centerRight,
                  child: scrollableModeSwitch)),
          const SizedBox(width: 6),
        ],
        if (character != null && wideScreen) ...[
          ListenableBuilder(
            listenable: _ambientController,
            builder: (context, _) => GlassIconButton(
              size: 36,
              tooltip: '环境白噪音',
              icon: Icons.waves_rounded,
              active: _ambientController.anyPlaying,
              onPressed: _openAmbientNoiseSheet,
            ),
          ),
          GlassIconButton(
            size: 36,
            tooltip: '3D 拍照棚',
            icon: Icons.photo_camera_outlined,
            active: _photoStudioMode,
            onPressed: _togglePhotoStudio,
          ),
        ],
        // 屋里才有天气声；和设置里的「天气声」是同一个开关
        if (companion.bridge.isSupported &&
            ref.watch(currentRoomProvider) != null)
          WeatherSoundButton(
              enabled: companion.settings.weatherSound,
              volume: companion.settings.weatherVolume,
              onToggle: () => unawaited(_toggleWeatherSound()),
              onVolume: _setWeatherVolume),
        GlassIconButton(
            tooltip: '切换角色（Ctrl + K）',
            icon: Icons.people_outline_rounded,
            size: 36,
            onPressed: () =>
                unawaited(_openSubpage(const CharacterListPage()))),
        GlassIconButton(
            tooltip: '设置（Ctrl + 逗号）',
            icon: Icons.tune_rounded,
            size: 36,
            onPressed: _openSettings),
        if (companion.bridge.isSupported)
          GlassIconButton(
              tooltip: _fullscreen ? '退出全屏（F11 或 Esc）' : '全屏（F11）',
              icon: _fullscreen
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              size: 36,
              onPressed: () => unawaited(_setFullscreen(!_fullscreen))),
      ]),
    );

    return CallbackShortcuts(
      bindings: _shortcuts,
      child: Scaffold(
        backgroundColor: AppTheme.bgLight,
        body: LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final top = padding.top + 12;
          const barHeight = 54.0;
          final modeRowHeight = wide ? 0.0 : 52.0;
          final panelTop = top + barHeight + 12 + modeRowHeight;
          final bottom = padding.bottom + 16;
          final panelHeight = wide
              ? constraints.maxHeight - panelTop - bottom
              : constraints.maxHeight * .5;
          // 舞台上没被面板盖住的那一块
          final stageRight = wide && chatOpen ? sidebarWidth + 32 : 16.0;
          final stageBottom = wide
              ? bottom
              : chatOpen
                  ? panelHeight + bottom + 12
                  : bottom + 132;
          return Stack(children: [
            // 形象和场景铺满整个窗口，其余都是浮在上面的玻璃层
            Positioned.fill(
                child: ChatWheelRegion(
                    controller: activeScroll,
                    onModelZoom: _zoomModel,
                    child: avatar)),
            Positioned(left: 16, right: 16, top: top, child: topBar),
            if (!wide)
              Positioned(
                  left: 16,
                  right: 16,
                  top: top + barHeight + 10,
                  child: Center(
                      child: GlassSurface(
                          radius: 22,
                          color: barColor,
                                        shadow: false,
                          child: scrollableModeSwitch))),
            Positioned(
                left: 16,
                bottom: stageBottom,
                right: stageRight + (wide ? 170 : 0),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (companion.started && !_studyMode && !_photoStudioMode) ...[
                        GlassPill(
                            color: barColor,
                            icon: watching
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            dot: watching ? AppTheme.accentRose : null,
                            text: watching
                                ? '正在读取屏幕 · ${companion.mode.label}'
                                : '未读取屏幕',
                            trailing: watching
                                ? Text('结束',
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.accentRose))
                                : null,
                            onTap: watching
                                ? () => unawaited(_selectMode(_HomeMode.chat))
                                : null),
                        const SizedBox(height: 8),
                      ],
                      GlassPill(
                          color: barColor,
                          icon: _studyMode
                              ? Icons.spa_outlined
                              : voiceStatus == null && voiceHint == null
                                  ? Icons.touch_app_outlined
                                  : Icons.graphic_eq_rounded,
                          text: voiceStatus ??
                              voiceHint ??
                              (_studyMode
                                  ? '专注陪学'
                                  : Platform.isWindows
                                      ? '左右拖动 · Ctrl + 滚轮缩放'
                                      : '单指左右拖动 · 双指缩放')),
                    ])),
            if (!_studyMode &&
                !_photoStudioMode &&
                character != null &&
                wide)
              Positioned(
                  // 聊天面板收起时右下角是输入框，击掌按钮始终靠在面板那一列的左边
                  right: sidebarWidth + 34,
                  bottom: stageBottom,
                  child: HighFiveControl(
                      key: ValueKey(character.id),
                      state: _interactionState,
                      enabled: !isSending && voiceStatus == null,
                      onStart: _startHighFive,
                      onCancel: _cancelHighFive)),
            if (_photoStudioMode)
              Positioned(
                left: 16,
                right: wide ? null : 16,
                bottom: bottom,
                width: wide ? 460 : null,
                child: PhotoStudioOverlay(
                  cameraPreset: _studioCamera,
                  emotion: _studioEmotion,
                  action: _studioAction,
                  backgroundId: background.id,
                  roomName: Rooms.of(character)?.name,
                  canCheer: Character.canCheer(character?.name),
                  capturing: _capturingPhoto,
                  onCameraPreset: (preset) {
                    setState(() => _studioCamera = preset);
                    _setCamera(preset);
                  },
                  onEmotion: (emotion) {
                    setState(() => _studioEmotion = emotion);
                    final dynamic avatar = _avatarKey.currentState;
                    if (avatar == null) return;
                    unawaited(avatar.studioFace(emotion) as Future<void>);
                  },
                  onAction: (action) {
                    setState(() => _studioAction = action);
                    _poseForPhoto();
                  },
                  onBackground: (id) => previewBackground(ref, id),
                  onCapture: () {
                    final avatar = _avatarKey.currentState;
                    if (avatar == null) return;
                    setState(() => _capturingPhoto = true);
                    unawaited(
                        (avatar as dynamic).capturePhoto() as Future<void>);
                  },
                  onClose: _togglePhotoStudio,
                ),
              )
            else if (chatOpen)
              Positioned(
                  right: 16,
                  left: wide ? null : 16,
                  bottom: bottom,
                  top: wide ? panelTop : null,
                  width: wide ? sidebarWidth : null,
                  height: wide ? null : panelHeight,
                  child: ChatWheelRegion(
                      controller: activeScroll,
                      onModelZoom: _zoomModel,
                      nativeScrolling: true,
                      child: panel))
            else
              // 收起时：只留她最新的一句话和输入框
              Positioned(
                  right: 16,
                  left: wide ? null : 16,
                  bottom: bottom,
                  width: wide ? sidebarWidth : null,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (lastLine.content.isNotEmpty || isSending)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: GlassSurface(
                                radius: 20,
                                color: panelColor,
                                padding:
                                    const EdgeInsets.fromLTRB(16, 10, 6, 10),
                                child: Row(children: [
                                  Expanded(
                                      child: ValueListenableBuilder<String>(
                                          valueListenable: _liveReply,
                                          builder: (context, live, _) => Text(
                                              live.trim().isNotEmpty
                                                  ? live.trim()
                                                  : isSending
                                                      ? '……'
                                                      : lastLine.content,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  fontSize: 14,
                                                  height: 1.55,
                                                  color:
                                                      AppTheme.textPrimary)))),
                                  GlassIconButton(
                                      tooltip: '展开聊天记录',
                                      size: 34,
                                      icon: Icons.keyboard_arrow_up_rounded,
                                      onPressed: () => setState(
                                          () => _chatCollapsed = false)),
                                ])),
                          )
                        else
                          Align(
                              alignment: Alignment.centerRight,
                              child: Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: GlassSurface(
                                      radius: 20,
                                      color: barColor,
                                      child: GlassIconButton(
                                          tooltip: '展开聊天记录',
                                          icon: Icons.keyboard_arrow_up_rounded,
                                          onPressed: () => setState(
                                              () => _chatCollapsed = false))))),
                        GlassSurface(
                            radius: 26,
                            color: panelColor,
                            child: ChatInput(
                                controller: _inputController,
                                focusNode: _inputFocus,
                                onStopSpeaking: voiceStatus == speakingStatus
                                    ? _stopSpeaking
                                    : null,
                                onSend: _sendMessage,
                                onSendWithImage: (t, img) =>
                                    _sendMessage(t, attachedImage: img),
                                onPickImage: _companion.bridge.isSupported
                                    ? _pickChatImage
                                    : null,
                                onPasteImage: _companion.bridge.isSupported
                                    ? _pasteChatImage
                                    : null,
                                onStop: _stopGeneration,
                                mic: mic,
                                isLoading: isSending)),
                      ])),
            if (_studyMode && _musicOpen)
              Positioned(
                  left: 28,
                  top: _musicMinimized ? null : panelTop,
                  height: _musicMinimized ? 208 : null,
                  width: _musicMinimized
                      ? min(
                          360.0,
                          wide
                              ? constraints.maxWidth - sidebarWidth - 72
                              : constraints.maxWidth - 56)
                      : null,
                  right: _musicMinimized
                      ? null
                      : wide
                          ? sidebarWidth + 44
                          : 28,
                  bottom: wide ? bottom + 12 : panelHeight + bottom + 24,
                  child: StudyMusicPanel(
                      minimized: _musicMinimized,
                      onToggleMinimized: () =>
                          setState(() => _musicMinimized = !_musicMinimized),
                      onClose: () => setState(() => _musicOpen = false))),
          ]);
        }),
      ),
    );
  }
}

/// 生日、纪念日那天聊天面板上方的一行祝贺。
class _CelebrationBanner extends StatelessWidget {
  const _CelebrationBanner({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        padding: const EdgeInsets.only(left: 12),
        decoration: BoxDecoration(
            color: AppTheme.accentRose.withOpacity(.12),
            borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          Icon(Icons.celebration_rounded, size: 18, color: AppTheme.accentRose),
          const SizedBox(width: 8),
          Expanded(
              child: Text(text,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.accentRose))),
          IconButton(
              tooltip: '收起',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close_rounded, size: 16),
              onPressed: onClose),
        ]),
      );
}

/// 聊天面板右上角的“更多”：不常用的、有危险的放在这里，不和常用按钮排在一起。
class _ChatMenu extends StatelessWidget {
  const _ChatMenu({
    required this.canRegenerate,
    required this.canClear,
    required this.onRegenerate,
    required this.onShortcuts,
    required this.onClear,
  });

  final bool canRegenerate;
  final bool canClear;
  final VoidCallback onRegenerate;
  final VoidCallback onShortcuts;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 36,
        height: 36,
        child: PopupMenuButton<VoidCallback>(
          tooltip: '更多',
          padding: EdgeInsets.zero,
          icon: Icon(Icons.more_horiz_rounded,
              size: 18, color: AppTheme.textPrimary.withOpacity(.86)),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(
                value: onRegenerate,
                enabled: canRegenerate,
                child: const Text('重新生成回复（Ctrl + R）')),
            PopupMenuItem(value: onShortcuts, child: const Text('快捷键')),
            const PopupMenuDivider(),
            PopupMenuItem(
                value: onClear,
                enabled: canClear,
                child: Text('清除聊天记录',
                    style: TextStyle(
                        color: canClear ? AppTheme.angry : AppTheme.textHint))),
          ],
        ),
      );
}

class _ShortcutsDialog extends StatelessWidget {
  const _ShortcutsDialog();

  static const _items = [
    ('Ctrl + F', '查找聊天记录'),
    ('Ctrl + R', '重新生成回复'),
    ('Ctrl + M', '开始 / 结束语音输入'),
    ('Ctrl + J', '收起 / 展开聊天'),
    ('Ctrl + K', '切换角色'),
    ('Ctrl + 逗号', '设置'),
    ('F11', '全屏 / 退出全屏'),
    ('Esc', '关闭查找、停止朗读、退出全屏'),
  ];

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('快捷键'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (keys, label) in _items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(
                    width: 120,
                    child: Text(keys,
                        style: const TextStyle(fontWeight: FontWeight.w600))),
                Expanded(
                    child: Text(label,
                        style: TextStyle(color: AppTheme.textSecondary))),
              ]),
            ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('知道了')),
        ],
      );
}

/// 聊天记录里隔天的地方那一行居中的日期。
class _DayDivider extends StatelessWidget {
  const _DayDivider(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 12),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: Glass.fill, borderRadius: BorderRadius.circular(10)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Text(label,
                style: TextStyle(
                    fontSize: 11.5,
                    height: 1.3,
                    color: AppTheme.textSecondary)),
          ),
        ),
      ),
    );
  }
}

/// 你发出去但没收到回复的那句话下面的小字：“未送达”和“重发”。
class _FailedNote extends StatelessWidget {
  const _FailedNote({required this.onRetry});

  /// 为 null 时（正在等别的回复）“重发”不可点
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(right: 14, bottom: 4),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.error_outline_rounded, size: 14, color: error),
        const SizedBox(width: 4),
        Text('未送达', style: TextStyle(fontSize: 12, color: error)),
        TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle:
                    const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            child: const Text('重发')),
      ]),
    );
  }
}

/// 桌宠小窗顶栏上的小按钮
class _PetButton extends StatelessWidget {
  const _PetButton(
      {required this.icon,
      required this.tooltip,
      required this.onTap,
      this.color});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
        iconSize: 18,
        color: color ?? AppTheme.textPrimary,
        icon: Icon(icon),
      );
}

/// Typing indicator shown while waiting for AI response
class _TypingIndicator extends StatefulWidget {
  const _TypingIndicator({this.character});

  final Character? character;

  @override
  State<_TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<_TypingIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const SizedBox(width: 12),
          if (widget.character != null)
            CharacterPortrait.of(widget.character!, size: 32),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withOpacity(0.7),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(20),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (index) {
                return AnimatedBuilder(
                  animation: _animController,
                  builder: (context, child) {
                    final delay = index * 0.2;
                    final t = (_animController.value - delay).clamp(0.0, 1.0);
                    final bounce = sin(t * 2 * 3.14159).abs();
                    final opacity = 0.3 + 0.7 * bounce;
                    final offsetY = -6.0 * bounce;
                    return Transform.translate(
                      offset: Offset(0, offsetY),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colorScheme.primary.withOpacity(opacity),
                        ),
                      ),
                    );
                  },
                );
              }),
            ),
          ),
        ],
      ),
    );
  }
}
