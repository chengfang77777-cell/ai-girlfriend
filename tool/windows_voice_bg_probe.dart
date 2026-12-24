// 实机探针：开放麦在“窗口在前台”和“窗口最小化”两种情况下能不能听懂你，各段耗时多少。
//
// 跑的是真实应用（真实麦克风、真实网络、真实 WebView 播放器），但数据用的是
// “文档”目录里三个 Hive 文件的临时副本：真实聊天记录不会被写入。
// 测试语音由豆包语音合成，直接替换进麦克风数据流（每 100 毫秒一块，和真麦克风同节拍）。
// 陪伴总控会启动，但关闭主动搭话、不看屏幕。
//
//   flutter run --profile -d windows -t tool/windows_voice_bg_probe.dart \
//     --dart-define=DOUBAO_KEY=<豆包语音密钥>
//
// 结果：<文档>/windows-voice-bg-probe.log
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/data/api_keys.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/doubao_tts.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/chat_provider.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/voice_input.dart';
import 'package:ai_girlfriend/domain/voice_provider.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';

final _clock = Stopwatch()..start();
late File _out;

void log(String text) {
  final line = '[${(_clock.elapsedMilliseconds / 1000).toStringAsFixed(2).padLeft(7)}] $text';
  _out.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
}

Element? findElement(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (match(e)) {
      found = e;
      return;
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> until(FutureOr<bool> Function() ready,
    {Duration timeout = const Duration(seconds: 60)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('Probe timed out');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// 把麦克风数据转发出去，同时每秒记一次收到多少块、音量多大。
class _MeteredBridge extends NoopDesktopBridge {
  _MeteredBridge(this.inner) {
    _sub = inner.micChunks.listen((chunk) {
      _chunks++;
      final rms = pcm16Rms(chunk);
      _sum += rms;
      if (rms > _max) _max = rms;
      // 注入测试语音期间，用注入的数据顶替真实麦克风（每 100 毫秒一块，节奏不变）
      if (_injection.isNotEmpty) {
        _controller.add(_injection.removeAt(0));
        if (_injection.isEmpty) {
          log('injection finished');
          _injected?.complete();
        }
      } else {
        _controller.add(chunk);
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_chunks == 0 && !_micOn) return;
      if (verbose || _max > 1500 || _chunks < 8) {
        log('mic: $_chunks chunks/s, avg rms ${(_sum / (_chunks == 0 ? 1 : _chunks)).round()}, max ${_max.round()}');
      }
      _chunks = 0;
      _sum = 0;
      _max = 0;
    });
  }

  final DesktopBridge inner;
  final _controller = StreamController<Uint8List>.broadcast();
  late final StreamSubscription<Uint8List> _sub;
  late final Timer _timer;
  int _chunks = 0;
  double _sum = 0;
  double _max = 0;
  bool _micOn = false;
  bool verbose = false;
  final List<Uint8List> _injection = [];
  Completer<void>? _injected;

  /// 把一段 16k PCM 当成麦克风收到的声音，跟着真实麦克风的节拍一块一块送出去。
  Future<void> inject(Uint8List pcm) {
    _injection.clear();
    for (var i = 0; i < pcm.length; i += 3200) {
      final end = i + 3200 > pcm.length ? pcm.length : i + 3200;
      final chunk = Uint8List(3200)..setRange(0, end - i, pcm, i);
      _injection.add(chunk);
    }
    _injected = Completer<void>();
    log('injection started (${_injection.length} chunks)');
    return _injected!.future;
  }

  void close() {
    _timer.cancel();
    _sub.cancel();
  }

  @override
  Stream<Uint8List> get micChunks => _controller.stream;
  @override
  Future<bool> micStart() async {
    final ok = await inner.micStart();
    _micOn = ok;
    log('micStart -> $ok');
    return ok;
  }

  @override
  Future<void> micStop() async {
    _micOn = false;
    log('micStop');
    await inner.micStop();
  }

  @override
  bool get isSupported => inner.isSupported;
  @override
  Future<ForegroundInfo> foregroundInfo() => inner.foregroundInfo();
  @override
  Future<int> idleSeconds() => inner.idleSeconds();
  @override
  Future<ScreenShot?> captureScreen(
          {int maxWidth = 1280, int quality = 70, int? maxPixels}) =>
      inner.captureScreen(
          maxWidth: maxWidth, quality: quality, maxPixels: maxPixels);
  @override
  Future<void> setPetMode(bool enabled,
          {int width = 340,
          int height = 500,
          int? x,
          int? y,
          bool seeThrough = false}) =>
      inner.setPetMode(enabled,
          width: width, height: height, x: x, y: y, seeThrough: seeThrough);
  @override
  Future<void> setHitRegions(List<Rect> regions) =>
      inner.setHitRegions(regions);
  @override
  Stream<bool> get petHover => inner.petHover;
  @override
  Future<void> setWindowVisible(bool visible) => inner.setWindowVisible(visible);
  @override
  Future<WindowRect?> windowRect() => inner.windowRect();
  @override
  Future<void> startDrag() => inner.startDrag();
  @override
  Future<void> setTray(
          {required bool enabled,
          String tooltip = '',
          List<TrayItem> items = const []}) =>
      inner.setTray(enabled: enabled, tooltip: tooltip, items: items);
  @override
  Future<void> setPushToTalkKey(int virtualKey) =>
      inner.setPushToTalkKey(virtualKey);
  @override
  Future<void> quit() => inner.quit();
  @override
  Future<void> notify(String title, String text) {
    log('tray notice: $text');
    return inner.notify(title, text);
  }
  @override
  Stream<bool> get pttKey => inner.pttKey;
  @override
  Stream<String> get trayCommands => inner.trayCommands;
}

class _Lifecycle with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      log('lifecycle -> ${state.name}');
}

Future<Uint8List> _speechWav(String key, String text) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(Uri.parse(
        'https://openspeech.bytedance.com/api/v3/tts/unidirectional'));
    request.headers
      ..set('Content-Type', 'application/json')
      ..set('X-Api-Key', key)
      ..set('X-Api-Resource-Id', 'seed-tts-2.0');
    request.add(utf8.encode(jsonEncode({
      'user': {'uid': 'probe'},
      'req_params': {
        'text': text,
        'speaker': 'zh_female_xiaohe_uranus_bigtts',
        'audio_params': {'format': 'pcm', 'sample_rate': 16000},
      },
    })));
    final body = await (await request.close()).transform(utf8.decoder).join();
    final pcm = BytesBuilder();
    for (final object in JsonObjectSplitter().add(body)) {
      final data = jsonDecode(object)['data'];
      if (data is String) pcm.add(base64Decode(data));
    }
    return wavFromPcm16(pcm.toBytes());
  } finally {
    client.close();
  }
}

Future<void> _showWindow(int command) async {
  // 6 = SW_MINIMIZE, 9 = SW_RESTORE
  final script = 'Add-Type -Name W -Namespace P -MemberDefinition '
      '\'[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int c);\'; '
      '[P.W]::ShowWindow((Get-Process -Id $pid).MainWindowHandle, $command) | Out-Null';
  await Process.run('powershell', ['-NoProfile', '-Command', script]);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  _out = File('${docs.path}/windows-voice-bg-probe.log')
    ..writeAsStringSync('Open mic: foreground vs minimized\n');
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message == null || message.startsWith('VRM Server: Request')) return;
    log('  · $message');
  };
  WidgetsBinding.instance.addObserver(_Lifecycle());

  var exitCode = 0;
  final bridge = _MeteredBridge(createDesktopBridge());
  final temp = await Directory.systemTemp.createTemp('voice_bg_probe_');
  try {
    for (final name in ['characters', 'messages', 'settings']) {
      await File('${docs.path}/$name.hive').copy('${temp.path}/$name.hive');
    }
    Hive.init(temp.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => temp);
    app.globalStorageService = storage;
    const doubaoKey = String.fromEnvironment('DOUBAO_KEY');
    if (doubaoKey.isEmpty) throw StateError('DOUBAO_KEY is required');
    await storage.setSetting(ApiKeys.slot(ModelRole.tts, 'doubao_speech'), doubaoKey);
    // 可选：临时换一个语音模型测（只改临时副本）
    const forcedTts = String.fromEnvironment('PROBE_TTS');
    if (forcedTts.isNotEmpty) await storage.setSetting('tts_engine', forcedTts);
    final settings = CompanionSettings.load(storage)
        .copyWith(openMic: true, proactive: false);
    await settings.save(storage);
    log('settings: tts=${storage.getSetting<String>('tts_engine')} '
        'chat=${storage.getSetting<String>('llm_provider')} openMic=${settings.openMic} '
        'headphones=${settings.headphones}');

    Uint8List pcmOf(Uint8List wav) => Uint8List.sublistView(wav, 44);
    final say1 = pcmOf(
        await _speechWav(doubaoKey, '你好呀，今天下班以后我们一起去吃火锅好不好？'));
    final say2 =
        pcmOf(await _speechWav(doubaoKey, '我刚才去倒了杯水，你刚刚在想什么呀？'));
    final say3 = pcmOf(await _speechWav(doubaoKey, '等一下。'));
    final say4 = pcmOf(await _speechWav(doubaoKey, '对了，明天早上记得提醒我带伞。'));
    log('test speech ready');

    app.companionAutoStart = true;
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const app.AiGirlfriendApp()));

    await until(() => findElement((e) => e.widget is HomePage) != null);
    final home = findElement((e) => e.widget is HomePage)!;
    final container = ProviderScope.containerOf(home);
    await until(() => findElement((e) => e.widget is AvatarDisplay) != null);
    final dynamic avatar =
        (findElement((e) => e.widget is AvatarDisplay)! as StatefulElement).state;
    await until(() async {
      try {
        return await avatar.windowsController
                ?.executeScript('!!currentVrm?.expressionManager') ==
            true;
      } catch (_) {
        return false;
      }
    });
    final companion = container.read(companionControllerProvider);
    log('model ready; character=${container.read(currentCharacterIdProvider)} '
        'companion=${companion.started} voice=${companion.voice.state.name} '
        'streaming=${container.read(voiceNotifierProvider.notifier).streamingAvailable}');

    // 每一轮从“测试语音送完”（相当于你说完话）开始计时
    final marks = <String, int>{};
    var roundStart = 0;
    void mark(String name) {
      marks.putIfAbsent(name, () => _clock.elapsedMilliseconds - roundStart);
    }

    var lastVoice = companion.voice.state;
    companion.addListener(() {
      if (companion.voice.state != lastVoice) {
        lastVoice = companion.voice.state;
        log('voice input -> ${lastVoice.name}');
        if (lastVoice == VoiceInputState.transcribing) mark('VAD 判定说完');
      }
    });
    container.listen<String?>(voiceStatusProvider, (_, next) {
      log('voice status -> $next');
      if (next == '正在说话…') mark('她开口');
      if (next == null) mark('她说完');
    });
    container.listen<bool>(isSendingProvider, (_, next) {
      log('sending -> $next');
      if (next) mark('识别完成，开始请求语言模型');
    });
    container.listen<int>(messageRefreshProvider, (_, __) {
      final id = container.read(currentCharacterIdProvider);
      final messages = id == null ? const [] : storage.getMessages(id);
      if (messages.isNotEmpty) {
        final m = messages.last;
        log('message ${m.role}: ${m.content}');
        if (m.role == 'user') mark('用户消息入库');
      }
    });

    Future<String> pageState() async {
      try {
        final value = await avatar.windowsController?.executeScript(
            '(document.visibilityState)+"/"+(document.hasFocus())');
        return '$value';
      } catch (error) {
        return 'error $error';
      }
    }

    bool busy() =>
        container.read(isSendingProvider) ||
        container.read(voiceStatusProvider) != null ||
        companion.voice.state == VoiceInputState.recording ||
        companion.voice.state == VoiceInputState.transcribing;

    Future<void> waitIdle() async {
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      while (DateTime.now().isBefore(deadline) && busy()) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }

    Future<void> round(String label, Uint8List pcm,
        {Future<void> Function()? during}) async {
      log('==== $label: page=${await pageState()}');
      await Future<void>.delayed(const Duration(seconds: 1));
      final messagesBefore = storage
          .getMessages(container.read(currentCharacterIdProvider)!)
          .length;
      await bridge.inject(pcm);
      marks.clear();
      roundStart = _clock.elapsedMilliseconds;
      if (during != null) await during();
      await waitIdle();
      final added = storage
              .getMessages(container.read(currentCharacterIdProvider)!)
              .length -
          messagesBefore;
      log('---- $label: ${marks.entries.map((e) => '${e.key} +${e.value}ms').join('，')}；'
          '新增消息 $added 条；结束时 voice=${companion.voice.state.name} '
          'status=${container.read(voiceStatusProvider)}');
    }

    await Future<void>.delayed(const Duration(seconds: 2));
    await round('前台', say1);

    await _showWindow(6);
    log('window minimized');
    await Future<void>.delayed(const Duration(seconds: 3));
    await round('最小化', say2);
    await Future<void>.delayed(const Duration(seconds: 20));
    await round('最小化 20 秒后', say4);

    // 她在想 / 在说的时候你插一句短话
    await round('最小化：她回复途中插一句“等一下”', say1, during: () async {
      await until(() => container.read(voiceStatusProvider) != null,
          timeout: const Duration(seconds: 20));
      log('she is busy (${container.read(voiceStatusProvider)}), injecting a short line');
      await bridge.inject(say3);
    });
    // 识别还没出结果时你接着说下一句
    await round('最小化：识别途中接着说下一句', say2, during: () async {
      await until(() => companion.voice.state == VoiceInputState.transcribing,
          timeout: const Duration(seconds: 20));
      log('still transcribing, injecting the next sentence');
      await bridge.inject(say4);
    });

    await _showWindow(9);
    log('window restored');
    await Future<void>.delayed(const Duration(seconds: 2));
    log('PASS');
  } catch (e, stack) {
    exitCode = 1;
    log('FAIL: $e\n$stack');
  } finally {
    debugPrint = original;
    bridge.close();
    try {
      await bridge.setTray(enabled: false);
      await bridge.micStop();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 300));
    try {
      await Hive.close();
      await temp.delete(recursive: true);
    } catch (_) {}
    exit(exitCode);
  }
}
