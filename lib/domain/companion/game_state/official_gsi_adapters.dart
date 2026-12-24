import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'game_state_models.dart';

/// 英雄联盟官方本地只读 Live Client Data API 适配器
/// （`https://127.0.0.1:2999/liveclientdata/allgamedata`，零内存读取、零反作弊风险）。
class LolLiveClientAdapter {
  LolLiveClientAdapter({
    Future<Map<String, dynamic>?> Function()? fetcher,
    DateTime Function()? clock,
  })  : _fetcher = fetcher ?? _defaultFetch,
        _clock = clock ?? DateTime.now;

  static const Set<String> processes = {
    'league of legends.exe',
  };

  static bool matchesProcess(String process) =>
      processes.contains(process.trim().toLowerCase());

  final Future<Map<String, dynamic>?> Function() _fetcher;
  final DateTime Function() _clock;

  int? _lastKills;
  int? _lastDeaths;
  int _lastEventId = -1;
  GameLiveState? _state;

  GameLiveState? get state => _state;

  void reset() {
    _lastKills = null;
    _lastDeaths = null;
    _lastEventId = -1;
    _state = null;
  }

  static Future<Map<String, dynamic>?> _defaultFetch() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 800)
      // 仅对 Riot 官方本地只读回环端点 127.0.0.1:2999 放行其自带自签名证书。
      ..badCertificateCallback =
          (cert, host, port) => host == '127.0.0.1' && port == 2999;
    try {
      final request = await client
          .getUrl(Uri.parse('https://127.0.0.1:2999/liveclientdata/allgamedata'))
          .timeout(const Duration(seconds: 1));
      final response =
          await request.close().timeout(const Duration(seconds: 1));
      if (response.statusCode != 200) return null;
      final body = await utf8.decodeStream(response);
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 轮询一次官方本地接口，返回最新状态与新触发的事件。
  Future<({GameLiveState? state, List<GameLiveEvent> events})> poll() async {
    final data = await _fetcher();
    if (data == null) return (state: _state, events: const <GameLiveEvent>[]);
    return ingestJson(data);
  }

  /// 纯解析入口，便于单元测试直接验证各种官方 JSON 载荷。
  ({GameLiveState? state, List<GameLiveEvent> events}) ingestJson(
      Map<String, dynamic> data) {
    final now = _clock();
    final events = <GameLiveEvent>[];
    final active = data['activePlayer'];
    if (active is! Map) return (state: _state, events: events);

    final summoner = (active['summonerName'] as String? ??
            active['riotIdGameName'] as String? ??
            '')
        .trim();
    final stats = active['championStats'];
    int? hpPct;
    if (stats is Map) {
      final cur = (stats['currentHealth'] as num?)?.toDouble() ?? 0;
      final max = (stats['maxHealth'] as num?)?.toDouble() ?? 0;
      if (max > 0) hpPct = ((cur / max) * 100).round().clamp(0, 100);
    }

    String champion = '';
    int? kills;
    int? deaths;
    int? assists;
    final allPlayers = data['allPlayers'];
    if (allPlayers is List) {
      for (final p in allPlayers) {
        if (p is! Map) continue;
        final name = (p['summonerName'] as String? ??
                p['riotIdGameName'] as String? ??
                '')
            .trim();
        if (summoner.isNotEmpty && name == summoner) {
          champion = (p['championName'] as String? ?? '').trim();
          final scores = p['scores'];
          if (scores is Map) {
            kills = (scores['kills'] as num?)?.toInt();
            deaths = (scores['deaths'] as num?)?.toInt();
            assists = (scores['assists'] as num?)?.toInt();
          }
          break;
        }
      }
    }

    if (kills != null && _lastKills != null && kills > _lastKills!) {
      events.add(GameLiveEvent(
        kind: GameEventKind.kill,
        gameName: '英雄联盟',
        summary: '拿下击杀（$kills/${deaths ?? 0}/${assists ?? 0}）',
        urgentPrompt:
            '我在英雄联盟用${champion.isEmpty ? '当前英雄' : champion}刚刚单杀/击杀了对手，现在战绩 $kills/${deaths ?? 0}/${assists ?? 0}！快夸我一句！',
        timestamp: now,
      ));
    } else if (deaths != null && _lastDeaths != null && deaths > _lastDeaths!) {
      events.add(GameLiveEvent(
        kind: GameEventKind.death,
        gameName: '英雄联盟',
        summary: '阵亡（$kills/$deaths/${assists ?? 0}）',
        urgentPrompt:
            '我在英雄联盟刚才阵亡了（战绩 ${kills ?? 0}/$deaths/${assists ?? 0}），按你的性格安慰或调侃我一句别上头！',
        timestamp: now,
      ));
    }
    _lastKills = kills;
    _lastDeaths = deaths;

    // 关键地图事件（大小龙 / 五杀）
    final evMap = data['events'];
    if (evMap is Map && evMap['Events'] is List) {
      final list = evMap['Events'] as List;
      for (final rawEv in list) {
        if (rawEv is! Map) continue;
        final id = (rawEv['EventID'] as num?)?.toInt() ?? -1;
        if (id <= _lastEventId) continue;
        _lastEventId = id;
        final name = rawEv['EventName'] as String? ?? '';
        if (name == 'BaronKill' || name == 'DragonKill') {
          final label = name == 'BaronKill' ? '大龙' : '小龙';
          events.add(GameLiveEvent(
            kind: GameEventKind.objective,
            gameName: '英雄联盟',
            summary: '击杀$label',
            urgentPrompt: '英雄联盟这局刚刚打掉了$label，简短聊聊这波节奏！',
            timestamp: now,
          ));
        }
      }
    }

    _state = GameLiveState(
      source: GameSource.lolLiveApi,
      gameName: '英雄联盟',
      updatedAt: now,
      hpPercent: hpPct,
      kills: kills,
      deaths: deaths,
      assists: assists,
      phaseLabel: champion.isEmpty ? '' : '英雄：$champion',
    );
    return (state: _state, events: events);
  }
}

