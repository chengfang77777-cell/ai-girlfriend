import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/data/preset_characters.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_mode.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

class FakeHost implements CompanionHost {
  final List<String> ahead = [];
  int speechWarmUps = 0;

  @override
  void prepareVoiceReply(String text) => ahead.add(text);

  @override
  void warmUpSpeech() => speechWarmUps++;

  bool busy = false;
  bool muted = false;
  bool speaking = false;
  bool typing = false;
  Character character = testCharacter;
  final delivered = <Message>[];
  final voiceTexts = <String>[];
  final notices = <String>[];
  int interruptions = 0;

  @override
  Character? get companionCharacter => character;
  @override
  bool get companionBusy => busy;
  @override
  bool get companionMuted => muted;
  @override
  bool get companionSpeaking => speaking;
  @override
  bool get companionUserTyping => typing;
  @override
  Future<void> deliverProactive(Message message) async =>
      delivered.add(message);
  @override
  Future<void> submitVoiceText(String text) async => voiceTexts.add(text);
  @override
  void interruptSpeech() => interruptions++;
  @override
  void showCompanionNotice(String message) => notices.add(message);
  final asides = <String>[];
  @override
  void sayAside(String line) => asides.add(line);
}

void main() {
  late FakeBridge bridge;
  late MemoryStorage storage;
  late FakeHost host;
  late DateTime now;
  late List<Map<String, dynamic>> bodies;
  late Map<String, dynamic> nextReply;
  late bool autoPlay;
  late CompanionController controller;

  /// 本条测试里创建的控制器；收尾时释放。
  CompanionController? live;

  /// 不为空时，模型的回复要等它完成才返回（用来模拟“还在等回复”）。
  Future<void>? gate;

  DeepSeekApi buildApi() => DeepSeekApi(
      apiKey: 'test',
      provider: LlmProvider.mimo,
      maxRetries: 1,
      client: MockClient((request) async {
        bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        final wait = gate;
        if (wait != null) await wait;
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {'content': jsonEncode(nextReply)}
                }
              ]
            })),
            200);
      }));

  /// [greetOnOpen]、[dailyMoments]：打开应用时的招呼、早安饭点晚安。这两样默认关着，
  /// 免得别的测试里走几轮就多出一句话；专门测它们的测试自己打开。
  /// [dailyLife]、[moods]：她的作息和心情（作息会让她在“上课时间”话少一些），也只在专门的测试里打开。
  Future<void> create(
      {CompanionSettings? settings,
      CompanionMode mode = CompanionMode.chat,
      bool greetOnOpen = false,
      bool dailyMoments = false,
      bool dailyLife = false,
      bool moods = false}) async {
    await (settings ??
            const CompanionSettings(
                proactiveMinSeconds: 480, proactiveMaxSeconds: 600))
        .copyWith(
            greetOnOpen: greetOnOpen,
            dailyMoments: dailyMoments,
            dailyLife: dailyLife,
            moods: moods)
        .save(storage);
    final api = buildApi();
    controller = CompanionController(
      bridge: bridge,
      storage: storage,
      apiOf: () => api,
      autoPlayOf: () => autoPlay,
      clock: () => now,
    )..host = host;
    live = controller;
    await controller.start();
    if (mode != CompanionMode.chat) await controller.setMode(mode);
  }

  /// 走一轮，并等后台的主动开口请求结束。
  Future<void> tick({Duration advance = Duration.zero}) async {
    now = now.add(advance);
    await controller.tickNow();
    for (var i = 0; i < 20 && controller.proactiveRunning; i++) {
      await pumpEventQueue();
    }
  }

  setUp(() {
    bridge = FakeBridge();
    storage = MemoryStorage();
    host = FakeHost();
    now = DateTime(2026, 11, 11, 15, 0);
    bodies = [];
    autoPlay = true;
    gate = null;
    nextReply = {
      'speak': true,
      'reply': '写了这么久，歇会儿？',
      'emotion': 'neutral',
      'action': 'talk'
    };
  });

  tearDown(() {
    live?.dispose();
    live = null;
  });

  test('没有启动时所有入口都是空操作', () async {
    controller = CompanionController(
        bridge: const NoopDesktopBridge(),
        storage: storage,
        apiOf: buildApi,
        autoPlayOf: () => true);
    live = controller;
    await controller.start();
    expect(controller.started, isFalse);
    final preparation = await controller.prepareChat('你看这个', 'c1');
    expect(preparation.context, isNull);
    expect(preparation.image, isNull);
    controller.afterReply(testCharacter);
    await controller.toggleMic();
    expect(bodies, isEmpty);
  });

  test('工作时同一个报错盯了几分钟：她轻轻说一句，起因里带着那个报错；短时间内不再插话', () async {
    await create(
        mode: CompanionMode.work,
        settings: const CompanionSettings(
            proactiveMinSeconds: 7200, proactiveMaxSeconds: 9000));
    bridge.workContext = const WorkContextSnapshot(
        focusedText: 'File "train.py", line 42\nRuntimeError: shapes do not match');
    for (var i = 0; i < 36; i++) {
      await tick(advance: const Duration(seconds: 5));
    }
    expect(host.delivered, isEmpty, reason: '才三分钟');
    for (var i = 0; i < 24; i++) {
      await tick(advance: const Duration(seconds: 5));
    }
    expect(host.delivered, hasLength(1));
    expect(
        bodies.where((b) => jsonEncode(b).contains('同一个报错我已经盯了好几分钟')).single
            .toString(),
        contains('RuntimeError: shapes'));
    expect(host.speechWarmUps, greaterThan(0), reason: '写这句话时语音连接已经在建');

    bridge.workContext =
        const WorkContextSnapshot(focusedText: 'epoch 1 finished, loss 0.31');
    for (var i = 0; i < 12; i++) {
      await tick(advance: const Duration(seconds: 5));
    }
    expect(host.delivered, hasLength(1), reason: '八分钟内只说一次');
  });

  test('工作时随口一句话用刚读过的窗口文字；问到屏幕才现场再读', () async {
    await create(mode: CompanionMode.work);
    bridge.workContext = const WorkContextSnapshot(
        focusedText: 'RuntimeError: shapes do not match at all');
    await tick(advance: const Duration(seconds: 5));
    final reads = bridge.workContextReads;
    final casual = await controller.prepareChat('有点困', testCharacter.id);
    expect(bridge.workContextReads, reads);
    expect(casual.context, contains('shapes do not match'));
    await controller.prepareChat('你看这个报错啥意思', testCharacter.id);
    expect(bridge.workContextReads, reads + 1);
  });

  test('先想着：带的情境和正式的一样，但不当作你说过话；“记住……”不提前想', () async {
    await create(mode: CompanionMode.work);
    await tick();
    await pumpEventQueue();
    final ahead = await controller.prepareAhead('有点困', testCharacter.id);
    final real = await controller.prepareChat('有点困', testCharacter.id);
    expect(ahead!.context, real.context);
    expect(await controller.prepareAhead('记住我不吃香菜', testCharacter.id), isNull);
  });

  test('启动时把按键说话键和托盘交给系统', () async {
    await create();
    expect(controller.started, isTrue);
    expect(bridge.pttKeys, [CompanionSettings.defaultPushToTalkKey]);
    expect(bridge.petModes, isEmpty);
  });

  test('全屏游戏在前台时藏起来，离开后回来', () async {
    await create(settings: const CompanionSettings(proactive: false));
    await tick();
    expect(bridge.visibility, isEmpty);

    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING', process: 'eldenring.exe', fullscreen: true);
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false]);
    expect(controller.windowHidden, isTrue);
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false], reason: '已经藏好了就不重复操作');

    bridge.foreground =
        const ForegroundInfo(title: 'a.dart', process: 'code.exe');
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false], reason: '切出来的第一下先不急着出现');
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false, true]);
    expect(controller.windowHidden, isFalse);
  });

  test('你自己最小化了：前台全屏也不藏，一直留在任务栏', () async {
    await create(settings: const CompanionSettings(proactive: false));
    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING',
        process: 'eldenring.exe',
        fullscreen: true,
        selfMinimized: true);
    await tick(advance: const Duration(seconds: 5));
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, isEmpty);
    expect(controller.windowHidden, isFalse);
    // 点托盘图标是想看她：从任务栏里还原，不是再藏一层
    await controller.toggleWindow();
    expect(bridge.visibility, [true]);
    expect(controller.windowHidden, isFalse);
    // 还原出来以后，挡着游戏了，照旧藏
    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING', process: 'eldenring.exe', fullscreen: true);
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [true, false]);
  });

  test('全屏写代码不算打游戏：不藏，也不当成你在玩', () async {
    await create(settings: const CompanionSettings(proactive: false));
    bridge.foreground = const ForegroundInfo(
        title: 'main.dart', process: 'antigravity.exe', fullscreen: true);
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, isEmpty);
    expect(controller.snapshot?.mode, ScreenMode.normal);
    // 自己标成游戏的还是按游戏
    await controller.updateSettings(
        controller.settings.copyWith(gameApps: ['antigravity.exe']));
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false]);
  });

  test('点叉收进托盘：记下是你收的，不会自己跑回来', () async {
    await create(settings: const CompanionSettings(proactive: false));
    expect(bridge.closeToTray, [true]);
    bridge.tray.add('closed');
    await Future<void>.delayed(Duration.zero);
    expect(controller.windowHidden, isTrue);
    await tick(advance: const Duration(seconds: 5));
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, isEmpty);
    bridge.tray.add('click');
    await Future<void>.delayed(Duration.zero);
    expect(bridge.visibility, [true]);
    await controller
        .updateSettings(controller.settings.copyWith(closeToTray: false));
    expect(bridge.closeToTray, [true, false]);
  });

  test('桌宠大小：托盘菜单选一档就生效，超出范围会收住，停下来才存盘', () async {
    await create(
        settings: const CompanionSettings(proactive: false, petMode: true));
    expect(controller.settings.petSizeCm, CompanionSettings.defaultPetSizeCm);
    expect(
        CompanionController.petSizes.values,
        everyElement(inInclusiveRange(
            CompanionSettings.minPetSizeCm, CompanionSettings.maxPetSizeCm)));
    bridge.tray.add('size:9.0');
    await Future<void>.delayed(Duration.zero);
    expect(controller.settings.petSizeCm, 9);
    await controller.resizePet(factor: 100);
    expect(controller.settings.petSizeCm, CompanionSettings.maxPetSizeCm);
    await controller.resizePet(cm: .1);
    expect(controller.settings.petSizeCm, CompanionSettings.minPetSizeCm);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(CompanionSettings.load(storage).petSizeCm,
        CompanionSettings.minPetSizeCm);
  });

  test('窗口被盖住、露出来：只通知界面，不算藏起来', () async {
    await create(settings: const CompanionSettings(proactive: false));
    bridge.covered.add(true);
    expect(controller.windowCovered, isTrue);
    expect(controller.windowHidden, isFalse);
    bridge.covered.add(false);
    expect(controller.windowCovered, isFalse);
  });

  test('左右 Ctrl 都行；打游戏时左 Ctrl 是下蹲，只认右边，打完换回来', () async {
    await create(settings: const CompanionSettings(proactive: false));
    expect(bridge.pttKeys, [CompanionSettings.eitherCtrl]);
    bridge.foreground = const ForegroundInfo(
        title: 'Apex', process: 'r5apex.exe', fullscreen: true);
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.pttKeys.last, CompanionSettings.rightCtrl);
    bridge.foreground =
        const ForegroundInfo(title: 'a.dart', process: 'code.exe');
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.pttKeys.last, CompanionSettings.eitherCtrl);
    expect(await controller.setMode(CompanionMode.game), isTrue);
    expect(bridge.pttKeys.last, CompanionSettings.rightCtrl);
    expect(controller.talkKeyName, '右 Ctrl');
    // 选了别的键：打不打游戏都是它
    await controller
        .updateSettings(controller.settings.copyWith(pushToTalkKey: 0x77));
    expect(bridge.pttKeys.last, 0x77);
  });

  test('原来默认的右 Ctrl 只换一次；后来自己选右 Ctrl 就一直是右 Ctrl', () async {
    final store = MemoryStorage();
    await store.setSetting('companion_ptt_key', CompanionSettings.rightCtrl);
    await CompanionSettings.adoptEitherCtrlOnce(store);
    expect(CompanionSettings.load(store).pushToTalkKey,
        CompanionSettings.eitherCtrl);
    await CompanionSettings.load(store)
        .copyWith(pushToTalkKey: CompanionSettings.rightCtrl)
        .save(store);
    await CompanionSettings.adoptEitherCtrlOnce(store);
    expect(CompanionSettings.load(store).pushToTalkKey,
        CompanionSettings.rightCtrl);
    final other = MemoryStorage();
    await other.setSetting('companion_ptt_key', 0x77);
    await CompanionSettings.adoptEitherCtrlOnce(other);
    expect(CompanionSettings.load(other).pushToTalkKey, 0x77);
  });

  test('点叉、天气声的设置存得住', () async {
    final store = MemoryStorage();
    expect(CompanionSettings.load(store).closeToTray, isTrue);
    expect(CompanionSettings.load(store).weatherSound, isTrue);
    await const CompanionSettings(
            closeToTray: false, weatherSound: false, weatherVolume: .2)
        .save(store);
    final loaded = CompanionSettings.load(store);
    expect(loaded.closeToTray, isFalse);
    expect(loaded.weatherSound, isFalse);
    expect(loaded.weatherVolume, .2);
  });

  test('关掉“全屏时藏起来”后不再隐藏', () async {
    await create(
        settings: const CompanionSettings(
            proactive: false, hideInFullscreen: false));
    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING', process: 'eldenring.exe', fullscreen: true);
    await tick();
    expect(bridge.visibility, isEmpty);
  });

  test('关掉“全屏时藏起来”后，游戏陪伴也不藏；中途打开再藏，关掉就回来', () async {
    await create(
        settings: const CompanionSettings(
            proactive: false, hideInFullscreen: false));
    expect(await controller.setMode(CompanionMode.game), isTrue);
    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING', process: 'eldenring.exe', fullscreen: true);
    await tick(advance: const Duration(seconds: 5));
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, isEmpty);
    expect(controller.windowHidden, isFalse);
    expect(host.notices.where((n) => n.contains('藏')), isEmpty);
    expect(controller.yieldToGame, isTrue, reason: '她还显示着：画面少画一半');

    await controller.updateSettings(
        controller.settings.copyWith(hideInFullscreen: true));
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false]);

    await controller.updateSettings(
        controller.settings.copyWith(hideInFullscreen: false));
    expect(bridge.visibility, [false, true]);
    expect(controller.windowHidden, isFalse);
  });

  test('游戏里你自己把她叫出来，这一段不再自动藏回去', () async {
    await create(settings: const CompanionSettings(proactive: false));
    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING', process: 'eldenring.exe', fullscreen: true);
    await tick();
    await controller.toggleWindow();
    expect(bridge.visibility, [false, true]);
    await tick(advance: const Duration(seconds: 5));
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false, true]);
  });

  test('沉默够久后她看着屏幕主动开口，并记入聊天记录', () async {
    await create(mode: CompanionMode.work);
    await tick();
    expect(host.delivered, isEmpty, reason: '刚启动先安静');

    // 工作陪伴里她话最少：十几分钟不够，半小时才开口
    await tick(advance: const Duration(minutes: 12));
    expect(host.delivered, isEmpty);
    await tick(advance: const Duration(minutes: 18));
    expect(host.delivered, hasLength(1));
    final message = host.delivered.single;
    expect(message.content, '写了这么久，歇会儿？');
    expect(message.role, 'assistant');
    expect(message.id, endsWith('_ai_pro'));
    expect(storage.messages.single.id, message.id);

    final proactive = bodies.lastWhere((body) => (body['messages'] as List)
        .any((m) => m['content'] is String &&
            (m['content'] as String).contains('主动开口')));
    final brief = (proactive['messages'] as List)[1]['content'] as String;
    expect(brief, contains('11月11日'));
    expect(brief, contains('VS Code'));
    final last = (proactive['messages'] as List).last['content'] as List;
    expect(last.first['type'], 'image_url', reason: '开口前看了一眼屏幕');

    // 刚说完不会马上再说
    final requests = bodies.length;
    await tick(advance: const Duration(seconds: 5));
    await tick(advance: const Duration(minutes: 2));
    expect(host.delivered, hasLength(1));
    expect(
        bodies
            .skip(requests)
            .where((b) => b.containsKey('response_format'))
            .length,
        0);
  });

  test('她自己决定不说时什么都不发生', () async {
    nextReply = {'speak': false, 'reply': ''};
    await create();
    await tick(advance: const Duration(minutes: 15));
    expect(bodies, hasLength(1));
    expect(host.delivered, isEmpty);
    expect(storage.messages, isEmpty);
    // 半个间隔内不再问她
    await tick(advance: const Duration(minutes: 1));
    expect(bodies, hasLength(1));
  });

  test('你正在打字时她不插话；打完没发、停下来一阵之后才开口', () async {
    await create();
    host.typing = true;
    await tick(advance: const Duration(minutes: 15));
    expect(bodies, isEmpty);
    expect(host.delivered, isEmpty);
    host.typing = false;
    await tick(advance: const Duration(seconds: 5));
    expect(host.delivered, hasLength(1));
  });

  test('等模型回话的那一两秒里你开始打字，这句就不说了', () async {
    final release = Completer<void>();
    gate = release.future;
    await create();
    now = now.add(const Duration(minutes: 15));
    await controller.tickNow();
    expect(controller.proactiveRunning, isTrue);
    host.typing = true;
    release.complete();
    for (var i = 0; i < 20 && controller.proactiveRunning; i++) {
      await pumpEventQueue();
    }
    expect(host.delivered, isEmpty);
    expect(storage.messages, isEmpty);
  });

  test('你正忙、被要求安静、暂停、关掉主动搭话时都不开口', () async {
    await create();
    host.busy = true;
    await tick(advance: const Duration(minutes: 15));
    host
      ..busy = false
      ..muted = true;
    await tick(advance: const Duration(seconds: 5));
    host.muted = false;
    await controller
        .updateSettings(controller.settings.copyWith(paused: true));
    await tick(advance: const Duration(seconds: 5));
    await controller.updateSettings(
        controller.settings.copyWith(paused: false, proactive: false));
    await tick(advance: const Duration(seconds: 5));
    expect(bodies, isEmpty);
    expect(host.delivered, isEmpty);
  });

  test('藏起来又关了自动朗读时不开口（没人听得到）', () async {
    autoPlay = false;
    await create();
    bridge.foreground = const ForegroundInfo(
        title: 'ELDEN RING', process: 'eldenring.exe', fullscreen: true);
    await tick(advance: const Duration(minutes: 15));
    expect(controller.windowHidden, isTrue);
    expect(bodies, isEmpty);

    autoPlay = true;
    await tick(advance: const Duration(seconds: 5));
    expect(host.delivered, hasLength(1), reason: '游戏里只用声音陪着');
    final brief =
        (bodies.single['messages'] as List)[1]['content'] as String;
    // 普通聊天下屏幕上的事不进提示词：只说她没出现在屏幕上
    expect(brief, isNot(contains('打游戏')));
    expect(brief, isNot(contains('ELDEN')));
    expect(brief, contains('没有出现在屏幕上'));
  });

  test('普通聊天：全程不截图，窗口标题和应用名都不进提示词', () async {
    await create();
    expect(controller.mode, CompanionMode.chat);
    expect(controller.watchingScreen, isFalse);
    await tick();
    await tick(advance: const Duration(minutes: 15));
    expect(host.delivered, hasLength(1));
    final preparation = await controller.prepareChat('你看这个报错', 'c1');
    expect(preparation.image, isNull);
    expect(preparation.context, isNot(contains('VS Code')));
    expect(preparation.context, isNot(contains('main.dart')));
    expect(bridge.captures, 0);
    for (final body in bodies) {
      expect(jsonEncode(body), isNot(contains('image_url')));
      expect(jsonEncode(body), isNot(contains('main.dart')));
    }
  });

  test('游戏陪伴：三秒后藏起来，每句话都带画面；退出后回来', () async {
    await create(settings: const CompanionSettings());
    expect(await controller.setMode(CompanionMode.game), isTrue);
    expect(controller.watchingScreen, isTrue);
    expect(bridge.visibility, isEmpty, reason: '先留三秒给提示');
    bridge.foreground =
        const ForegroundInfo(title: '峡谷', process: 'game.exe');
    await tick(advance: const Duration(seconds: 5));
    expect(bridge.visibility, [false], reason: '窗口化的游戏也藏');
    expect(controller.windowHidden, isTrue);
    expect(bridge.captures, greaterThan(0));

    // 没适配的游戏按剧情类：安静几分钟才开口，但不因为没被搭理就退避
    await tick(advance: const Duration(minutes: 4));
    expect(host.delivered, hasLength(1));
    final proactive = bodies.last['messages'] as List;
    expect(proactive[1]['content'], contains('游戏陪伴'));
    expect(proactive[1]['content'], contains('没有出现在屏幕上'));
    expect((proactive.last['content'] as List).first['type'], 'image_url');
    await tick(advance: const Duration(minutes: 4));
    expect(host.delivered, hasLength(2));

    // 打游戏时说的话不用带“你看”也附截图
    final preparation = await controller.prepareChat('帮我报个点', 'c1');
    expect(preparation.image, isNotNull);

    // 退出：窗口回来，看过的屏幕内容清掉，之后不再截图
    expect(await controller.setMode(CompanionMode.chat), isTrue);
    expect(bridge.visibility, [false, true]);
    expect(controller.journal.render(now), isEmpty);
    final before = bridge.captures;
    await tick(advance: const Duration(minutes: 5));
    expect(bridge.captures, before);
  });

  group('语言模型和识图模型分开', () {
    late List<Map<String, dynamic>> visionBodies;
    late String visionNote;

    /// 语言模型用 DeepSeek，识图模型用豆包 2.1-lite：截图只该发给后者（关闭单跳极速直看）。
    Future<void> createSplit({CompanionSettings? settings}) async {
      await (settings ?? const CompanionSettings(proactive: false))
          .copyWith(directGameVision: false)
          .save(storage);
      final chatApi = buildApi();
      final visionApi = DeepSeekApi(
          apiKey: 'vision-key',
          provider: LlmProvider.arkLite,
          maxRetries: 1,
          client: MockClient((request) async {
            visionBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'choices': [
                    {
                      'message': {'content': visionNote}
                    }
                  ]
                })),
                200);
          }));
      controller = CompanionController(
        bridge: bridge,
        storage: storage,
        apiOf: () => chatApi,
        visionOf: () => visionApi,
        autoPlayOf: () => autoPlay,
        clock: () => now,
      )..host = host;
      live = controller;
      await controller.start();
    }

    bool hasImage(Map<String, dynamic> body) =>
        (body['messages'] as List).any((m) => m['content'] is List);

    setUp(() {
      visionBodies = [];
      visionNote = '在打 Dota 2，莉娜 9 级，刚拿下双杀。';
    });

    test('定时截图只发给识图模型，写成的记录进了给语言模型的情境里', () async {
      await createSplit();
      expect(await controller.setMode(CompanionMode.game), isTrue);
      await pumpEventQueue();
      expect(bridge.captures, 1);
      expect(visionBodies.single['model'], 'doubao-seed-2-1-lite-260915');
      expect(hasImage(visionBodies.single), isTrue);
      expect(bodies, isEmpty);
      expect(controller.buildSituation('c1'), contains('刚拿下双杀'));
    });

    test('聊天时不把截图给语言模型：问到屏幕时识图模型带着原话看高清图，随口一句刚看过就不重复看',
        () async {
      await createSplit();
      await controller.setMode(CompanionMode.game);
      await pumpEventQueue();
      expect(visionBodies.length, 1);

      now = now.add(const Duration(seconds: 10));
      visionNote = '右下角小地图上，敌方冥魂大帝在中路河道，血量不到三成；比分 2:0。';
      final preparation = await controller.prepareChat('右下角小地图上那个敌人是谁', 'c1');
      expect(preparation.image, isNull);
      expect(visionBodies.length, 2);
      // 识图模型拿到的是你的原话，截的是高清图
      final asked = ((visionBodies.last['messages'] as List).last['content']
          as List)[1]['text'] as String;
      expect(asked, contains('「右下角小地图上那个敌人是谁」'));
      expect(asked, contains('不超过300字'));
      expect(bridge.captureRequests.last.maxWidth, ScreenSense.fineMaxWidth);
      expect(bridge.captureRequests.last.maxPixels,
          LlmProvider.arkLite.fineCapturePixels);
      // 回答原样交给语言模型，不截短，并允许她多说几句
      expect(preparation.context, contains('你刚仔细看了屏幕'));
      expect(preparation.context, contains(visionNote));
      expect(preparation.context, contains('150字以内'));

      // 随口一句（没指屏幕）：刚看过就直接用记录
      now = now.add(const Duration(seconds: 1));
      final casual = await controller.prepareChat('冲冲冲', 'c1');
      expect(visionBodies.length, 2);
      expect(casual.context, isNot(contains('你刚仔细看了屏幕')));
      expect(bodies, isEmpty);
    });

    test('仔细看的时候识图模型没回话，就让她老实说没看清', () async {
      await createSplit();
      await controller.setMode(CompanionMode.work);
      await pumpEventQueue();
      visionNote = '';
      final preparation = await controller.prepareChat('这行报错写的什么', 'c1');
      expect(preparation.context, contains('你这次没看清'));
    });

    test('两个模型选的是同一个时，聊天直接带截图（和以前一样）', () async {
      await create(
          settings: const CompanionSettings(proactive: false),
          mode: CompanionMode.game);
      await pumpEventQueue();
      final preparation = await controller.prepareChat('这把怎么样', 'c1');
      expect(preparation.image, isNotNull);
    });

    test('截图间隔按设置来：设成 5 秒就 5 秒看一次，默认 20 秒时不会提前看', () async {
      Future<int> shotsAfterFiveSeconds(CompanionSettings settings) async {
        live?.dispose();
        visionBodies = [];
        bridge = FakeBridge();
        await createSplit(settings: settings);
        await controller.setMode(CompanionMode.game);
        await pumpEventQueue();
        expect(visionBodies.length, 1);
        // 画面变了才值得再看
        bridge.thumb = Uint8List(256)..fillRange(0, 256, 200);
        now = now.add(const Duration(seconds: 5));
        await controller.tickNow();
        await pumpEventQueue();
        return visionBodies.length;
      }

      expect(
          await shotsAfterFiveSeconds(const CompanionSettings(
              proactive: false, gameShotSeconds: 5)),
          2);
      expect(controller.shotInterval, const Duration(seconds: 5));
      expect(
          await shotsAfterFiveSeconds(
              const CompanionSettings(proactive: false)),
          1);
      expect(controller.shotInterval, const Duration(seconds: 20));
    });

    test('截图间隔限制在 3~300 秒，并且存得住', () async {
      const settings = CompanionSettings(
          workShotSeconds: 45, gameShotSeconds: 8, watchShotSeconds: 12);
      await settings.save(storage);
      final loaded = CompanionSettings.load(storage);
      expect(loaded.workShotSeconds, 45);
      expect(loaded.gameShotSeconds, 8);
      expect(loaded.watchShotSeconds, 12);
      expect(loaded.copyWith(gameShotSeconds: 1).gameShotSeconds, 3);
      expect(loaded.copyWith(watchShotSeconds: 9999).watchShotSeconds, 300);
      expect(loaded.copyWith(workShotSeconds: 9999).workShotSeconds, 300);

      await createSplit(settings: loaded);
      await controller.setMode(CompanionMode.watch);
      expect(controller.shotInterval, const Duration(seconds: 12));
      await controller.updateSettings(loaded.copyWith(watchShotSeconds: 30));
      expect(controller.shotInterval, const Duration(seconds: 30));
    });
  });

  test('没有可用的识图模型时进不了陪伴模式，并给出提示', () async {
    if (live != null) live!.dispose();
    final api = DeepSeekApi(
        apiKey: 'test',
        provider: LlmProvider.deepseek,
        maxRetries: 1,
        client: MockClient((_) async => http.Response('{}', 500)));
    controller = CompanionController(
        bridge: bridge,
        storage: storage,
        apiOf: () => api,
        // 识图模型没填密钥
        visionOf: () => null,
        autoPlayOf: () => true,
        clock: () => now)
      ..host = host;
    live = controller;
    await controller.start();
    expect(await controller.setMode(CompanionMode.work), isFalse);
    expect(controller.mode, CompanionMode.chat);
    expect(host.notices.single, contains('识图模型'));
    await controller.tickNow();
    expect(bridge.captures, 0);
  });

  test('等模型回复的时候你先开口了，她那句就作废', () async {
    await create();
    final release = Completer<void>();
    gate = release.future;
    now = now.add(const Duration(minutes: 15));
    await controller.tickNow();
    await pumpEventQueue();
    expect(controller.proactiveRunning, isTrue, reason: '请求已发出，还在等回复');
    expect(bodies, hasLength(1));

    // 回复到达之前，用户发来一条消息
    now = now.add(const Duration(seconds: 1));
    await controller.prepareChat('在吗', 'c1');
    release.complete();
    for (var i = 0; i < 20 && controller.proactiveRunning; i++) {
      await pumpEventQueue();
    }
    expect(controller.proactiveRunning, isFalse);
    expect(host.delivered, isEmpty);
    expect(storage.messages, isEmpty);
  });

  test('聊天前带上此刻的情况；指着屏幕说话时附上截图', () async {
    await create(mode: CompanionMode.work);
    storage.values['companion_memory_v1:c1'] = {
      'summary': '他在给女朋友做桌宠。',
      'facts': ['喜欢晚上写代码'],
      'diary': <String, String>{},
      'cursor': 0
    };
    await tick();
    await pumpEventQueue();
    final captures = bridge.captures;

    final plain = await controller.prepareChat('晚上吃什么好', 'c1');
    expect(plain.image, isNull);
    expect(plain.context, contains('星期三'));
    expect(plain.context, contains('VS Code'));
    expect(plain.context, contains('他在给女朋友做桌宠。'));
    expect(bridge.captures, captures);

    final pointing = await controller.prepareChat('你看这个报错什么意思', 'c1');
    expect(pointing.image, isNotNull);
    expect(bridge.captures, captures + 1);
    // 问到屏幕：截高清图，按模型会看的像素上限截，并告诉她这次要看准、可以多说
    expect(bridge.captureRequests.last.maxWidth, ScreenSense.fineMaxWidth);
    expect(bridge.captureRequests.last.maxPixels,
        LlmProvider.mimo.fineCapturePixels);
    expect(pointing.context, contains('这句话在问屏幕'));
    expect(plain.context, isNot(contains('这句话在问屏幕')));
  });

  test('游戏陪伴里随口一句也带截图：看得清的整张画面，不走“在问屏幕”那套', () async {
    await create(
        settings: const CompanionSettings(proactive: false),
        mode: CompanionMode.game);
    await pumpEventQueue();
    final preparation = await controller.prepareChat('冲冲冲', 'c1');
    expect(preparation.image, isNotNull);
    expect(bridge.captureRequests.last.maxWidth, 1600);
    expect(preparation.context, isNot(contains('这句话在问屏幕')));
  });

  test('退出游戏陪伴后：告诉她看不到屏幕、上次说话隔了多久', () async {
    await create(
        settings: const CompanionSettings(proactive: false),
        mode: CompanionMode.game);
    await pumpEventQueue();
    expect(controller.buildSituation('c1'),
        isNot(contains(CompanionController.notWatchingNote)));

    await controller.setMode(CompanionMode.chat);
    storage.messages.add(Message(
        id: 'old',
        characterId: 'c1',
        role: 'assistant',
        content: '5比10了，这枪架得还挺稳',
        timestamp: now.subtract(const Duration(hours: 4, minutes: 5))));
    final situation = controller.buildSituation('c1');
    expect(situation, contains(CompanionController.notWatchingNote));
    expect(situation, contains('我们上一次说话是约4小时前'));

    // 刚说过话就不提隔了多久
    storage.messages.add(Message(
        id: 'new',
        characterId: 'c1',
        role: 'user',
        content: '在吗',
        timestamp: now.subtract(const Duration(minutes: 2))));
    expect(controller.buildSituation('c1'), isNot(contains('上一次说话')));
  });

  test('没开看屏幕时不截图，关掉记忆时不带记忆', () async {
    await create(settings: const CompanionSettings(memory: false));
    storage.values['companion_memory_v1:c1'] = {
      'summary': '不该出现的摘要',
      'facts': <String>[],
      'diary': <String, String>{},
      'cursor': 0
    };
    await tick();
    final preparation = await controller.prepareChat('你看这个', 'c1');
    expect(preparation.image, isNull);
    expect(preparation.context, isNot(contains('不该出现的摘要')));
    expect(bridge.captures, 0);
  });

  test('切换桌宠小窗、改按键说话键会应用到系统并保存', () async {
    await create();
    await controller.updateSettings(
        controller.settings.copyWith(petMode: true, pushToTalkKey: 0x77));
    expect(bridge.petModes, [true]);
    expect(bridge.pttKeys.last, 0x77);
    expect(CompanionSettings.load(storage).petMode, isTrue);
    expect(CompanionSettings.load(storage).pushToTalkKey, 0x77);
    await controller
        .updateSettings(controller.settings.copyWith(petMode: false));
    expect(bridge.petModes, [true, false]);
  });

  test('语音：识别出的话交给主页，开口时打断她', () async {
    storage.values['mimo_api_key'] = 'key';
    await create();
    await controller.toggleMic();
    expect(host.interruptions, 1);
    await controller.toggleMic();
    // 没录到声音：不发请求、不报错
    expect(host.voiceTexts, isEmpty);
    expect(host.notices, isEmpty);
  });

  /// 一次请求里发给模型的全部文字。
  String promptOf(Map<String, dynamic> body) => (body['messages'] as List)
      .map((m) => m['content'] is String ? m['content'] as String : '')
      .join('\n');

  test('打开应用几秒后她先打招呼：第一次见面要自我介绍，早上带一句早安', () async {
    now = DateTime(2026, 11, 11, 8, 0);
    nextReply = {
      'speak': true,
      'reply': '早呀，我是小夏。',
      'emotion': 'happy',
      'action': 'greeting'
    };
    await create(greetOnOpen: true, dailyMoments: true);
    await tick();
    expect(host.delivered, isEmpty, reason: '先等她挥完手');
    await tick(advance: const Duration(seconds: 10));
    expect(host.delivered.single.content, '早呀，我是小夏。');
    final prompt = promptOf(bodies.last);
    expect(prompt, contains('我刚打开应用'));
    expect(prompt, contains('第一次见面'));
    expect(prompt, contains('带一句早安'));
    expect(prompt, contains('speak 填 true'));
    expect(prompt, isNot(contains('就不说话')));

    // 招呼里带过早安了：这个早上不再单独说一次
    expect(storage.values['companion_daily_v1'], {'morning': '2026-11-11'});
    await tick(advance: const Duration(minutes: 5));
    expect(host.delivered, hasLength(1));
  });

  test('刚关掉又打开不再打招呼', () async {
    storage.messages.add(Message(
        id: 'old',
        characterId: 'c1',
        role: 'assistant',
        content: '那我等你回来',
        timestamp: now.subtract(const Duration(minutes: 3))));
    await create(greetOnOpen: true);
    await tick(advance: const Duration(seconds: 10));
    await tick(advance: const Duration(seconds: 10));
    expect(host.delivered, isEmpty);
    expect(bodies, isEmpty, reason: '连模型都不用问');
  });

  test('隔了一天再打开：告诉她隔了多久，可以说想你了', () async {
    storage.messages.add(Message(
        id: 'old',
        characterId: 'c1',
        role: 'user',
        content: '我去睡了',
        timestamp: now.subtract(const Duration(hours: 26))));
    await create(greetOnOpen: true);
    await tick(advance: const Duration(seconds: 10));
    expect(host.delivered, hasLength(1));
    final prompt = promptOf(bodies.last);
    expect(prompt, contains('我们上一次说话是约1天前'));
    expect(prompt, contains('想我了'));
    expect(prompt, isNot(contains('第一次见面')));
  });

  test('打开应用后你先说了话，她就不用再打招呼；关掉开关也不打', () async {
    await create(greetOnOpen: true);
    await controller.prepareChat('我回来了', 'c1');
    await tick(advance: const Duration(seconds: 10));
    await tick(advance: const Duration(seconds: 50));
    expect(host.delivered, isEmpty);

    live?.dispose();
    await create();
    await tick(advance: const Duration(seconds: 10));
    expect(host.delivered, isEmpty);
  });

  test('午饭时间问一句：一天只问一次，重启也不重复', () async {
    now = DateTime(2026, 11, 11, 11, 30);
    nextReply = {
      'speak': true,
      'reply': '该吃午饭啦，今天吃什么？',
      'emotion': 'neutral',
      'action': 'talk'
    };
    await create(dailyMoments: true);
    await tick(advance: const Duration(minutes: 5));
    expect(host.delivered, isEmpty, reason: '11:35 还没到饭点');
    await tick(advance: const Duration(minutes: 10));
    expect(host.delivered.single.content, '该吃午饭啦，今天吃什么？');
    expect(promptOf(bodies.last), contains('到午饭时间了'));
    expect((storage.values['companion_daily_v1'] as Map)['lunch'], '2026-11-11');

    await tick(advance: const Duration(minutes: 5));
    expect(host.delivered, hasLength(1));

    // 重启应用：今天的午饭已经问过了
    live?.dispose();
    host.delivered.clear();
    final asked = bodies.length;
    await create(dailyMoments: true);
    await tick(advance: const Duration(minutes: 3));
    expect(host.delivered, isEmpty);
    expect(bodies.length, asked);
  });

  test('饭点打开应用：招呼里顺口问吃饭，这一顿不再单独问', () async {
    now = DateTime(2026, 11, 11, 12, 10);
    await create(greetOnOpen: true, dailyMoments: true);
    await tick(advance: const Duration(seconds: 10));
    expect(host.delivered, hasLength(1));
    expect(promptOf(bodies.last), contains('正是午饭时间'));
    await tick(advance: const Duration(minutes: 3));
    await tick(advance: const Duration(minutes: 3));
    expect(host.delivered, hasLength(1));
  });

  test('没开“早安、饭点、晚安”时，饭点不多说话', () async {
    now = DateTime(2026, 11, 11, 11, 45);
    await create();
    await tick(advance: const Duration(minutes: 3));
    expect(host.delivered, isEmpty);
  });

  test('你说过的事到时候了：她主动问结果，问过就不再问', () async {
    now = DateTime(2026, 11, 11, 19, 30);
    storage.values['companion_memory_v1:c1'] = {
      'events': [
        {'id': 'e1', 'text': '面试', 'date': '2026-11-11', 'part': 'afternoon'}
      ]
    };
    nextReply = {
      'speak': true,
      'reply': '下午的面试怎么样呀？',
      'emotion': 'neutral',
      'action': 'talk'
    };
    await create();
    await tick(advance: const Duration(minutes: 2));
    expect(host.delivered.single.content, '下午的面试怎么样呀？');
    final prompt = promptOf(bodies.last);
    expect(prompt, contains('=== 我说过要发生的事 ==='));
    expect(prompt, contains('今天下午：面试（已经过去了，你还没问过我结果）'));
    expect(prompt, contains('我之前跟你说过「面试」'));
    expect(prompt, contains('问问我结果'));
    expect(controller.memory.load('c1').events.single.askedMs, greaterThan(0));

    await tick(advance: const Duration(minutes: 3));
    await tick(advance: const Duration(minutes: 3));
    expect(host.delivered, hasLength(1));
  });

  test('你说“记住……”当场记下，并告诉她已经记下了；关掉记忆就不记', () async {
    await create();
    final preparation =
        await controller.prepareChat('帮我记住我对花生过敏', 'c1');
    expect(preparation.context, contains('我让你记住一件事'));
    expect(preparation.context, contains('「我对花生过敏」'));
    final fact = controller.memory.load('c1').facts.single;
    expect(fact.text, '我对花生过敏');
    expect(fact.pinned, isTrue);
    // 平常的话不会被当成要记的
    final plain = await controller.prepareChat('今天好累', 'c1');
    expect(plain.context, isNot(contains('我让你记住一件事')));

    await controller.updateSettings(
        controller.settings.copyWith(memory: false));
    await controller.prepareChat('记住我喜欢蓝色', 'c1');
    expect(controller.memory.load('c1').facts, hasLength(1));
  });

  test('你提到将来的事，她回完之后记进日程，之后的情境里一直带着', () async {
    await create();
    storage.messages.addAll([
      Message(
          id: 'u1',
          characterId: 'c1',
          role: 'user',
          content: '我周五下午要去面试',
          timestamp: now),
      Message(
          id: 'a1',
          characterId: 'c1',
          role: 'assistant',
          content: '那我给你加油',
          timestamp: now.add(const Duration(seconds: 2))),
    ]);
    nextReply = {
      'events': [
        {'what': '面试', 'date': '2026-11-13', 'part': 'afternoon'}
      ]
    };
    controller.afterReply(testCharacter);
    await pumpEventQueue(times: 30);
    expect(promptOf(bodies.single), contains('我说：我周五下午要去面试'));
    expect(controller.memory.load('c1').events.single.text, '面试');
    expect(controller.buildSituation('c1'),
        contains('- 后天下午（11月13日 周五）：面试'));

    // 没提到将来的时间的话，不为它多发一次请求
    storage.messages.addAll([
      Message(
          id: 'u2',
          characterId: 'c1',
          role: 'user',
          content: '有点紧张',
          timestamp: now.add(const Duration(seconds: 5))),
      Message(
          id: 'a2',
          characterId: 'c1',
          role: 'assistant',
          content: '别怕',
          timestamp: now.add(const Duration(seconds: 7))),
    ]);
    controller.afterReply(testCharacter);
    await pumpEventQueue(times: 30);
    expect(bodies, hasLength(1));
  });

  test('摸头、戳脸：她回一句；二十秒内再碰只有画面上的反应；她正忙或关了开关时不回', () async {
    nextReply = {
      'speak': true,
      'reply': '唔…头发要乱啦',
      'emotion': 'shy',
      'action': 'talk'
    };
    await create();
    await controller.reactToTouch('pat', 1);
    expect(host.delivered.single.content, '唔…头发要乱啦');
    expect(host.delivered.single.emotion, 'shy');
    var prompt = promptOf(bodies.last);
    expect(prompt, contains('我刚刚跟你互动了一下'));
    expect(prompt, contains('我刚刚伸手摸了摸你的头'));
    expect(prompt, contains('speak 填 true'));
    expect(prompt, isNot(contains('主动开口的时机')));

    await controller.reactToTouch('poke', 2);
    expect(host.delivered, hasLength(1), reason: '刚回过，这一下只有表情');

    now = now.add(const Duration(seconds: 30));
    await controller.reactToTouch('poke', 4);
    expect(host.delivered, hasLength(2));
    prompt = promptOf(bodies.last);
    expect(prompt, contains('我连着戳了你的脸好几下'));

    now = now.add(const Duration(seconds: 30));
    host.busy = true;
    await controller.reactToTouch('pat', 1);
    host.busy = false;
    await controller.reactToTouch('hug', 1);
    await controller.updateSettings(
        controller.settings.copyWith(touchReplies: false));
    await controller.reactToTouch('pat', 1);
    expect(host.delivered, hasLength(2));
  });

  test('点桌上的东西：说的和她正做的事有关，不带别的动作打断她；认不出来的不说话', () async {
    nextReply = {
      'speak': true,
      'reply': '它今天可黏人了',
      'emotion': 'happy',
      'action': 'nod'
    };
    await create();
    await controller.reactToTouch('use', 1, deed: 'sit_pet');
    expect(host.delivered.single.content, '它今天可黏人了');
    expect(host.delivered.single.action, 'talk');
    expect(promptOf(bodies.last), contains('你就伸手去摸它了'));
    now = now.add(const Duration(seconds: 30));
    await controller.reactToTouch('use', 1, deed: 'sit_nothing');
    await controller.reactToTouch('use', 1);
    expect(host.delivered, hasLength(1));
  });

  test('她的作息：此刻在做什么写进情境；按作息在睡觉时不随便开口', () async {
    await create(dailyLife: true); // 周三 15:00
    final situation = controller.buildSituation('c1');
    expect(situation, contains('你今天的生活'));
    expect(situation, contains('现在你在：下午接着忙'));
    expect(situation, contains('以人设为准'), reason: '自定义角色用的是笼统的作息');
    live?.dispose();

    now = DateTime(2026, 11, 12, 3, 0);
    await create(dailyLife: true);
    expect(controller.buildSituation('c1'), contains('这个点你本来已经睡了'));
    await tick(advance: const Duration(minutes: 40));
    expect(host.delivered, isEmpty, reason: '按作息她在睡觉，不自己找你说话');
    live?.dispose();

    // 关掉作息：深夜照常会提醒你早点睡
    await create();
    await tick(advance: const Duration(minutes: 40));
    expect(host.delivered, hasLength(1));
  });

  test('她的心情：被凶了生一阵气、下一句不笑；道歉会消气；摸摸头开心一点；隔久了自己平复', () async {
    await create(moods: true);
    storage.messages.addAll([
      Message(
          id: 'u1',
          characterId: 'c1',
          role: 'user',
          content: '闭嘴，烦死了',
          timestamp: now),
      Message(
          id: 'a1',
          characterId: 'c1',
          role: 'assistant',
          content: '……行，我不说了。',
          emotion: 'angry',
          timestamp: now.add(const Duration(seconds: 2))),
    ]);
    controller.afterReply(testCharacter);
    await pumpEventQueue(times: 10);
    expect(controller.buildSituation('c1'), contains('你现在还在生我的气'));
    expect(controller.moodOf('c1')!.tone, 'angry');
    expect(controller.moodEmotion('c1', 'happy', '在干嘛'), 'neutral',
        reason: '被凶完下一句不会笑着回');
    expect(controller.moodEmotion('c1', 'happy', '对不起嘛，我错了'), 'happy');
    final closeness = controller.moodOf('c1')!.closeness;

    storage.messages.addAll([
      Message(
          id: 'u2',
          characterId: 'c1',
          role: 'user',
          content: '对不起，我刚才不该凶你',
          timestamp: now.add(const Duration(seconds: 30))),
      Message(
          id: 'a2',
          characterId: 'c1',
          role: 'assistant',
          content: '哼，知道错就好。',
          emotion: 'shy',
          timestamp: now.add(const Duration(seconds: 32))),
    ]);
    controller.afterReply(testCharacter);
    await pumpEventQueue(times: 10);
    expect(controller.buildSituation('c1'), isNot(contains('还在生我的气')));
    expect(controller.moodOf('c1')!.closeness, greaterThan(closeness - 2.01));

    final before = controller.moodOf('c1')!.valence;
    await controller.reactToTouch('pat', 1);
    await pumpEventQueue(times: 10);
    expect(controller.moodOf('c1')!.valence, greaterThan(before));

    now = now.add(const Duration(hours: 3));
    expect(controller.moodOf('c1')!.tone, '');
    expect(controller.buildSituation('c1'), contains('你们的亲密度'));
  });

  test('游戏陪伴开着开放麦时，告诉她喊她名字才是在跟她说', () async {
    await create(
        settings: const CompanionSettings(proactive: false, openMic: true),
        mode: CompanionMode.game);
    expect(controller.buildSituation('c1'), contains('喊你「小夏」'));
    await controller.updateSettings(
        controller.settings.copyWith(gameNeedsName: false));
    expect(controller.buildSituation('c1'), isNot(contains('喊你「小夏」')));
  });

  test('屏幕相关的说法会被认出来', () {
    for (final text in [
      '你看这个',
      '帮我看看屏幕',
      '这个报错什么意思',
      '这局打得怎么样',
      '右下角弹出来的是什么',
      '左边窗口第三行写着啥',
      '第12行为什么标红',
      '任务栏上那个图标是什么',
      '这个怎么办',
      '这是什么',
      '你看一下这段代码',
      '这里为什么是红的',
    ]) {
      expect(CompanionController.mentionsScreen(text), isTrue, reason: text);
    }
    for (final text in [
      '晚上吃什么',
      '我好困',
      '明天要上班',
      '我们去吃火锅吧',
      // 指示词、“怎么样 / 怎么办 / 什么意思”单独出现不算在问屏幕
      '这个周末去哪玩',
      '这个月好忙',
      '明天面试怎么办',
      '你今天过得怎么样',
      '他那句话什么意思',
      '你看我说得对吧',
      '哪个好吃',
      '看看再说吧',
    ]) {
      expect(CompanionController.mentionsScreen(text), isFalse, reason: text);
    }
  });

  test('看剧模式 30 秒内围绕画面主动聊；游戏默认放慢，自己设了间隔就按设的来', () async {
    await create(settings: const CompanionSettings(hideInFullscreen: false));
    nextReply = {
      'speak': true,
      'reply': '这波反杀太帅了！',
      'emotion': 'happy',
      'action': 'talk'
    };
    expect(await controller.setMode(CompanionMode.watch), isTrue);
    expect(controller.shotInterval, const Duration(seconds: 20));

    // 全屏看剧下也照常在 30 秒内主动开口一次
    bridge.foreground = const ForegroundInfo(
        title: '热播剧第12集', process: 'bilibili.exe', fullscreen: true);
    await tick(advance: const Duration(seconds: 30));
    expect(host.delivered, hasLength(1));
    expect(host.delivered.single.content, '这波反杀太帅了！');

    // 再切游戏模式：连续 30 秒也能再次结合画面主动聊
    await tick(advance: const Duration(seconds: 1));
    expect(await controller.setMode(CompanionMode.game), isTrue);
    expect(controller.shotInterval, const Duration(seconds: 20));
    await tick(advance: const Duration(seconds: 30));
    expect(host.delivered, hasLength(1));
    await tick(advance: const Duration(minutes: 4));
    expect(host.delivered, hasLength(2));

    await controller.updateSettings(controller.settings
        .copyWith(proactiveMinSeconds: 15, proactiveMaxSeconds: 25));
    await tick(advance: const Duration(seconds: 40));
    expect(host.delivered, hasLength(3));
  });

  test('主动开口间隔设置持久化与范围夹紧', () async {
    const settings = CompanionSettings(
      proactiveMinSeconds: 20,
      proactiveMaxSeconds: 45,
    );
    await settings.save(storage);
    final loaded = CompanionSettings.load(storage);
    expect(loaded.proactiveMinSeconds, 20);
    expect(loaded.proactiveMaxSeconds, 45);

    // 低于最小值、或下限大于上限时自动夹紧整理
    final clamped = loaded.copyWith(
      proactiveMinSeconds: 2,
      proactiveMaxSeconds: 5,
    );
    expect(clamped.proactiveMinSeconds, CompanionSettings.minProactiveSeconds);
    expect(clamped.proactiveMaxSeconds, CompanionSettings.minProactiveSeconds);

    final reversed = loaded.copyWith(
      proactiveMinSeconds: 90,
      proactiveMaxSeconds: 40,
    );
    expect(reversed.proactiveMinSeconds, 90);
    expect(reversed.proactiveMaxSeconds, 90);
  });

  test('自定义主动间隔拖动条控制普通聊天开口频率', () async {
    await create(
      settings: const CompanionSettings(
        proactiveMinSeconds: 15,
        proactiveMaxSeconds: 25,
      ),
    );
    await tick(advance: const Duration(seconds: 10));
    expect(host.delivered, isEmpty, reason: '未满 15 秒最小间隔不开口');
    await tick(advance: const Duration(seconds: 20));
    expect(host.delivered, hasLength(1), reason: '超过 25 秒上限必已主动开口');
  });

  test('角色话多系数生效：邻家小妹比知性御姐更快主动开口', () async {
    final presets = {
      for (final c in PresetCharacters.getPresets()) c.id: c,
    };
    final wenNian = presets['preset_05']!;
    final shenZhiyi = presets['preset_04']!;
    const sharedSettings = CompanionSettings(
      proactiveMinSeconds: 30,
      proactiveMaxSeconds: 36,
    );

    // 邻家小妹（系数 0.65 -> 20~23 秒）：25 秒时必开口
    host.character = wenNian;
    await create(settings: sharedSettings);
    await tick(advance: const Duration(seconds: 25));
    expect(host.delivered, hasLength(1), reason: '邻家小妹温念更话多粘人');
    live?.dispose();

    // 知性御姐（系数 1.15 -> 35~41 秒）：25 秒仍克制安静，45 秒再开口
    host = FakeHost()..character = shenZhiyi;
    bodies.clear();
    await create(settings: sharedSettings);
    await tick(advance: const Duration(seconds: 25));
    expect(host.delivered, isEmpty, reason: '知性御姐沈知意节奏更从容');
    await tick(advance: const Duration(seconds: 20));
    expect(host.delivered, hasLength(1));
  });

  group('按键说话没成', () {
    Future<void> talk(int amplitude) async {
      await controller.voice.pushStart();
      for (var i = 0; i < 8; i++) {
        bridge.mic.add(pcmChunk(amplitude));
      }
      await controller.voice.pushEnd();
      await pumpEventQueue();
    }

    test('麦克风没声音：她开口说，不进聊天记录', () async {
      await storage.setSetting('apikey.asr.mimo', 'k');
      await create();
      await talk(1);
      expect(host.asides, hasLength(1));
      expect(host.asides.single, contains('麦克风'));
      expect(host.notices, hasLength(1));
      expect(storage.getMessages(testCharacter.id), isEmpty);
    });

    test('关了自动朗读就只留窗口里的提示', () async {
      await storage.setSetting('apikey.asr.mimo', 'k');
      autoPlay = false;
      await create();
      await talk(1);
      expect(host.asides, isEmpty);
      expect(host.notices, hasLength(1));
    });
  });

  group('陪学里聊的', () {
    Message said(String text, {bool user = true}) => Message(
        id: '$text${user ? 'u' : 'a'}',
        characterId: testCharacter.id,
        role: user ? 'user' : 'assistant',
        content: text,
        timestamp: now);

    test('收起陪学后整理进记忆，普通聊天里她就知道', () async {
      await create();
      nextReply = {
        'summary': '快期末了，在复习通信原理',
        'add': [
          {'text': '通信原理学得吃力', 'category': '近况'}
        ],
        'diary': '陪着复习了一会儿',
      };
      await controller.studyTalked(testCharacter, said('通信原理好难，不知道怎么复习'),
          said('先看哪章？', user: false));
      expect(bodies, isEmpty, reason: '还没到整理的时候');
      await controller.settleStudyTalk();
      expect(bodies, hasLength(1));
      expect(jsonEncode(bodies.single), contains('我学习时和'));
      expect(controller.buildSituation(testCharacter.id), contains('通信原理学得吃力'));
      expect(controller.studyBackground(testCharacter.id), contains('通信原理学得吃力'));
      expect(storage.getMessages(testCharacter.id), isEmpty,
          reason: '不混进聊天记录');
      // 整理过的不再整理
      await controller.settleStudyTalk();
      expect(bodies, hasLength(1));
    });

    test('没整理成的留着，下次启动接着来；清掉记录就没了', () async {
      await create();
      nextReply = {'不相干': true};
      await controller.studyTalked(
          testCharacter, said('我数学基础很差'), said('嗯', user: false));
      await controller.settleStudyTalk();
      nextReply = {
        'summary': '基础不好',
        'add': [
          {'text': '数学基础差', 'category': '其他'}
        ]
      };
      controller.dispose();
      live = null;
      await create();
      await pumpEventQueue();
      expect(controller.memory.load(testCharacter.id).factTexts, ['数学基础差']);

      await controller.studyTalked(
          testCharacter, said('这句话不要留下来'), said('好', user: false));
      await controller.forgetStudyTalk(testCharacter.id);
      final before = bodies.length;
      await controller.settleStudyTalk();
      expect(bodies, hasLength(before));
    });

    test('“记住……”当场记下；关了记忆就不记', () async {
      await create();
      await controller.studyTalked(
          testCharacter, said('记住我每天晚上复习'), said('好', user: false));
      expect(controller.memory.load(testCharacter.id).factTexts.single,
          contains('每天晚上复习'));
      await controller
          .updateSettings(controller.settings.copyWith(memory: false));
      final before = bodies.length;
      await controller.studyTalked(
          testCharacter, said('通信原理真的很难'), said('嗯', user: false));
      await controller.settleStudyTalk();
      expect(bodies, hasLength(before));
      expect(controller.studyBackground(testCharacter.id),
          isNot(contains('每天晚上复习')));
    });
  });
}
