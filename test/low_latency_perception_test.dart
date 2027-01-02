import 'dart:convert';
import 'dart:typed_data';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/llm_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_mode.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/game_state/apex_hud_tracker.dart';
import 'package:ai_girlfriend/domain/companion/game_state/game_state_models.dart';
import 'package:ai_girlfriend/domain/companion/game_state/official_gsi_adapters.dart';
import 'package:ai_girlfriend/domain/companion/screen_journal.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:ai_girlfriend/domain/companion/work_context_sense.dart';
import 'package:ai_girlfriend/models/character.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'companion_fakes.dart';

class _TestHost implements CompanionHost {
  final List<String> ahead = [];
  int speechWarmUps = 0;

  @override
  void prepareVoiceReply(String text) => ahead.add(text);

  @override
  void warmUpSpeech() => speechWarmUps++;

  final delivered = <Message>[];
  final notices = <String>[];

  @override
  Character? get companionCharacter => testCharacter;
  @override
  bool get companionBusy => false;
  @override
  bool get companionMuted => false;
  @override
  bool get companionSpeaking => false;
  @override
  bool get companionUserTyping => false;
  @override
  Future<void> deliverProactive(Message message) async => delivered.add(message);
  @override
  Future<void> submitVoiceText(String text) async {}
  @override
  void interruptSpeech() {}
  @override
  void showCompanionNotice(String message) => notices.add(message);
  @override
  void sayAside(String line) {}
}