/// CS2 / Dota 2 官方只读 Game State Integration (GSI) 本地回环 HTTP 监听器。
class ValveGsiServer {
  ValveGsiServer({
    this.port = defaultPort,
    DateTime Function()? clock,
    this.onEvent,
  }) : _clock = clock ?? DateTime.now;

  static const int defaultPort = 39127;
  static const String authToken = 'ai_girlfriend_gsi_v1';

  static const Set<String> cs2Processes = {'cs2.exe'};
  static const Set<String> dota2Processes = {'dota2.exe'};

  static bool matchesProcess(String process) {
    final p = process.trim().toLowerCase();
    return cs2Processes.contains(p) || dota2Processes.contains(p);
  }

  final int port;
  final DateTime Function() _clock;
  final void Function(GameLiveEvent event)? onEvent;

  HttpServer? _server;
  GameLiveState? _state;
  int? _lastKills;
  int? _lastDeaths;
  int _roundKills = 0;
  bool _wasAlive = false;
  bool _deathTold = false;
  String _lastPhase = '';

  /// 我在哪一边：T 或 CT
  String _team = '';

  /// 比分，按“我方:对方”写
  String _scoreLine(Object? map) {
    if (map is! Map || _team.isEmpty) return '';
    int? score(String key) => map[key] is Map
        ? ((map[key] as Map)['score'] as num?)?.toInt()
        : null;
    final t = score('team_t'), ct = score('team_ct');
    if (t == null || ct == null) return '';
    return _team == 'T' ? '比分 我方 $t:$ct' : '比分 我方 $ct:$t';
  }

  bool get running => _server != null;
  GameLiveState? get state => _state;

  Future<bool> start() async {
    if (_server != null) return true;
    try {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      _server = server;
      unawaited(_listen(server));
      return true;
    } catch (error) {
      debugPrint('[ValveGsi] bind 127.0.0.1:$port failed: $error');
      return false;
    }
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    if (s != null) {
      await s.close(force: true);
    }
  }

  Future<void> _listen(HttpServer server) async {
    await for (final request in server) {
      try {
        if (request.method == 'POST') {
          final body = await utf8.decodeStream(request);
          final decoded = jsonDecode(body);
          // 只收我们自己那份配置发来的（配置里带着同样的标记）
          final auth = decoded is Map ? decoded['auth'] : null;
          if (decoded is Map<String, dynamic> &&
              auth is Map &&
              auth['token'] == authToken) {
            final res = ingestJson(decoded);
            for (final ev in res.events) {
              onEvent?.call(ev);
            }
          }
        }
        request.response
          ..statusCode = HttpStatus.ok
          ..write('ok');
      } catch (_) {
        request.response.statusCode = HttpStatus.badRequest;
      } finally {
        await request.response.close();
      }
    }
  }

