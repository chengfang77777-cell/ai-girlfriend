import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/deepseek_api.dart';
import '../../data/storage_service.dart';
import '../../data/study_companion.dart';
import '../../data/user_profile.dart';
import '../../data/voice_log.dart';
import '../../domain/ahead_reply.dart';
import '../../domain/character_provider.dart';
import '../../domain/companion/scene_tone.dart';
import '../../domain/voice_provider.dart' show SpeechFeed;
import '../../domain/chat_provider.dart';
import '../../domain/study_session.dart';
import '../../models/character.dart';
import '../../models/message.dart';

/// 主页把识别出的话交给陪学面板用：面板打开时登记 [send]，收起时清掉。
class StudyPanelLink {
  Future<void> Function(String text)? send;

  /// 你多半说完了、最终识别结果还没出来：先想着怎么回
  void Function(String text)? prepare;

  /// 这一段还剩多少（`24:59`），桌宠小窗里显示；没在计时时为 null
  final clock = ValueNotifier<String?>(null);
}

/// A companion beside the existing avatar. Speech and avatar effects belong to
/// HomePage so a study session never creates a second viewer or voice player.
class StudyPanel extends ConsumerStatefulWidget {
  const StudyPanel({
    super.key,
    required this.onClose,
    required this.onQuietChanged,
    required this.onReply,
    this.onMessageStart,
    this.scrollController,
    this.onOpenMusic,
    this.musicOpen = false,
    this.link,
    this.onSpeechBegin,
    this.onReplyMeta,
    this.background,
    this.onTalked,
    this.onCleared,
    this.mic,
  });

  final VoidCallback onClose;
  final ValueChanged<bool> onQuietChanged;

  /// 输入框和发送按钮之间的麦克风
  final Widget? mic;

  /// Interrupt prior speech without changing the countdown or quiet idle mode.
  final VoidCallback? onMessageStart;
  final ScrollController? scrollController;
  final VoidCallback? onOpenMusic;
  final bool musicOpen;
  final StudyPanelLink? link;

  /// 边写边念：开始等她回话时调用，返回可以陆续送字的 [SpeechFeed]；不能边写边念时返回 null。
  final SpeechFeed? Function()? onSpeechBegin;

  /// 表情和动作先于第一句话到达。给了它才会边写边显示，开始、休息、学完时也由她自己说一句。
  final void Function(String? emotion, String? action)? onReplyMeta;

  /// 她平时记得的事、你的日程和课表，拼进陪学的提示词
  final String Function(String characterId, String query)? background;

  /// 聊完一轮：你说的和她回的
  final Future<void> Function(Character character, Message said, Message reply)?
      onTalked;

  /// 清掉了这个角色的陪学记录
  final Future<void> Function(String characterId)? onCleared;
  final Future<void> Function(
      String text, String emotion, bool celebrate, String action) onReply;

  @override
  ConsumerState<StudyPanel> createState() => _StudyPanelState();
}

class _StudyPanelState extends ConsumerState<StudyPanel> {
  final _session = StudySessionController();
  final _minutes = TextEditingController(text: '25');
  final _goal = TextEditingController();
  final _draft = TextEditingController();
  final _nextStep = TextEditingController();
  final _draftFocus = FocusNode();
  late final ScrollController _scroll;

  /// 陪学里聊的话各个角色分开放，换回来还在
  final _histories = <String, List<Message>>{};
  List<Message> get _history =>
      _histories.putIfAbsent(_character?.id ?? '', () => []);
  late final StorageService _storage;
  Character? _character;

  /// 计时、目标是你的，不分角色：换谁陪都接着算
  static const _storageKey = 'study_session';
  Timer? _ticker;
  Future<void> _writes = Future<void>.value();
  String? _error;
  String? _saveError;
  String? _validation;
  String? _failedText;
  List<Message>? _failedHistory;
  int _generation = 0;
  int _messageSequence = 0;
  int _ticksSinceSave = 0;
  bool _busy = false;
  bool _completionDelivered = false;
  bool _closing = false;
  bool _recordCleared = false;

  /// 她正在写的这句，边写边显示
  String _live = '';
  SpeechFeed? _feed;

  /// 你话音刚落就开始想的那条；[after] 是当时对话的最后一条
  ({AheadReply reply, String? after, DateTime at})? _ahead;