void main() {
  group('Phase 1: 单跳多帧因果缓冲与日志时效隔离', () {
    test('ScreenJournal 支持相对时间标记、短窗口与按当前应用隔离防串台', () {
      final journal = ScreenJournal();
      final t0 = DateTime(2026, 12, 8, 14, 0, 0);
      journal.recordForeground(t0, 'chrome.exe', 'B站首页');
      journal.recordNote(t0, 'chrome.exe', 'B站首页', '在看视频');
      journal.recordForeground(
          t0.add(const Duration(seconds: 70)), 'r5apex_dx12.exe', 'Apex Legends');
      journal.recordNote(t0.add(const Duration(seconds: 75)), 'r5apex_dx12.exe',
          'Apex Legends', '落地捡到 R-301');

      final now = t0.add(const Duration(seconds: 95));
      final fast = journal.render(
        now,
        window: const Duration(seconds: 90),
        max: 4,
        showAge: true,
        latestAppOnly: true,
      );
      expect(fast, contains('Apex Legends'));
      expect(fast, contains('20秒前'));
      expect(fast, isNot(contains('B站首页')));
    });

    test('ScreenSense 本地 3 帧环形缓冲去重并在开口时返回按时间排序的多帧', () async {
      var now = DateTime(2026, 12, 8, 14, 0, 0);
      final bridge = FakeBridge()
        ..foreground = const ForegroundInfo(
            title: 'Apex Legends', process: 'r5apex_dx12.exe', fullscreen: true);
      final journal = ScreenJournal();
      final sense = ScreenSense(bridge: bridge, journal: journal, clock: () => now);
      const settings = CompanionSettings(screenSense: true);

      await sense.tick(settings, assumeGaming: true);
      bridge.thumb = Uint8List(256)..fillRange(0, 256, 20);
      await sense.sampleFrameForBuffer(settings);
      expect(sense.bufferedFrameCount, 1);

      // 画面没变时不重复入队
      now = now.add(const Duration(seconds: 3));
      await sense.sampleFrameForBuffer(settings);
      expect(sense.bufferedFrameCount, 1);

      // 画面变化后入队第 2 帧
      bridge.thumb = Uint8List(256)..fillRange(0, 256, 120);
      now = now.add(const Duration(seconds: 3));
      await sense.sampleFrameForBuffer(settings);
      expect(sense.bufferedFrameCount, 2);

      // 开口抓拍第 3 帧（最新帧），共返回 3 帧因果序列
      bridge.thumb = Uint8List(256)..fillRange(0, 256, 220);
      now = now.add(const Duration(seconds: 2));
      final seq = await sense.captureSequenceForChat(settings, maxFrames: 3);
      expect(seq, hasLength(3));
    });

    test('DeepSeekApi 多帧发送时按时间顺序附带全部 image_url 块与因果说明', () async {
      Map<String, dynamic>? sent;
      final api = DeepSeekApi(
        apiKey: 'k',
        provider: LlmProvider.deepseek,
        maxRetries: 1,
        client: MockClient((req) async {
          sent = jsonDecode(req.body) as Map<String, dynamic>;
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'reply': '这波拉枪好帅！',
                      'emotion': 'happy',
                      'action': 'cheer',
                    })
                  }
                }
              ]
            })),
            200,
          );
        }),
      );
      await api.sendMessage(
        character: testCharacter,
        history: const [],
        userMessage: '刚刚那波怎么样',
        images: [
          Uint8List.fromList([0xFF, 0xD8, 1, 0xFF, 0xD9]),
          Uint8List.fromList([0xFF, 0xD8, 2, 0xFF, 0xD9]),
        ],
      );
      final lastMsg = (sent!['messages'] as List).last as Map<String, dynamic>;
      final parts = lastMsg['content'] as List;
      expect(parts, hasLength(3));
      expect(parts[0]['type'], 'image_url');
      expect(parts[1]['type'], 'image_url');
      expect(parts[2]['text'], contains('最近 2 帧'));
    });
  });

  group('Phase 2: 工作模式原生文本感知与敏感凭据脱敏', () {
    test('WorkContextSense.sanitize 自动脱敏各类 API Key、Token 与密码', () {
      const raw = '''
DEEPSEEK_API_KEY=sk-1234567890abcdefghij123456
Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abcdefghijklmno.pqrstuvwxyz1234
password: MySecretPass!99
error: Null check operator used on a null value at main.dart:42
''';
      final clean = WorkContextSense.sanitize(raw);
      expect(clean, isNot(contains('sk-1234567890')));
      expect(clean, isNot(contains('MySecretPass')));
      expect(clean, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(clean, contains('[已脱敏]'));
      expect(clean, contains('Null check operator used on a null value'));
    });

    test('系统认图在汉字之间加的空格去掉，英文之间的留着', () {
      expect(WorkContextSense.tidyOcr('电 磁 场 复 习 笔 记\n漏 电 导 率 G = 2 S/m'),
          '电磁场复习笔记\n漏电导率G = 2 S/m');
      expect(WorkContextSense.tidyOcr('Null check operator'), 'Null check operator');
    });

    test('只有认图认出来的字、或者只有剪贴板时，问到屏幕上的字还是看截图；在跟她打字时读的是她后面那个窗口', () async {
      final bridge = FakeBridge()
        ..foreground =
            const ForegroundInfo(title: '笔记.txt', process: 'notepad.exe')
        ..workContext = const WorkContextSnapshot(
            ocrText: '漏 电 导 率 的 单 位 是 S/m 这 里 好 像 算 错 了 吧 你 看 看');
      final storage = MemoryStorage();
      final api = DeepSeekApi(
        apiKey: 'k',
        provider: LlmProvider.deepseek,
        maxRetries: 1,
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await const CompanionSettings(proactive: false, workNativeText: true)
          .save(storage);
      final controller = CompanionController(
        bridge: bridge,
        storage: storage,
        apiOf: () => api,
        autoPlayOf: () => true,
        clock: () => DateTime(2026, 12, 24, 23, 0),
      )..host = _TestHost();
      addTearDown(controller.dispose);
      await controller.start();
      await controller.setMode(CompanionMode.work);
      var prep = await controller.prepareChat('你看这个哪里错了', 'c1');
      expect(prep.image, isNotNull);

      bridge.workContext = const WorkContextSnapshot(
          clipboardText: '十分钟前复制的一大段别的东西，和屏幕上这个没关系');
      prep = await controller.prepareChat('你看这个哪里错了', 'c1');
      expect(prep.image, isNotNull);

      bridge
        ..foreground = const ForegroundInfo(
            title: 'AI 女友', process: 'ai_girlfriend.exe', isSelf: true)
        ..workContext = const WorkContextSnapshot(
            process: 'code.exe',
            title: 'main.dart - VS Code',
            focusedText: 'lib/main.dart:42: Error: The getter "foo" is missing');
      await controller.tickNow();
      prep = await controller.prepareChat('你看这个报错什么意思', 'c1');
      expect(prep.image, isNull);
      expect(prep.context, contains('main.dart - VS Code'));
      expect(prep.context, contains('The getter "foo"'));
    });

    test('工作模式命中本机清晰代码原文时直接跳过云端截屏，切设计软件则正常截图', () async {
      final bridge = FakeBridge()
        ..foreground = const ForegroundInfo(
            title: 'companion_controller.dart - VS Code', process: 'code.exe')
        ..workContext = const WorkContextSnapshot(
          focusedText:
              'lib/main.dart:42: Error: The getter "foo" isn\'t defined for the class "Bar".',
        );
      final storage = MemoryStorage();
      final host = _TestHost();
      final now = DateTime(2026, 12, 8, 15, 0);
      final api = DeepSeekApi(
        apiKey: 'k',
        provider: LlmProvider.deepseek,
        maxRetries: 1,
        client: MockClient((_) async => http.Response('{}', 200)),
      );
      await const CompanionSettings(
        proactive: false,
        workNativeText: true,
      ).save(storage);
      final controller = CompanionController(
        bridge: bridge,
        storage: storage,
        apiOf: () => api,
        autoPlayOf: () => true,
        clock: () => now,
      )..host = host;
      addTearDown(controller.dispose);
      await controller.start();
      await controller.setMode(CompanionMode.work);

      final beforeCaps = bridge.captures;
      final prep = await controller.prepareChat('你看这个报错什么意思', 'c1');
      expect(prep.image, isNull, reason: '本机已拿到清晰代码报错，不再浪费延迟截屏');
      expect(bridge.captures, beforeCaps);
      expect(prep.context, contains('工作区实时原文'));
      expect(prep.context, contains('The getter "foo"'));

      // 切换到 Photoshop 设计软件：即使有文本也应上传截图看画面
      bridge.foreground = const ForegroundInfo(
          title: 'banner.psd - Adobe Photoshop', process: 'photoshop.exe');
      await controller.tickNow();
      final designPrep = await controller.prepareChat('你看这个海报配色怎么样', 'c1');
      expect(designPrep.image, isNotNull);
    });
  });

  group('Phase 3: Apex Legends 英文 HUD 状态机与 LOL/CS2/Dota2 官方 GSI', () {
    test('ApexHudParser 精准解析英文 HUD（标签型与顶部紧凑数字型）及结算横幅', () {
      final labeled = ApexHudParser.parseTopRight('''
7 SQUADS LEFT   19 PLAYERS LEFT
KILLS 4  ASSISTS 2  DAMAGE 1,245
PlayerA [R-301] KNOCKED DOWN PlayerB
''');
      expect(labeled.squadsLeft, 7);
      expect(labeled.playersLeft, 19);
      expect(labeled.kills, 4);
      expect(labeled.assists, 2);
      expect(labeled.damage, 1245);
      expect(labeled.killFeedLine, contains('KNOCKED DOWN'));

      final compact = ApexHudParser.parseTopRight('3  8  5  2  1,680');
      expect(compact.squadsLeft, 3);
      expect(compact.playersLeft, 8);
      expect(compact.kills, 5);
      expect(compact.assists, 2);
      expect(compact.damage, 1680);

      expect(ApexHudParser.parseCenter('YOU ARE THE APEX CHAMPIONS').kind,
          ApexBannerKind.champion);
      expect(ApexHudParser.parseCenter('SQUAD ELIMINATED').kind,
          ApexBannerKind.squadEliminated);
      expect(ApexHudParser.parseCenter('ROUND 4 RING CLOSING').kind,
          ApexBannerKind.ringClosing);
    });

    test('ApexHudTracker 精准触发碎甲、残血、击杀、决赛圈与吃鸡事件并执行冷却防刷屏', () {
      var now = DateTime(2026, 12, 8, 20, 0, 0);
      final tracker = ApexHudTracker(clock: () => now);

      // 初始态：紫甲 100%、满血、8 队、2 杀
      var res = tracker.ingest(const ApexHudSnapshot(
        hudDetected: true,
        viewportWidth: 1920,
        viewportHeight: 1200,
        hpPercent: 100,
        shieldPercent: 100,
        shieldTier: 'purple',
        topRightOcr: '8 SQUADS LEFT  22 PLAYERS LEFT\nKILLS 2  DAMAGE 620',
      ));
      expect(res.events, isEmpty);
      expect(res.state?.toPreviewLine(), contains('紫甲 100%'));

      // 紫甲刚被打碎（0%）-> 触发 shieldBroken
      now = now.add(const Duration(seconds: 2));
      res = tracker.ingest(const ApexHudSnapshot(
        hudDetected: true,
        viewportWidth: 1920,
        viewportHeight: 1200,
        hpPercent: 78,
        shieldPercent: 0,
        shieldTier: 'none',
      ));
      expect(res.events.map((e) => e.kind), contains(GameEventKind.shieldBroken));
      expect(res.events.first.summary, contains('紫甲刚碎'));

      // 冷却内再次闪烁不重复触发
      now = now.add(const Duration(seconds: 4));
      tracker.ingest(const ApexHudSnapshot(
          hudDetected: true, hpPercent: 78, shieldPercent: 30, shieldTier: 'purple'));
      now = now.add(const Duration(seconds: 1));
      res = tracker.ingest(const ApexHudSnapshot(
          hudDetected: true, hpPercent: 70, shieldPercent: 0, shieldTier: 'none'));
      expect(res.events.where((e) => e.kind == GameEventKind.shieldBroken), isEmpty);

      // 反杀拿下第 3 杀且缩圈到最后 3 队 -> 同时识别 kill 与 finalRing
      now = now.add(const Duration(seconds: 25));
      res = tracker.ingest(const ApexHudSnapshot(
        hudDetected: true,
        hpPercent: 30,
        shieldPercent: 0,
        shieldTier: 'none',
        topRightOcr: '3 SQUADS LEFT  7 PLAYERS LEFT\nKILLS 3  DAMAGE 980',
      ));
      final kinds = res.events.map((e) => e.kind).toSet();
      expect(kinds, containsAll([GameEventKind.finalRing, GameEventKind.kill, GameEventKind.lowHp]));

      // 最终吃鸡横幅（结算页无血条也能识别）
      now = now.add(const Duration(seconds: 40));
      res = tracker.ingest(const ApexHudSnapshot(
        hudDetected: false,
        centerOcr: 'YOU ARE THE APEX CHAMPIONS',
      ));
      expect(res.events.map((e) => e.kind), contains(GameEventKind.matchWin));
    });

    test('LOL 官方 Live Client Data 与 CS2/Dota2 官方 GSI JSON 解析正确', () {
      var now = DateTime(2026, 12, 8, 21, 0, 0);
      final lol = LolLiveClientAdapter(clock: () => now);
      lol.ingestJson({
        'activePlayer': {
          'summonerName': 'Hero',
          'championStats': {'currentHealth': 800, 'maxHealth': 1000},
        },
        'allPlayers': [
          {
            'summonerName': 'Hero',
            'championName': 'Ahri',
            'scores': {'kills': 2, 'deaths': 1, 'assists': 3},
          }
        ],
        'events': {'Events': []},
      });
      now = now.add(const Duration(seconds: 5));
      final lolRes = lol.ingestJson({
        'activePlayer': {
          'summonerName': 'Hero',
          'championStats': {'currentHealth': 600, 'maxHealth': 1000},
        },
        'allPlayers': [
          {
            'summonerName': 'Hero',
            'championName': 'Ahri',
            'scores': {'kills': 3, 'deaths': 1, 'assists': 3},
          }
        ],
        'events': {
          'Events': [
            {'EventID': 10, 'EventName': 'BaronKill'}
          ]
        },
      });
      expect(lolRes.state?.hpPercent, 60);
      expect(lolRes.events.map((e) => e.kind),
          containsAll([GameEventKind.kill, GameEventKind.objective]));

      final valve = ValveGsiServer(clock: () => now);
      valve.ingestJson({
        'provider': {'appid': 730},
        'map': {'name': 'de_mirage'},
        'round': {'phase': 'live'},
        'player': {
          'state': {'health': 100, 'armor': 100},
          'match_stats': {'kills': 5, 'deaths': 2, 'assists': 1},
        }
      });
      final csRes = valve.ingestJson({
        'provider': {'appid': 730},
        'map': {'name': 'de_mirage'},
        'round': {'phase': 'live'},
        'player': {
          'state': {'health': 85, 'armor': 90},
          'match_stats': {'kills': 6, 'deaths': 2, 'assists': 1},
        }
      });
      expect(csRes.state?.source, GameSource.cs2Gsi);
      expect(csRes.events.single.kind, GameEventKind.kill);
      expect(ValveGsiServer.cs2ConfigContent(), contains('127.0.0.1:39127'));
      expect(ValveGsiServer.dota2ConfigContent(), contains('127.0.0.1:39127'));
    });

    test('CompanionController 在 Apex 碎甲瞬间绕过倒计时立刻单跳开口并附带精准战况', () async {
      final bridge = FakeBridge()
        ..foreground = const ForegroundInfo(
            title: 'Apex Legends', process: 'r5apex_dx12.exe', fullscreen: true)
        ..apexHud = const ApexHudSnapshot(
          hudDetected: true,
          viewportWidth: 1920,
          viewportHeight: 1200,
          hpPercent: 100,
          shieldPercent: 90,
          shieldTier: 'purple',
        );
      final storage = MemoryStorage();
      final host = _TestHost();
      var now = DateTime(2026, 12, 8, 22, 0, 0);
      final bodies = <Map<String, dynamic>>[];
      final api = DeepSeekApi(
        apiKey: 'k',
        provider: LlmProvider.deepseek,
        maxRetries: 1,
        client: MockClient((req) async {
          bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': jsonEncode({
                      'speak': true,
                      'reply': '紫甲碎了快拉电！',
                      'emotion': 'surprised',
                      'action': 'talk',
                    })
                  }
                }
              ]
            })),
            200,
          );
        }),
      );

      await const CompanionSettings(
        proactive: true,
        greetOnOpen: false,
        dailyMoments: false,
        proactiveMinSeconds: 300,
        proactiveMaxSeconds: 400,
        directGameVision: true,
        gameStateSense: true,
      ).save(storage);

      final controller = CompanionController(
        bridge: bridge,
        storage: storage,
        apiOf: () => api,
        autoPlayOf: () => true,
        clock: () => now,
      )..host = host;
      addTearDown(controller.dispose);
      await controller.start();
      await controller.setMode(CompanionMode.game);
      expect(host.delivered, isEmpty);

      // 仅过 2 秒（远小于 300 秒静默间隔），紫甲碎裂立即主动提醒
      now = now.add(const Duration(seconds: 2));
      bridge.apexHud = const ApexHudSnapshot(
        hudDetected: true,
        viewportWidth: 1920,
        viewportHeight: 1200,
        hpPercent: 68,
        shieldPercent: 0,
        shieldTier: 'none',
      );
      await controller.tickNow();
      expect(host.delivered, hasLength(1));
      expect(host.delivered.single.content, '紫甲碎了快拉电！');
      final sentText = jsonEncode(bodies.single);
      expect(sentText, contains('紫甲刚被打碎'));
      expect(sentText, contains('从画面上认出来的战况'));
      expect(sentText, contains('image_url'));
    });
  });
}
