import 'dart:async';
import 'dart:io' show Platform;
import 'dart:convert';
import 'dart:math' show Random, sin, min;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants.dart';
import '../../core/reply_bubbles.dart';
import '../../core/theme.dart';
import '../../data/deepseek_api.dart' show ApiRequestException;
import '../../data/voice_log.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';
import '../../domain/voice_provider.dart';
import '../../domain/background_provider.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/companion/companion_mode.dart';
import '../../domain/companion/companion_settings.dart';
import '../../domain/companion/voice_input.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';
import '../../models/message.dart';
import '../widgets/avatar_display.dart'
    if (dart.library.html) '../widgets/avatar_display_web.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_input.dart';
import '../widgets/chat_wheel_region.dart';
import '../widgets/glass.dart';
import '../widgets/high_five_control.dart';
import '../widgets/study_panel.dart';
import '../widgets/study_music_panel.dart';
import 'character_list_page.dart';
import 'settings_page.dart';

/// 主页顶部的四种陪伴方式。
enum _HomeMode { chat, work, game, study }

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

class _HomePageState extends ConsumerState<HomePage>
    implements CompanionHost {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _inputController = TextEditingController();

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
    // 你刚开始打字：趁这会儿把语音连接建好，她回话时少等一次握手
    if (wasEmpty && ref.read(autoPlayVoiceProvider)) _voiceNotifier.warmUp();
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
      showCompanionNotice('陪学模式里先用打字，语音输入在普通聊天里可用');
      return;
    }
    await _sendMessage(text);
  }

  @override
  void interruptSpeech() {
    if (!mounted) return;
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    _stopAvatarAudio();
    // 你开口了：趁你说话这会儿把语音连接建好，她回话时少等一次握手
    if (ref.read(autoPlayVoiceProvider)) _voiceNotifier.warmUp();
  }

  @override
  void showCompanionNotice(String message) {
    if (!mounted) return;
    VoiceLog.write('[提示] $message');
    _notifyIfUnseen(message);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// 窗口最小化或藏起来时，应用里的提示看不到：改从托盘图标弹通知。
  void _notifyIfUnseen(String message) {
    if (!_companion.started) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final unseen = _companion.windowHidden ||
        lifecycle == AppLifecycleState.hidden ||
        lifecycle == AppLifecycleState.paused;
    if (unseen) unawaited(_companion.bridge.notify('AI 女友', message));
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

  /// 语言模型过了这么久还没写出第一个字，她先“嗯……”一声（声音接在同一句话前面）。
  static const _thinkingSoundDelay = Duration(milliseconds: 1300);

  /// 先应的那一声。念出来的只是语气，不进聊天记录。
  static const _thinkingSounds = ['嗯…', '唔…', '嗯，'];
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

  _HomeMode get _homeMode => _studyMode
      ? _HomeMode.study
      : switch (_companion.mode) {
          CompanionMode.work => _HomeMode.work,
          CompanionMode.game => _HomeMode.game,
          CompanionMode.chat => _HomeMode.chat,
        };

  /// 切换陪伴方式。工作陪伴、游戏陪伴一点下去就开始看屏幕，所以每次都明确提示。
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
      _ => CompanionMode.chat,
    };
    if (_companion.started && !await _companion.setMode(target)) return;
    if (!mounted) return;
    if (_studyMode) _toggleStudy();
    final talkKey = CompanionSettings
            .pushToTalkKeys[_companion.settings.pushToTalkKey] ??
        '说话键';
    switch (target) {
      case CompanionMode.game:
        showCompanionNotice(!_companion.settings.hideInFullscreen
            ? '游戏陪伴开始了：我会看着游戏画面陪你。你关了“打游戏或全屏时藏起来”，所以我一直留在屏幕上。按住$talkKey跟我说话。'
            : ref.read(autoPlayVoiceProvider)
                ? '游戏陪伴开始了：3 秒后我会藏起来，只用声音陪你。按住$talkKey跟我说话，点托盘图标叫我回来。'
                : '游戏陪伴开始了，但自动朗读是关着的——藏起来之后你会听不到我，请先在设置里打开。');
      case CompanionMode.work:
        showCompanionNotice('工作陪伴开始了：我会隔一会儿看一眼屏幕，安静地陪着你。');
      case CompanionMode.chat:
        showCompanionNotice('已经不看屏幕了。');
    }
  }
  final ScrollController _studyScrollController = ScrollController();

  void _stopStudyReply() {
    if (!mounted) return;
    ++_replyGeneration;
    _reactionId = null;
    ref.read(voiceNotifierProvider.notifier).stop();
    _stopAvatarAudio();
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final voiceNotifier = ref.read(voiceNotifierProvider.notifier);
      voiceNotifier.lipSyncSender = _sendAudioToLipSync;
      voiceNotifier.streamSender = _sendAudioStream;
      voiceNotifier.stopPlayback = _stopAvatarAudio;
      voiceNotifier.onTtsError = (message) {
        VoiceLog.write('[语音] 出错：$message');
        if (mounted) {
          _notifyIfUnseen(message);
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
    _petBubbleTimer?.cancel();
    _attentiveTimer?.cancel();
    _scrollController.dispose();
    _studyScrollController.dispose();
    _inputController.removeListener(_onDraftChanged);
    _inputController.dispose();
    _liveReply.dispose();
    final voiceNotifier = _voiceNotifier;
    voiceNotifier.stop();
    voiceNotifier.stopPlayback = null;
    voiceNotifier.lipSyncSender = null;
    voiceNotifier.streamSender = null;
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

  /// 把没发出去的那句话重新发一次：原来那条撤掉，按现在的时间重新发。
  Future<void> _resendFailed(Message message) async {
    if (!mounted || ref.read(isSendingProvider)) return;
    _failedMessageIds.remove(message.id);
    await ref
        .read(chatNotifierProvider.notifier)
        .deleteMessage(message.characterId, message.id);
    if (!mounted) return;
    ref.read(messageRefreshProvider.notifier).state++;
    await _sendMessage(message.content);
  }

  Future<void> _sendMessage(String text) async {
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
        SnackBar(content: Text('请先在「设置」中配置 $providerName API Key')),
      );
      return;
    }

    // 语音插话时会同时有两条在等回复：按个数算，先结束的那条不会把状态提前清掉
    _sendsInFlight++;
    ref.read(isSendingProvider.notifier).state = true;
    final replyWatch = Stopwatch()..start();
    var loggedFirstWords = false;
    VoiceLog.write('[回复] 发出：${text.length > 30 ? '${text.substring(0, 30)}…' : text}');

    final generation = ++_replyGeneration;
    final liveToken = ++_liveToken;
    _liveReply.value = '';
    // 这一轮的表情、动作、声音都带同一个编号：声音真正开始播时表情会续上
    _reactionId = '${character.id}:$generation';
    final chat = ref.read(chatNotifierProvider.notifier);
    Message? userMessage;
    SpeechFeed? feed;
    Timer? thinkingTimer;

    try {
      // 先把你这句话存下来、显示出来，再去准备别的（看屏幕、等回复都要好几秒）
      userMessage = await chat.addUserMessage(character.id, text);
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
      final preparation = await _companion.prepareChat(text, character.id);
      if (!mounted) return;
      // 她想得久的时候先应一声：过了 1.3 秒模型还没写出第一个字，就往这句话的语音前面
      // 送一个“嗯…”。只在边写边读时有（声音和后面的话是同一次合成，语气连得上）；
      // 不是每次都应，也不连着两句都应。
      final speech = feed;
      final fill = speech != null &&
          _companion.settings.thinkingSound &&
          !_usedThinkingSound &&
          _random.nextDouble() < 0.6;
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
        extraContext: preparation.context,
        imageJpeg: preparation.image,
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
            VoiceLog.write(
                '[回复] 语言模型首字 +${replyWatch.elapsedMilliseconds}ms');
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
        _companion.afterReply(character);
        if (generation == _replyGeneration) _showPetBubble(aiMessage.content);
      }

      // TTS + 情绪/动作触发动画
      if (aiMessage != null &&
          generation == _replyGeneration &&
          ref.read(currentCharacterIdProvider) == character.id) {
        // 由DeepSeek的 action 字段驱动身体动作（emotion 驱动面部表情）
        // 流式时表情动作已经提前触发过；只有事后补出了动作（模型给的是 talk、
        // 整句话里意思很明确）或者流式没走通时才再触发一次
        if (!metaSeen ||
            earlyAction != aiMessage.action ||
            earlyEmotion != aiMessage.emotion) {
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
    } catch (e) {
      // 回复中途失败：已经开始念的那半句也停下，写了一半的字收掉
      debugPrint('[HomePage] send failed: $e');
      VoiceLog.write('[回复] 失败：$e');
      feed?.cancel();
      if (liveToken == _liveToken) _liveReply.value = '';
      if (mounted) {
        // 这句话没发出去：在气泡下面标出来，可以点“重发”
        final failed = userMessage;
        if (failed != null) {
          setState(() => _failedMessageIds.add(failed.id));
        }
        // 将底层异常映射为友好提示，避免把原始堆栈/响应体直接展示给用户
        final err = e.toString();
        String tip;
        if (err.contains('认证') || err.contains('401')) {
          tip = 'API Key 无效或已过期，请在设置中检查';
        } else if (e is ApiRequestException && e.statusCode != null) {
          tip = '模型服务拒绝了这次请求（${e.statusCode}），请在设置里检查模型和账户余额';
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
      _sendsInFlight--;
      if (_sendsInFlight <= 0) {
        _sendsInFlight = 0;
        if (mounted) ref.read(isSendingProvider.notifier).state = false;
      }
    }

    _scrollToBottom(force: true);
  }

  /// 清除当前角色的聊天记录（带二次确认，仅影响该角色）
  Future<void> _showClearChatConfirmation() async {
    final character = ref.read(currentCharacterProvider);
    if (character == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: const Text('清除聊天记录'),
        content: Text(
          '确定要清除与"${character.name}"的全部聊天记录吗？\n'
          '仅清除该角色的对话，其他角色的记录不受影响。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('清除'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await ref.read(chatNotifierProvider.notifier).clearChat(character.id);
    _failedMessageIds.clear();
    ref.read(messageRefreshProvider.notifier).state++;
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已清除与"${character.name}"的聊天记录')),
    );
  }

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
      _failedMessageIds.remove(message.id);
      await ref
          .read(chatNotifierProvider.notifier)
          .deleteMessage(character.id, message.id);
      if (mounted) ref.read(messageRefreshProvider.notifier).state++;
    }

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
                onCopy: () {},
                onDelete: delete),
            if (failed)
              _FailedNote(
                  onRetry: ref.read(isSendingProvider)
                      ? null
                      : () => unawaited(_resendFailed(message))),
          ]);
    }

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
  Widget _buildPetWindow({
    required Widget avatar,
    required Character? character,
    required bool isSending,
    required String? status,
    required VoiceInputState voiceState,
  }) {
    final recording = voiceState == VoiceInputState.recording;
    // 你正在说话、正在识别时显示这边的状态；其余时候优先显示她的话
    // （原来开着开放麦时，气泡里一直是“开放麦已打开”，看不到她说了什么）
    final userSpeaking =
        recording || voiceState == VoiceInputState.transcribing;
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      body: Stack(children: [
        Positioned.fill(child: avatar),
        Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // 按住顶栏拖动整个小窗
              onPanStart: (_) => _companion.bridge.startDrag(),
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
                  const Icon(Icons.drag_indicator_rounded,
                      size: 16, color: AppTheme.textSecondary),
                  const SizedBox(width: 6),
                  Expanded(
                      child: Text(
                          character == null ? '选择角色' : CharacterNames.nameOf(character),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600))),
                  _PetButton(
                      icon: recording
                          ? Icons.stop_circle_outlined
                          : Icons.mic_none_rounded,
                      color: recording ? AppTheme.angry : null,
                      tooltip: recording ? '结束并发送' : '语音输入',
                      onTap: character == null ? null : _companion.toggleMic),
                  _PetButton(
                      icon: Icons.open_in_full_rounded,
                      tooltip: '回到大窗口',
                      onTap: () => _companion.updateSettings(
                          _companion.settings.copyWith(petMode: false))),
                  _PetButton(
                      icon: Icons.visibility_off_outlined,
                      tooltip: '藏起来（点托盘图标叫她回来）',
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
              ValueListenableBuilder<String>(
                  valueListenable: _liveReply,
                  builder: (context, live, _) {
                    final words =
                        live.trim().isNotEmpty ? live.trim() : _petBubble;
                    final bubble = userSpeaking ? status : words ?? status;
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
                                  style: const TextStyle(
                                      fontSize: 13,
                                      height: 1.5,
                                      color: AppTheme.textPrimary)))),
                    );
                  }),
              GlassSurface(
                  radius: 24,
                  shadow: false,
                  child: ChatInput(
                      controller: _inputController,
                      onSend: _sendMessage,
                      isLoading: isSending)),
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
      _studyMode = false;
      _musicOpen = false;
      _studyQuiet = false;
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
    }
    if (!_studyMode && !_didInitialScroll && messages.isNotEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _jumpToBottomIfNeeded());
    }

    final activeScroll =
        _studyMode ? _studyScrollController : _scrollController;
    final panel = _studyMode && character != null
        ? StudyPanel(
            key: ValueKey('study:${character.id}'),
            scrollController: _studyScrollController,
            onClose: _toggleStudy,
            onQuietChanged: _setStudyQuiet,
            onMessageStart: _stopStudyReply,
            onReply: _studyReply,
            onOpenMusic: () => setState(() {
              if (_musicOpen && _musicMinimized) {
                _musicMinimized = false;
              } else {
                _musicOpen = !_musicOpen;
                _musicMinimized = false;
              }
            }),
            musicOpen: _musicOpen,
          )
        : GlassSurface(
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
                        Text('慢慢说，我在听',
                            style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 4),
                        Text('和${character == null ? '她' : CharacterNames.nameOf(character)}的日常',
                            style: Theme.of(context).textTheme.bodySmall),
                      ])),
                  GlassIconButton(
                      onPressed:
                          character == null ? null : _showClearChatConfirmation,
                      tooltip: '清除聊天记录',
                      size: 36,
                      icon: Icons.delete_outline_rounded),
                  GlassIconButton(
                      onPressed: () => setState(() => _chatCollapsed = true),
                      tooltip: '收起聊天，只看她',
                      size: 36,
                      icon: Icons.keyboard_arrow_down_rounded),
                ]),
              ),
              const Divider(color: Glass.hairline, height: 1),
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
                                    color: colorScheme.primary.withOpacity(.5)),
                                const SizedBox(height: 18),
                                Text(character == null ? '选一个想见的人' : '今天过得怎么样？',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                const SizedBox(height: 8),
                                Text(
                                    character == null
                                        ? '从右上角进入角色列表。'
                                        : '开心的小事，或者说不出口的烦恼，\n都可以在这里聊一聊。',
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
                            itemCount: messages.length + (isSending ? 1 : 0),
                            itemBuilder: (context, index) {
                              if (index == messages.length) {
                                // 还没出字时是“正在输入”的三个点，出字以后边写边显示
                                return ValueListenableBuilder<String>(
                                    valueListenable: _liveReply,
                                    builder: (context, live, _) =>
                                        live.trim().isEmpty
                                            ? const _TypingIndicator()
                                            : _buildLiveReply(live));
                              }
                              final bubble =
                                  _buildMessage(character, messages[index]);
                              // 隔天的地方插一行日期
                              if (!HomePage.startsNewDay(messages, index)) {
                                return bubble;
                              }
                              return Column(
                                  key: ValueKey('day:${messages[index].id}'),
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
                  onSend: _sendMessage,
                  isLoading: isSending),
            ]),
          );

    // 大窗口和桌宠小窗共用同一个形象组件（同一个 GlobalKey），切换时不会重新加载模型
    final screenSize = MediaQuery.sizeOf(context);
    final wideScreen = screenSize.width >= 900;
    final sidebarWidth = min(420.0, screenSize.width * .35).clamp(360.0, 420.0);
    final chatOpen = _studyMode || !_chatCollapsed;
    // 她这阵子的心情（脸上的底色、待机小动作）：按 0.05 取整，心情慢慢回落时不用每次都通知页面
    final feeling = character == null ? null : companion.moodOf(character.id);
    final avatar = AvatarDisplay(
      key: _avatarKey,
      stageInset: !petMode && wideScreen && chatOpen ? sidebarWidth + 16 : 0,
      // 她被藏起来时（打游戏只留声音）页面不渲染，不跟游戏抢显卡
      windowHidden: companion.started && companion.windowHidden,
      // 你正在对她说话时她侧耳听；你在打字时她看着你
      listening: voiceState == VoiceInputState.recording,
      attentive: _attentive && !_studyMode,
      moodValence: feeling == null ? 0 : (feeling.valence * 20).round() / 20,
      moodTone: feeling?.tone ?? '',
      // 摸头、戳脸：页面上已经有了表情和小动作，这里让她再回一句话
      onTouch: (kind, count) =>
          unawaited(_companion.reactToTouch(kind, count)),
      characterName: character?.name ?? '选择角色',
      modelPath: character?.avatarModelPath,
      currentEmotion: Emotion.neutral,
      backgroundId: background.id,
      backgroundMotion: backgroundMotion.name,
      studyQuiet: _studyQuiet,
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
          ? '正在听你说…'
          : '正在听你说：${_tailOf(companion.voice.partialText)}',
      VoiceInputState.transcribing => '正在识别你说的话…',
      VoiceInputState.listening => companion.voice.recentOverheard != null
          ? '没叫${character == null ? '她' : CharacterNames.nameOf(character)}，当作在跟别人说'
          : companion.mode == CompanionMode.game &&
                  companion.settings.gameNeedsName
              ? '开放麦已打开 · 喊${character == null ? '她' : CharacterNames.nameOf(character)}的名字她才回'
              : '开放麦已打开 · 直接说话就行',
      VoiceInputState.off => null,
    };

    if (petMode) {
      return _buildPetWindow(
        avatar: avatar,
        character: character,
        isSending: isSending,
        status: voiceStatus ?? voiceHint,
        voiceState: voiceState,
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
          tooltip: '聊天：不看屏幕'),
      if (companion.started) ...[
        const GlassSegment(
            value: _HomeMode.work,
            label: '工作陪伴',
            icon: Icons.laptop_mac_rounded,
            tooltip: '工作陪伴：她看着屏幕安静地陪你，很少说话'),
        GlassSegment(
            value: _HomeMode.game,
            label: '游戏陪伴',
            icon: Icons.sports_esports_outlined,
            tooltip: companion.settings.hideInFullscreen
                ? '游戏陪伴：她看着游戏画面，藏起来只用声音陪你'
                : '游戏陪伴：她看着游戏画面陪你（不藏起来）'),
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
    final talkKey =
        CompanionSettings.pushToTalkKeys[companion.settings.pushToTalkKey] ??
            '说话键';
    final topBar = GlassSurface(
      radius: 28,
      color: barColor,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(children: [
        Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
                color: Color(0x24E8627F), shape: BoxShape.circle),
            child: const Icon(Icons.favorite_rounded,
                size: 17, color: AppTheme.accentPink)),
        const SizedBox(width: 10),
        Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
              Text(
                  character == null
                      ? '遇见，让日常柔软一点'
                      : CharacterNames.nameOf(character),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 15,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary)),
              Text(
                  _studyMode
                      ? '一起专注，也允许偶尔歇一歇'
                      : watching
                          ? '${companion.mode.label}中'
                          : companion.started && companion.settings.paused
                              ? '陪伴已暂停'
                              : '此刻，陪着你',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11.5,
                      height: 1.3,
                      color: AppTheme.textSecondary)),
            ])),
        if (wideScreen) ...[modeSwitch, const Spacer()],
        if (companion.started && character != null)
          GlassIconButton(
              tooltip: voiceState == VoiceInputState.recording
                  ? '点一下结束并发送'
                  : '语音输入（也可以按住$talkKey说话）',
              onPressed: _studyMode ? null : _companion.toggleMic,
              active: voiceState == VoiceInputState.recording,
              color: voiceState == VoiceInputState.recording
                  ? colorScheme.error
                  : null,
              icon: switch (voiceState) {
                VoiceInputState.recording => Icons.stop_circle_outlined,
                VoiceInputState.transcribing => Icons.hourglass_top_rounded,
                _ => Icons.mic_none_rounded,
              }),
        GlassIconButton(
            tooltip: '切换角色',
            icon: Icons.people_outline_rounded,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CharacterListPage()))),
        GlassIconButton(
            tooltip: '设置',
            icon: Icons.tune_rounded,
            onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsPage()))),
      ]),
    );

    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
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
                        child: modeSwitch))),
          Positioned(
              left: 16,
              bottom: stageBottom,
              right: stageRight + (wide ? 170 : 0),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (companion.started && !_studyMode) ...[
                      GlassPill(
                          color: barColor,
                          icon: watching
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          dot: watching ? AppTheme.accentRose : null,
                          text: watching
                              ? '正在看屏幕 · ${companion.mode.label}'
                              : '没有在看屏幕',
                          trailing: watching
                              ? const Text('结束',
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
                                ? '你的陪学搭子'
                                : Platform.isWindows
                                    ? '拖动转身 · Ctrl + 滚轮缩放'
                                    : '单指拖动转身 · 双指缩放')),
                  ])),
          if (!_studyMode && character != null && wide)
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
          if (chatOpen)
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
                              padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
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
                                            style: const TextStyle(
                                                fontSize: 14,
                                                height: 1.55,
                                                color: AppTheme.textPrimary)))),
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
                              onSend: _sendMessage,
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
    );
  }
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
              color: const Color(0x14000000),
              borderRadius: BorderRadius.circular(10)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Text(label,
                style: const TextStyle(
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
                textStyle: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w600)),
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
  const _TypingIndicator();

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
          Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                  colors: [Color(0xFF2C2C2E), Color(0xFF8E8E93)]),
            ),
            child: const Icon(Icons.favorite, size: 16, color: Colors.white),
          ),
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