  /// 正接着往下写的那条
  AheadReply? _attached;

  /// 快学完时提前想好的那句：时间一到马上就能说
  String? _praise;
  bool _praiseAsked = false;

  bool get _alive => widget.onReplyMeta != null;

  @override
  void initState() {
    super.initState();
    _scroll = widget.scrollController ?? ScrollController();
    _storage = ref.read(storageServiceProvider);
    _character = ref.read(currentCharacterProvider);
    final saved = _storage.getSetting<dynamic>(_storageKey) ??
        // 以前是每个角色各存一份
        _storage.getSetting<dynamic>('study_session:${_character?.id}');
    if (saved is Map) {
      _session.restore(saved);
      _goal.text = _session.goal;
      _minutes.text =
          (_session.duration.inMinutes > 0 ? _session.duration.inMinutes : 25)
              .toString();
      _nextStep.text =
          saved['nextStep'] is String ? saved['nextStep'] as String : '';
    }
    _completionDelivered = _session.phase == StudyPhase.completed;
    widget.link?.send = _sendVoice;
    widget.link?.prepare = _prepare;
    _session.addListener(_onSessionChanged);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_session.phase == StudyPhase.focusing && ++_ticksSinceSave >= 30) {
        _ticksSinceSave = 0;
        _persist();
      }
    });
  }

  /// 换了人：手上这句作废，计时照走
  void _onCharacterChanged(Character? next) {
    if (next == null || next.id == _character?.id) return;
    setState(() {
      _cancelReply();
      _character = next;
      // 收尾的话换新的人重新想
      _praise = null;
      _praiseAsked = false;
    });
    _scrollToLatest();
  }

  void _onSessionChanged() {
    if (!mounted || _closing) return;
    widget.link?.clock.value = _session.phase == StudyPhase.focusing
        ? _clock(_session.remaining)
        : null;
    if (_session.phase == StudyPhase.completed && !_completionDelivered) {
      _completionDelivered = true;
      _cancelReply();
      widget.onQuietChanged(false);
      final praise = _praise ??
          studyCompletionPraise(
        characterName: _character?.name ?? '我',
        goal: _session.goal,
        elapsedSeconds: _session.elapsed.inSeconds,
      );
      _history.add(_message('assistant', praise, emotion: 'happy'));
      _persist();
      // Text is available immediately; a speech failure never removes it.
      unawaited(_deliver(praise, 'happy', true, action: 'happy'));
      _scrollToLatest();
    }
    if (_alive &&
        !_praiseAsked &&
        _session.phase == StudyPhase.focusing &&
        _session.remaining <= const Duration(seconds: 60)) {
      _praiseAsked = true;
      final asked = _character?.id;
      unawaited(_ownWords('我这一段学习马上就要完成了，等你开口时时间刚好到：'
              '${_session.duration.inMinutes} 分钟${_session.goal.isEmpty ? '' : '，做的是「${_session.goal}」'}。'
              '用你自己的方式替我高兴一句，再叫我起来动一动。别说教，别夸大。')
          .then((line) {
        if (asked == _character?.id) _praise = line;
      }));
    }
    setState(() {});
  }

  /// 让她用自己的话说一句（开始、休息、学完时）；没有模型、超时、出错都返回 null。
  Future<String?> _ownWords(String reason) async {
    final api = ref.read(llmApiProvider), character = _character;
    if (!_alive || api == null || character == null) return null;
    try {
      final result = await api
          .proactiveMessage(
            character: character,
            history: _history.length > 6
                ? _history.sublist(_history.length - 6)
                : List.of(_history),
            situation: _situation(),
            reason: reason,
            seesScreen: false,
            insist: true,
          )
          .timeout(const Duration(seconds: 6));
      final line = result['reply']?.trim() ?? '';
      return line.isEmpty ? null : line;
    } catch (error) {
      debugPrint('[Study] own words failed: $error');
      return null;
    }
  }

  /// 她先开口说一句：[reason] 是起因，模型没回来就用 [fallback]（空串就不说）。
  Future<void> _sayFirst(String reason, String fallback) async {
    final token = _generation;
    final line = await _ownWords(reason) ?? fallback;
    if (!mounted || _closing || token != _generation || _busy || line.isEmpty) {
      return;
    }
    setState(() => _history.add(_message('assistant', line)));
    _scrollToLatest();
    if (_alive) unawaited(_deliver(line, 'neutral', false));
  }

  String _situation([String query = '']) =>
      buildStudySystemPrompt(
        goal: _session.goal.isEmpty ? _goal.text.trim() : _session.goal,
        elapsedSeconds: _session.elapsed.inSeconds,
      ) +
      (_nextStep.text.trim().isEmpty
          ? ''
          : '\n用户主动留下的下次继续提示：${_nextStep.text.trim()}') +
      _aboutUser() +
      _background(query) +
      (_character == null
          ? ''
          : '\n\n${SceneTone.describe(_character!.id, TalkScene.study)}');

  String _background(String query) {
    final known = widget.background?.call(_character?.id ?? '', query) ?? '';
    return known.isEmpty ? '' : '\n\n$known';
  }

  /// 带给模型的最近几句
  List<Message> get _recent =>
      _history.skip(_history.length > 12 ? _history.length - 12 : 0).toList();

  /// 你话音刚落：先想着。你又往下说了会带着新的文字再来一次。
  void _prepare(String text) {
    final api = ref.read(llmApiProvider), character = _character;
    if (!_alive || _closing || api == null || character == null) return;
    if (_ahead?.reply.matches(text) ?? false) return;
    _dropAhead();
    final history = _recent, situation = _situation(text);
    _ahead = (
      reply: AheadReply(text)
        ..start((onDelta, onMeta, token) => api.sendMessage(
              character: character,
              history: history,
              userMessage: text,
              additionalSystemPrompt: situation,
              onReplyDelta: onDelta,
              onMeta: onMeta,
              cancelToken: token,
            )),
      after: _history.lastOrNull?.id,
      at: DateTime.now(),
    );
  }

  void _dropAhead() {
    _ahead?.reply.cancel();
    _ahead = null;
  }

  /// 说的就是先想着的那句、这中间也没聊别的，就接着用。
  AheadReply? _takeAhead(String text) {
    final ahead = _ahead;
    if (ahead != null &&
        ahead.reply.matches(text) &&
        ahead.after == _history.lastOrNull?.id &&
        DateTime.now().difference(ahead.at) < const Duration(seconds: 8)) {
      _ahead = null;
      return ahead.reply;
    }
    _dropAhead();
    return null;
  }

  /// 你说的话：她还在想上一句就先放下，听你这句。
  Future<void> _sendVoice(String text) async {
    if (_busy) _cancelReply();
    await _send(text);
  }

  Message _message(String role, String text,
          {String emotion = 'neutral', String action = 'talk'}) =>
      Message(
        id: 'study-${DateTime.now().microsecondsSinceEpoch}-${_messageSequence++}',
        characterId: _character?.id ?? '',
        role: role,
        content: text,
        timestamp: DateTime.now(),
        emotion: emotion,
        action: action,
      );

  Future<void> _deliver(String text, String emotion, bool celebrate,
      {String action = 'talk'}) async {
    final token = _generation;
    try {
      await widget.onReply(text, emotion, celebrate, action);
    } catch (_) {
      if (mounted && !_closing && token == _generation) {
        setState(() => _error = '语音播放失败，文字内容不受影响。');
      }
    }
  }

  Future<void> _persist({bool clear = false}) {
    if (_recordCleared && !clear) return _writes;
    // 清掉时留个空的：不然下次又会翻出以前按角色存的那份
    final snapshot = clear
        ? const <String, dynamic>{}
        : <String, dynamic>{
            ..._session.toJson(),
            'goal': _goal.text.trim(),
            'nextStep': _nextStep.text.trim(),
          };
    // Capture both the value and storage now: disposed widgets never read ref.
    _writes = _writes
        .then((_) => _storage.setSetting(_storageKey, snapshot))
        .then<void>((_) {
      if (mounted && !_closing && _saveError != null) {
        setState(() => _saveError = null);
      }
    }).catchError((Object error) {
      if (mounted && !_closing) {
        setState(() => _saveError = '进度保存失败，请重试。');
      }
    });
    return _writes;
  }

  void _cancelReply() {
    _generation++;
    _attached?.cancel();
    _attached = null;
    _feed?.cancel();
    _feed = null;
    _live = '';
    _busy = false;
    _error = null;
    _failedText = null;
    _failedHistory = null;
  }

  bool get _fresh =>
      _session.phase == StudyPhase.ready ||
      _session.phase == StudyPhase.completed ||
      _session.phase == StudyPhase.ended;

  void _focus() {
    _cancelReply();
    if (_fresh) {
      final minutes = int.tryParse(_minutes.text);
      if (minutes == null || minutes < 1 || minutes > 240) {
        setState(() => _validation = '请输入 1–240 分钟。');
        return;
      }
      _validation = null;
      _completionDelivered = false;
      _recordCleared = false;
      _praise = null;
      _praiseAsked = false;
      _session.start(
          duration: Duration(minutes: minutes), goal: _goal.text.trim());
      if (_alive) {
        unawaited(_sayFirst(
            '我刚按下开始，要学 $minutes 分钟'
            '${_session.goal.isEmpty ? '' : '，做「${_session.goal}」'}。'
            '用一句很短的话送我开始，15字以内，然后你也去做自己的事。',
            ''));
      }
    } else {
      _session.resume();
    }
    widget.onQuietChanged(_session.phase == StudyPhase.focusing);
    _persist();
    setState(() {});
  }

  void _pause({StudyPhase phase = StudyPhase.paused}) {
    _cancelReply();
    widget.onQuietChanged(false);
    _session.pause(phase: phase);
    _persist();
    setState(() {});
  }

  void _rest() {
    _pause(phase: StudyPhase.resting);
    unawaited(_sayFirst('我想休息一下，刚把计时停了。陪我歇会儿，随口说一句。',
        '好，先歇一会儿。回来点继续就接着计时。'));
  }

  void _end() {
    _cancelReply();
    _session.finish();
    widget.onQuietChanged(false);
    setState(() {});
    _persist();
    unawaited(_sayFirst('我今天先学到这里。说一句收尾的话，可以提醒我记一下下次从哪里继续。',
        '行，今天就到这儿。下次从哪儿接着学，可以先记一笔。'));
  }

  Future<void> _send(String raw,
      {bool retry = false, bool fromDraft = false}) async {
    if (_busy || _closing) return;
    final text = raw.trim();
    if (text.isEmpty) {
      _draftFocus.requestFocus();
      return;
    }
    final previous =
        retry ? List<Message>.of(_failedHistory ?? []) : _recent;
    final ahead = _takeAhead(text);
    final watch = Stopwatch()..start();
    VoiceLog.write('[陪学] 发出：${text.length} 个字'
        '${ahead == null ? '' : '，话音刚落时就开始想了'}');
    final token = ++_generation;
    widget.onMessageStart?.call();
    setState(() {
      _busy = true;
      _error = null;
      _failedText = text;
      _failedHistory = previous;
      if (!retry) _history.add(_message('user', text));
      if (fromDraft) _draft.clear();
    });
    if (fromDraft) _draftFocus.requestFocus();
    _persist();
    _scrollToLatest();
    final feed = _feed = _alive ? widget.onSpeechBegin?.call() : null;
    try {
      final api = ref.read(llmApiProvider), character = _character;
      if (api == null || character == null) {
        throw StateError('missing configuration');
      }
      void onDelta(String delta) {
        if (!mounted || _closing || token != _generation) return;
        if (_live.isEmpty) {
          VoiceLog.write('[陪学] 语言模型首字 +${watch.elapsedMilliseconds}ms');
        }
        feed?.add(delta);
        setState(() => _live += delta);
        _scrollToLatest();
      }

      void onMeta(String? emotion, String? action) {
        if (!mounted || _closing || token != _generation) return;
        feed?.emotion = emotion;
        widget.onReplyMeta?.call(emotion, action);
      }

      Map<String, String>? early;
      if (ahead != null) {
        _attached = ahead;
        try {
          early = await ahead.attach(onDelta: onDelta, onMeta: onMeta);
        } on CancelledException {
          return;
        } catch (_) {
          // 一个字都没写出来就断了：当没提前想过，重新问
          if (_live.isNotEmpty || token != _generation) rethrow;
        }
        if (!mounted || _closing || token != _generation) return;
        _attached = null;
      }
      final response = early ??
          await api.sendMessage(
            character: character,
            history: previous,
            userMessage: text,
            additionalSystemPrompt: _situation(text),
            onReplyDelta: _alive ? onDelta : null,
            onMeta: _alive ? onMeta : null,
          );
      if (!mounted || _closing || token != _generation) return;
      final reply = response['reply']?.trim() ?? '';
      if (reply.isEmpty) throw StateError('empty reply');
      final emotion = response['emotion'] ?? 'neutral';
      final action = response['action'] ?? 'talk';
      final spoken = feed != null && _live.isNotEmpty;
      setState(() {
        _busy = false;
        _live = '';
        _failedText = null;
        _failedHistory = null;
        _history.add(
            _message('assistant', reply, emotion: emotion, action: action));
      });
      unawaited(widget.onTalked
          ?.call(character, _message('user', text), _history.last)
          .catchError((Object error) {
        debugPrint('[Study] not remembered: $error');
      }));
      _scrollToLatest();
      _feed = null;
      if (spoken) {
        feed.finish();
      } else {
        feed?.cancel();
        unawaited(_deliver(reply, emotion, false, action: action));
      }
    } catch (_) {
      feed?.cancel();
      if (!mounted || _closing || token != _generation) return;
      setState(() {
        _busy = false;
        _live = '';
        _error = '回复失败，请重试。';
      });
      _scrollToLatest();
    }
  }

  /// 设置的「关于你」里填的名字、生日等，陪学时她也知道；没填时为空串。
  String _aboutUser() {
    try {
      final about = UserProfile.load(_storage).describe(DateTime.now());
      return about.isEmpty ? '' : '\n$about';
    } catch (_) {
      return '';
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
      }
    });
  }

  void _close() {
    _pause();
    _closing = true;
    widget.onClose();
  }

  Future<void> _clearRecord() async {
    final clear = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('清除本次陪学记录？'),
              content: const Text('学习目标、计时、续学备注和本次对话都会清除。\n'
                  '已经整理进长期记忆的内容不受影响，可在「记忆管理」中删除。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('保留')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('清除')),
              ],
            ));
    if (clear != true || !mounted) return;
    _cancelReply();
    _completionDelivered = true;
    _session.restore(null);
    _recordCleared = true;
    _goal.clear();
    _nextStep.clear();
    _minutes.text = '25';
    _draft.clear();
    _history.clear();
    widget.onQuietChanged(false);
    final cleared = _character?.id;
    if (cleared != null) await widget.onCleared?.call(cleared);
    await _persist(clear: true);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _closing = true;
    _generation++;
    widget.link?.send = null;
    widget.link?.prepare = null;
    _ahead?.reply.cancel();
    _attached?.cancel();
    widget.link?.clock.value = null;
    _ticker?.cancel();
    _session.removeListener(_onSessionChanged);
    _session.pause();
    if (!_recordCleared) _persist();
    _session.dispose();
    _minutes.dispose();
    _goal.dispose();
    _draft.dispose();
    _nextStep.dispose();
    _draftFocus.dispose();
    if (widget.scrollController == null) _scroll.dispose();
    super.dispose();
  }

  String get _phaseLabel => switch (_session.phase) {
        StudyPhase.ready => '未开始',
        StudyPhase.focusing => '专注中',
        StudyPhase.paused => '已暂停',
        StudyPhase.supporting => '已暂停',
        StudyPhase.resting => '休息中',
        StudyPhase.completed => '已完成',
        StudyPhase.ended => '已结束',
      };

  String _clock(Duration duration) {
    final seconds = ((duration.inMilliseconds + 999) ~/ 1000).clamp(0, 86400);
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<Character?>(
        currentCharacterProvider, (_, next) => _onCharacterChanged(next));
    final colors = Theme.of(context).colorScheme;
    final focusing = _session.phase == StudyPhase.focusing;
    return LayoutBuilder(builder: (context, constraints) {
      // 默认窗口大小下计时那块要让出地方，不然聊天只剩一行多
      final compact = constraints.maxHeight < 620;
      return Material(
        color: AppTheme.popup,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Padding(
            padding: EdgeInsets.all(compact ? 12 : 20),
            child: Column(children: [
              Row(children: [
                Icon(Icons.spa_outlined, color: colors.primary, size: 22),
                const SizedBox(width: 9),
                Expanded(
                    child: Text('专注陪学',
                        style: Theme.of(context).textTheme.titleLarge)),
                if (widget.onOpenMusic != null)
                  IconButton(
                      tooltip: widget.musicOpen ? '收起网易云音乐' : '网易云音乐',
                      onPressed: widget.onOpenMusic,
                      icon: Icon(Icons.headphones_rounded,
                          color: widget.musicOpen
                              ? colors.primary
                              : colors.onSurfaceVariant)),
                IconButton(
                    tooltip: '清除陪学记录',
                    onPressed: _clearRecord,
                    icon: const Icon(Icons.delete_outline_rounded, size: 20)),
                IconButton(
                    tooltip: '收起陪学',
                    onPressed: _close,
                    icon: const Icon(Icons.close_rounded, size: 20)),
              ]),
              SizedBox(height: compact ? 4 : 12),
              Container(
                padding: EdgeInsets.all(compact ? 10 : 16),
                decoration: BoxDecoration(
                    color: colors.primaryContainer.withOpacity(.5),
                    borderRadius: BorderRadius.circular(18)),
                child: Column(children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Text(_phaseLabel,
                              style: TextStyle(
                                  color: colors.primary, fontSize: 12)),
                          Text(
                              _session.phase == StudyPhase.ready
                                  ? '${_minutes.text.padLeft(2, '0')}:00'
                                  : _clock(_session.remaining),
                              style: TextStyle(
                                  fontSize: compact ? 26 : 42,
                                  fontWeight: FontWeight.w300,
                                  color: colors.onSurface,
                                  height: 1.25,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ])),
                        ])),
                    FilledButton.icon(
                        onPressed: focusing ? () => _pause() : _focus,
                        icon: Icon(
                            focusing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 18),
                        label: Text(focusing
                            ? '暂停'
                            : _fresh
                                ? '开始陪学'
                                : '继续学习')),
                  ]),
                  if (!compact) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                            minHeight: 4,
                            value: _session.phase == StudyPhase.ready
                                ? 0
                                : (_session.elapsed.inMilliseconds /
                                        _session.duration.inMilliseconds)
                                    .clamp(0.0, 1.0),
                            backgroundColor: AppTheme.primarySoft)),
                    const SizedBox(height: 8),
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                            focusing ? '聊天不影响计时' : '结束时会语音提醒',
                            style: TextStyle(
                                fontSize: 11, color: colors.onSurfaceVariant))),
                  ],
                ]),
              ),
              SizedBox(height: compact ? 6 : 12),
              Expanded(
                  child: Scrollbar(
                      controller: _scroll,
                      child: SingleChildScrollView(
                          controller: _scroll,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (_fresh) ...[
                                  TextField(
                                      key: const Key('study-goal'),
                                      controller: _goal,
                                      maxLength: 120,
                                      decoration: const InputDecoration(
                                          hintText: '学习目标（选填）',
                                          counterText: ''),
                                      onChanged: (_) => _recordCleared = false),
                                  const SizedBox(height: 10),
                                  Row(children: [
                                    Expanded(
                                        child: TextField(
                                            key: const Key('study-minutes'),
                                            controller: _minutes,
                                            keyboardType: TextInputType.number,
                                            inputFormatters: [
                                              FilteringTextInputFormatter
                                                  .digitsOnly,
                                              LengthLimitingTextInputFormatter(
                                                  3)
                                            ],
                                            decoration: const InputDecoration(
                                                labelText: '陪学时长',
                                                suffixText: '分钟'),
                                            onChanged: (_) => setState(() {}))),
                                    const SizedBox(width: 8),
                                    for (final minutes in [5, 25, 45])
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(left: 4),
                                          child: ActionChip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              label: Text('$minutes'),
                                              onPressed: () => setState(() =>
                                                  _minutes.text = '$minutes'))),
                                  ]),
                                  if (_validation != null)
                                    Padding(
                                        padding: const EdgeInsets.only(top: 6),
                                        child: Text(_validation!,
                                            style: TextStyle(
                                                color: colors.error,
                                                fontSize: 12))),
                                  const SizedBox(height: 12),
                                ] else if (_session.goal.isNotEmpty) ...[
                                  Text('目标：${_session.goal}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  const SizedBox(height: 10),
                                ],
                                Wrap(spacing: 6, runSpacing: 4, children: [
                                  OutlinedButton(
                                      onPressed:
                                          _busy ? null : () => _send('我学不下去了'),
                                      child: const Text('学不下去了')),
                                  TextButton(
                                      onPressed: _rest,
                                      child: const Text('休息')),
                                  TextButton(
                                      onPressed: _end,
                                      child: const Text('结束')),
                                ]),
                                if (_session.phase == StudyPhase.ended ||
                                    _nextStep.text.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  TextField(
                                      controller: _nextStep,
                                      maxLength: 200,
                                      decoration: const InputDecoration(
                                          hintText: '下次从哪里继续（选填）',
                                          counterText: ''),
                                      onChanged: (_) {
                                        _recordCleared = false;
                                        _persist();
                                      }),
                                ],
                                if (_saveError != null)
                                  Row(children: [
                                    Expanded(
                                        child: Text(_saveError!,
                                            style: TextStyle(
                                                color: colors.error,
                                                fontSize: 12))),
                                    TextButton(
                                        onPressed: () =>
                                            _persist(clear: _recordCleared),
                                        child: const Text('重试保存')),
                                  ]),
                                SizedBox(height: compact ? 8 : 14),
                                if (_history.isEmpty)
                                  Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: BoxDecoration(
                                          color: colors.surface,
                                          borderRadius:
                                              BorderRadius.circular(16)),
                                      child: Text(
                                          '计时期间可以随时发消息或语音对话。',
                                          style: TextStyle(
                                              color: colors.onSurfaceVariant,
                                              height: 1.8,
                                              fontSize: 13))),
                                for (final message in [
                                  ..._history,
                                  if (_live.isNotEmpty)
                                    _message('assistant', _live),
                                ])
                                  Padding(
                                      padding:
                                          const EdgeInsets.only(bottom: 12),
                                      child: Align(
                                          alignment: message.isUser
                                              ? Alignment.centerRight
                                              : Alignment.centerLeft,
                                          child: Container(
                                              constraints: BoxConstraints(
                                                  maxWidth: constraints.maxWidth -
                                                      68),
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 14, vertical: 11),
                                              decoration: BoxDecoration(
                                                  color: message.isUser
                                                      ? colors.primaryContainer
                                                      : colors.surface,
                                                  borderRadius: BorderRadius.circular(
                                                      15)),
                                              child: SelectableText(message.content,
                                                  style: TextStyle(
                                                      color: colors.onSurface,
                                                      fontSize: 13,
                                                      height: 1.7))))),
                                if (_busy && _live.isEmpty)
                                  Padding(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      child: Row(children: [
                                        const SizedBox(
                                            width: 13,
                                            height: 13,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 1.5)),
                                        const SizedBox(width: 8),
                                        Text('正在回复…',
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: colors.primary)),
                                      ])),
                                if (_error != null)
                                  Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(_error!,
                                                style: TextStyle(
                                                    color: colors.error,
                                                    fontSize: 12,
                                                    height: 1.5)),
                                            if (_failedText != null)
                                              TextButton(
                                                  onPressed: _busy
                                                      ? null
                                                      : () => _send(
                                                          _failedText!,
                                                          retry: true),
                                                  child: const Text('重试')),
                                          ])),
                              ])))),
              SizedBox(height: compact ? 6 : 12),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                    child: TextField(
                        key: const Key('study-draft'),
                        controller: _draft,
                        focusNode: _draftFocus,
                        autofocus: true,
                        minLines: 1,
                        maxLines: compact ? 1 : 3,
                        maxLength: 2000,
                        textInputAction: TextInputAction.send,
                        decoration: const InputDecoration(
                            hintText: '输入消息', counterText: ''),
                        onSubmitted: (text) => _send(text, fromDraft: true))),
                if (widget.mic != null) ...[
                  const SizedBox(width: 2),
                  widget.mic!,
                  const SizedBox(width: 2),
                ] else
                  const SizedBox(width: 6),
                IconButton.filled(
                    tooltip: '发送',
                    style: IconButton.styleFrom(
                        backgroundColor: AppTheme.send,
                        foregroundColor: Colors.white),
                    onPressed: _busy
                        ? null
                        : () => _send(_draft.text, fromDraft: true),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 20)),
              ]),
            ])),
      );
    });
  }
}