  /// 解析官方 CS2 或 Dota 2 GSI JSON 载荷（纯函数逻辑，可直接单测）。
  ({GameLiveState? state, List<GameLiveEvent> events}) ingestJson(
      Map<String, dynamic> data) {
    final now = _clock();
    final events = <GameLiveEvent>[];
    final provider = data['provider'];
    final appId = provider is Map ? (provider['appid'] as num?)?.toInt() : null;

    // CS2 (appid 730)
    if (appId == 730 || data.containsKey('round')) {
      final player = data['player'];
      final map = data['map'];
      final round = data['round'];
      final mapName = map is Map ? (map['name'] as String? ?? '') : '';
      final phase = round is Map ? (round['phase'] as String? ?? '') : '';
      final winner = round is Map ? (round['win_team'] as String? ?? '') : '';

      // 阵亡后画面切到队友视角，这里的 player 就变成队友了：steamid 对不上的不是我，
      // 他的血量、击杀、阵亡都不能算到我头上
      final mySteamId = provider is Map ? provider['steamid'] : null;
      final shownSteamId = player is Map ? player['steamid'] : null;
      final mine = player is Map &&
          (mySteamId == null ||
              shownSteamId == null ||
              mySteamId == shownSteamId);
      final pState = mine ? player['state'] : null;
      final matchStats = mine ? player['match_stats'] : null;
      final hp = pState is Map ? (pState['health'] as num?)?.toInt() : null;
      final armor = pState is Map ? (pState['armor'] as num?)?.toInt() : null;
      final roundKills =
          pState is Map ? (pState['round_kills'] as num?)?.toInt() : null;
      final kills =
          matchStats is Map ? (matchStats['kills'] as num?)?.toInt() : null;
      final deaths =
          matchStats is Map ? (matchStats['deaths'] as num?)?.toInt() : null;
      final assists =
          matchStats is Map ? (matchStats['assists'] as num?)?.toInt() : null;
      if (mine && player['team'] is String) _team = player['team'] as String;
      if (roundKills != null) _roundKills = roundKills;

      if (kills != null &&
          _lastKills != null &&
          kills > _lastKills! &&
          kills - _lastKills! <= 5) {
        final many = (roundKills ?? 0) >= 3;
        events.add(GameLiveEvent(
          kind: GameEventKind.kill,
          gameName: 'CS2',
          summary: 'CS2 击杀（$kills/${deaths ?? 0}）'
              '${many ? '，这回合 $roundKills 个' : ''}',
          urgentPrompt: many
              ? '我在 CS2 这回合已经杀了 $roundKills 个！替我激动一下。'
              : '我在 CS2 刚拿下击杀（现在战绩 $kills/${deaths ?? 0}）。',
          timestamp: now,
          // 正在交火，一个两个的不专门出声，等回合打完一起说
          worthSpeaking: many || roundKills == null,
        ));
      }
      // 阵亡：要么阵亡数加了一，要么刚才还活着、这一下画面就切到队友了。
      // 阵亡数常常等下一回合切回自己时才更新，那时已经说过、或者早就过去了
      final countedDeath = deaths != null &&
          _lastDeaths != null &&
          deaths == _lastDeaths! + 1;
      final switchedAway = !mine && player is Map && _wasAlive;
      if (phase != 'freezetime' &&
          !_deathTold &&
          (countedDeath || switchedAway)) {
        _deathTold = true;
        events.add(GameLiveEvent(
          kind: GameEventKind.death,
          gameName: 'CS2',
          summary: 'CS2 阵亡',
          urgentPrompt: '我在 CS2 这一回合刚阵亡了'
              '${_roundKills > 0 ? '，走之前杀了 $_roundKills 个' : ''}。'
              '安慰或者调侃我一句。',
          timestamp: now,
        ));
      }
      if (phase == 'over' &&
          _lastPhase != 'over' &&
          _lastPhase.isNotEmpty &&
          winner.isNotEmpty &&
          _team.isNotEmpty) {
        final won = winner == _team;
        events.add(GameLiveEvent(
          kind: won ? GameEventKind.roundWin : GameEventKind.roundLoss,
          gameName: 'CS2',
          summary: won ? '赢下这一回合' : '输了这一回合',
          urgentPrompt: '我们刚${won ? '赢下' : '输掉'}了 CS2 的这一回合'
              '${_roundKills > 0 ? '，我杀了 $_roundKills 个' : ''}。随口说一句。',
          timestamp: now,
          // 每回合都说太吵：只说我打得好的那几回合
          worthSpeaking: won && _roundKills >= 2,
        ));
      }
      if (phase == 'freezetime') {
        _roundKills = 0;
        _deathTold = false;
      }
      if (mine) _wasAlive = phase == 'live' && (hp ?? 0) > 0;
      if (!mine) _wasAlive = false;
      if (phase.isNotEmpty) _lastPhase = phase;
      if (kills != null) _lastKills = kills;
      if (deaths != null) _lastDeaths = deaths;

      final before = _state;
      _state = GameLiveState(
        source: GameSource.cs2Gsi,
        gameName: 'CS2',
        updatedAt: now,
        hpPercent: hp,
        shieldPercent: armor,
        shieldTier: armor == null ? null : (armor > 0 ? 'blue' : 'none'),
        kills: kills ?? before?.kills,
        deaths: deaths ?? before?.deaths,
        assists: assists ?? before?.assists,
        fighting: phase == 'live' && mine && (hp ?? 0) > 0,
        phaseLabel: [
          if (mapName.isNotEmpty) mapName,
          switch (phase) {
            'freezetime' => '买枪时间',
            'live' => '回合进行中',
            'over' => '回合结束',
            _ => phase,
          },
          _scoreLine(map),
        ].where((part) => part.isNotEmpty).join(' · '),
        extraLines: [if (!mine) '我已经阵亡，画面现在是队友的视角'],
      );
      return (state: _state, events: events);
    }

    // Dota 2 (appid 570)
    if (appId == 570 || data.containsKey('hero')) {
      final hero = data['hero'];
      final player = data['player'];
      final hpPct =
          hero is Map ? (hero['health_percent'] as num?)?.toInt() : null;
      final alive = hero is Map ? (hero['alive'] as bool? ?? true) : true;
      final heroName = hero is Map ? (hero['name'] as String? ?? '') : '';
      final kills = player is Map ? (player['kills'] as num?)?.toInt() : null;
      final deaths = player is Map ? (player['deaths'] as num?)?.toInt() : null;
      final assists =
          player is Map ? (player['assists'] as num?)?.toInt() : null;

      if (kills != null && _lastKills != null && kills > _lastKills!) {
        events.add(GameLiveEvent(
          kind: GameEventKind.kill,
          gameName: 'Dota 2',
          summary: 'Dota 2 击杀（$kills/${deaths ?? 0}/${assists ?? 0}）',
          urgentPrompt:
              '我在 Dota 2 刚刚拿下击杀（战绩 $kills/${deaths ?? 0}/${assists ?? 0}），快夸我一句！',
          timestamp: now,
        ));
      } else if (deaths != null &&
          _lastDeaths != null &&
          deaths > _lastDeaths!) {
        events.add(GameLiveEvent(
          kind: GameEventKind.death,
          gameName: 'Dota 2',
          summary: 'Dota 2 阵亡（${kills ?? 0}/$deaths/${assists ?? 0}）',
          urgentPrompt: '我在 Dota 2 刚阵亡了，简短安慰一句稳住发育！',
          timestamp: now,
        ));
      }
      _lastKills = kills;
      _lastDeaths = deaths;

      _state = GameLiveState(
        source: GameSource.dota2Gsi,
        gameName: 'Dota 2',
        updatedAt: now,
        hpPercent: alive ? hpPct : 0,
        kills: kills,
        deaths: deaths,
        assists: assists,
        phaseLabel: heroName.replaceFirst('npc_dota_hero_', ''),
      );
      return (state: _state, events: events);
    }

    return (state: _state, events: events);
  }

