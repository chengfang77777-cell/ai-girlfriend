import 'dart:convert';
import 'dart:io';

import 'package:ai_girlfriend/data/deepseek_api.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/game_profile.dart';
import 'package:ai_girlfriend/domain/companion/game_state/apex_hud_tracker.dart';
import 'package:ai_girlfriend/domain/companion/game_state/cs2_config_installer.dart';
import 'package:ai_girlfriend/domain/companion/game_state/game_state_models.dart';
import 'package:ai_girlfriend/domain/companion/game_state/game_state_service.dart';
import 'package:ai_girlfriend/domain/companion/game_state/official_gsi_adapters.dart';
import 'package:ai_girlfriend/domain/companion/screen_journal.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:ai_girlfriend/models/message.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  group('CS2 官方接口', () {
    late DateTime now;
    late ValveGsiServer gsi;
    setUp(() {
      now = DateTime(2026, 12, 23, 20);
      gsi = ValveGsiServer(clock: () => now);
    });

    Map<String, dynamic> frame({
      String shown = 'me',
      String phase = 'live',
      int health = 100,
      int kills = 0,
      int deaths = 0,
      int roundKills = 0,
      String team = 'CT',
      String? winner,
    }) =>
        {
          'provider': {'appid': 730, 'steamid': 'me'},
          'map': {
            'name': 'de_mirage',
            'team_ct': {'score': 5},
            'team_t': {'score': 7},
          },
          'round': {'phase': phase, if (winner != null) 'win_team': winner},
          'player': {
            'steamid': shown,
            'team': team,
            'state': {
              'health': health,
              'armor': 100,
              'round_kills': roundKills
            },
            'match_stats': {'kills': kills, 'deaths': deaths, 'assists': 0},
          },
        };

    test('阵亡后看队友：队友的血量和击杀不算到我头上，阵亡只说一次', () {
      gsi.ingestJson(frame(kills: 3, deaths: 1));
      final dead = gsi.ingestJson(
          frame(shown: 'mate', health: 80, kills: 20, deaths: 4));
      expect(dead.events.map((e) => e.kind), [GameEventKind.death]);
      expect(dead.state!.kills, 3);
      expect(dead.state!.hpPercent, isNull);
      expect(dead.state!.fighting, isFalse);
      expect(dead.state!.renderForPrompt(now), contains('队友的视角'));

      final mate = gsi.ingestJson(
          frame(shown: 'mate', health: 60, kills: 21, deaths: 4));
      expect(mate.events, isEmpty);
      // 下一回合切回自己，阵亡数这时才更新：早就过去了，不再说
      final next = gsi.ingestJson(
          frame(phase: 'freezetime', kills: 3, deaths: 2));
      expect(next.events, isEmpty);
    });

    test('比分按我方在前；普通一杀只记下，一回合三杀才专门说', () {
      final first = gsi.ingestJson(frame());
      expect(first.state!.phaseLabel, contains('我方 5:7'));
      expect(first.state!.fighting, isTrue);
      final one = gsi.ingestJson(frame(kills: 1, roundKills: 1));
      expect(one.events.single.worthSpeaking, isFalse);
      gsi.ingestJson(frame(kills: 2, roundKills: 2));
      final three = gsi.ingestJson(frame(kills: 3, roundKills: 3));
      expect(three.events.single.worthSpeaking, isTrue);
      final won =
          gsi.ingestJson(frame(phase: 'over', kills: 3, winner: 'CT'));
      expect(won.events.single.kind, GameEventKind.roundWin);
    });

    test('真的从本机端口收：带着我们标记的才算，别家发来的不理', () async {
      await gsi.start();
      addTearDown(gsi.stop);
      expect(gsi.running, isTrue);
      Future<void> post(Map<String, dynamic> body) async {
        final client = HttpClient();
        final request = await client.postUrl(
            Uri.parse('http://127.0.0.1:${ValveGsiServer.defaultPort}/'));
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
        await (await request.close()).drain<void>();
        client.close();
      }

      await post(frame(health: 40));
      expect(gsi.state, isNull);
      await post({
        ...frame(health: 40),
        'auth': {'token': ValveGsiServer.authToken}
      });
      expect(gsi.state!.hpPercent, 40);
    });

    test('配置装进第二个游戏库；别家的配置不动', () async {
      final root = await Directory.systemTemp.createTemp('steam_');
      addTearDown(() => root.delete(recursive: true));
      final steam = await Directory('${root.path}/Steam/steamapps')
          .create(recursive: true);
      final cfg = await Directory('${root.path}/Lib/steamapps/common/'
              'Counter-Strike Global Offensive/game/csgo/cfg')
          .create(recursive: true);
      final other = File('${cfg.path}/gamestate_integration_other.cfg');
      await other.writeAsString('other');
      final library = '${root.path}/Lib'.replaceAll('/', r'\').replaceAll(r'\', r'\\');
      await File('${steam.path}/libraryfolders.vdf')
          .writeAsString('"0" { "path"  "$library" }');
      final installer = Cs2ConfigInstaller(
          steamPath: () async => '${root.path}/Steam');

      expect(await installer.isInstalled(), isFalse);
      expect((await installer.install()).ok, isTrue);
      expect(await installer.isInstalled(), isTrue);
      expect(await other.readAsString(), 'other');
      expect(cfg.listSync(), hasLength(2));

      final none = Cs2ConfigInstaller(steamPath: () async => null);
      expect((await none.install()).ok, isFalse);
    });
  });

  group('Apex 认图', () {
    test('开局介绍冠军小队、我击倒别人，都不当成我赢了、我倒了', () {
      expect(ApexHudParser.parseCenter('冠军小队').kind,
          isNot(ApexBannerKind.champion));
      expect(ApexHudParser.parseCenter('KNOCKED DOWN Wraith').kind,
          isNot(ApexBannerKind.knockedDown));
      expect(ApexHudParser.parseCenter('YOU ARE THE APEX CHAMPION').kind,
          ApexBannerKind.champion);
    });

    test('只有一帧认成碎甲（画面闪了一下）：不当真', () async {
      const full = ApexHudSnapshot(
          hudDetected: true,
          hpPercent: 100,
          shieldPercent: 100,
          shieldTier: 'purple');
      const broken = ApexHudSnapshot(
          hudDetected: true,
          hpPercent: 80,
          shieldPercent: 0,
          shieldTier: 'none');
      final bridge = _ScriptedApex([full, broken, full, broken, broken]);
      final service = GameStateService(bridge: bridge);
      final snapshot = ScreenSnapshot(
          time: DateTime.now(),
          foreground: const ForegroundInfo(
              title: 'Apex Legends', process: 'r5apex.exe', fullscreen: true),
          idleSeconds: 0,
          mode: ScreenMode.gaming,
          blocked: false);
      const settings = CompanionSettings();
      expect(await service.poll(snapshot, settings), isEmpty);
      expect(await service.poll(snapshot, settings), isEmpty);
      expect(service.current!.shieldPercent, 100);
      final confirmed = await service.poll(snapshot, settings);
      expect(confirmed.map((e) => e.kind), [GameEventKind.shieldBroken]);
      expect(service.fighting(DateTime.now()), isTrue);
    });
  });

  test('给她看的画面：开口那一刻、此刻全图、小字放大图，并写明各是什么', () async {
    var now = DateTime(2026, 12, 23, 20);
    final bridge = FakeBridge()
      ..foreground = const ForegroundInfo(
          title: 'Counter-Strike 2', process: 'cs2.exe', fullscreen: true);
    final sense = ScreenSense(
        bridge: bridge, journal: ScreenJournal(), clock: () => now);
    const settings = CompanionSettings(screenSense: true);
    await sense.tick(settings, describe: null, assumeGaming: true);
    await sense.captureSpeechMoment(settings);
    now = now.add(const Duration(seconds: 3));
    final view = await sense.captureGameView(settings, GameProfile.cs2);
    expect(view!.images, hasLength(3));
    expect(view.current, view.images[1]);
    expect(view.note, contains('第 1 张：我开口时的画面（3 秒前）'));
    expect(view.note, contains('第 3 张：此刻画面里小字的放大图'));
    expect(bridge.gameCrops.single, GameProfile.cs2.crops);

    // 开口时的画面只用一次
    final next = await sense.captureGameView(settings, GameProfile.cs2);
    expect(next!.images, hasLength(2));

    // 没有适配的游戏：只有一张全图
    final other = await sense.captureGameView(
        settings, GameProfile.of('game.exe', '某游戏'));
    expect(other!.images, hasLength(1));
    expect(other.note, '附图是此刻的画面');
  });

  test('游戏档案：认得出、区域不出界、无畏契约不指挥、没适配的按剧情类', () {
    expect(GameProfile.of('R5Apex_dx12.exe', '').id, 'apex');
    expect(GameProfile.of('valorant-win64-shipping.exe', '').rules,
        contains('绝不能告诉我敌人在哪'));
    final story = GameProfile.of('cyberpunk2077.exe', 'Cyberpunk 2077');
    expect(story.style, GameStyle.story);
    expect(story.rules, contains('《Cyberpunk 2077》'));
    for (final profile in GameProfile.all) {
      for (final r in profile.regions) {
        expect(r.x + r.width, lessThanOrEqualTo(1000), reason: r.label);
        expect(r.y + r.height, lessThanOrEqualTo(1000), reason: r.label);
      }
    }
  });

  test('旧聊天只带最近几句，太久以前的不带', () {
    final now = DateTime(2026, 12, 23, 20);
    Message at(int minutesAgo) => Message(
        id: '$minutesAgo',
        characterId: 'c1',
        role: 'user',
        content: '$minutesAgo',
        timestamp: now.subtract(Duration(minutes: minutesAgo)));
    const tuning = ReplyTuning(
        historyLimit: 2, historyWindow: Duration(minutes: 10));
    expect(
        tuning.trim([at(60), at(9), at(5), at(1)], now).map((m) => m.id),
        ['5', '1']);
  });
}

/// 按顺序给出一帧帧认图结果。
class _ScriptedApex extends FakeBridge {
  _ScriptedApex(this.frames);
  final List<ApexHudSnapshot> frames;
  int _next = 0;

  @override
  Future<ApexHudSnapshot?> captureApexHud({
    bool runTopRightOcr = true,
    bool runCenterOcr = true,
    bool forceOcr = false,
  }) async =>
      frames[_next < frames.length ? _next++ : frames.length - 1];
}