  /// 官方 CS2 `gamestate_integration_aigirlfriend.cfg` 内容（放入 `game/csgo/cfg/`）。
  static String cs2ConfigContent({int port = defaultPort}) => '''
"AI Girlfriend Companion GSI"
{
  "uri" "http://127.0.0.1:$port"
  "timeout" "5.0"
  "buffer" "0.1"
  "throttle" "0.5"
  "heartbeat" "30.0"
  "auth"
  {
    "token" "$authToken"
  }
  "data"
  {
    "provider" "1"
    "map" "1"
    "round" "1"
    "player_id" "1"
    "player_state" "1"
    "player_match_stats" "1"
  }
}
''';

  /// 官方 Dota 2 `gamestate_integration_aigirlfriend.cfg` 内容（放入 `game/dota/cfg/gamestate_integration/`）。
  static String dota2ConfigContent({int port = defaultPort}) => '''
"AI Girlfriend Companion GSI"
{
  "uri" "http://127.0.0.1:$port"
  "timeout" "5.0"
  "buffer" "0.1"
  "throttle" "0.5"
  "heartbeat" "30.0"
  "auth"
  {
    "token" "$authToken"
  }
  "data"
  {
    "provider" "1"
    "map" "1"
    "player" "1"
    "hero" "1"
  }
}
''';
}
