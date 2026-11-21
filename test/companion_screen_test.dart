import 'dart:typed_data';

import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/screen_journal.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:flutter_test/flutter_test.dart';

import 'companion_fakes.dart';

void main() {
  group('状态判断', () {
    const settings = CompanionSettings(gameApps: ['windowedgame.exe']);
    ScreenMode mode(ForegroundInfo info, [int idle = 0]) =>
        ScreenSense.classify(info, idle, settings);

    test('全屏的浏览器和播放器算看视频，其余全屏应用算游戏', () {
      expect(
          mode(const ForegroundInfo(process: 'chrome.exe', fullscreen: true)),
          ScreenMode.watching);
      expect(
          mode(const ForegroundInfo(
              process: 'eldenring.exe', fullscreen: true)),
          ScreenMode.gaming);
    });

    test('手动标记的游戏窗口化运行也算游戏', () {
      expect(mode(const ForegroundInfo(process: 'windowedgame.exe')),
          ScreenMode.gaming);
    });

    test('会议软件在前台时保持安静', () {
      expect(mode(const ForegroundInfo(process: 'wemeetapp.exe')),
          ScreenMode.quiet);
    });

    test('键鼠长时间没动算人不在，但打游戏时不算', () {
      expect(mode(const ForegroundInfo(process: 'code.exe'), 400),
          ScreenMode.away);
      expect(mode(const ForegroundInfo(process: 'code.exe'), 60),
          ScreenMode.normal);
      expect(
          mode(
              const ForegroundInfo(process: 'eldenring.exe', fullscreen: true),
              400),
          ScreenMode.gaming);
    });

    test('本应用自己全屏不算游戏', () {
      expect(
          mode(const ForegroundInfo(
              process: 'ai_girlfriend.exe', fullscreen: true, isSelf: true)),
          ScreenMode.normal);
    });
  });

  group('屏幕日志', () {
    final t0 = DateTime(2026, 11, 11, 14, 0);

    test('切换应用新增一条，同一应用内只更新标题', () {
      final journal = ScreenJournal();
      expect(journal.recordForeground(t0, 'code.exe', 'a.dart'), isTrue);
      expect(
          journal.recordForeground(
              t0.add(const Duration(seconds: 5)), 'code.exe', 'b.dart'),
          isFalse);
      expect(journal.entries, hasLength(1));
      expect(journal.latest!.title, 'b.dart');
      expect(
          journal.recordForeground(
              t0.add(const Duration(minutes: 1)), 'chrome.exe', '哔哩哔哩'),
          isTrue);
      expect(journal.entries, hasLength(2));
    });

    test('不看的应用只留应用名', () {
      final journal = ScreenJournal()
        ..recordForeground(t0, 'wechat.exe', '和某某的聊天', private: true);
      final text = journal.render(t0);
      expect(text, contains('微信'));
      expect(text, isNot(contains('某某')));
    });

    test('画面描述补到当前应用上，渲染出时间和应用名', () {
      final journal = ScreenJournal()
        ..recordForeground(t0, 'code.exe', 'main.dart - project')
        ..recordNote(t0, 'code.exe', 'main.dart - project', '在写 Flutter 代码，终端有报错');
      expect(journal.entries, hasLength(1));
      final text = journal.render(t0.add(const Duration(minutes: 1)));
      expect(text, contains('14:00'));
      expect(text, contains('VS Code'));
      expect(text, contains('终端有报错'));
    });

    test('只渲染时间窗口内的最近几条', () {
      final journal = ScreenJournal();
      for (var i = 0; i < 12; i++) {
        journal.recordForeground(
            t0.add(Duration(minutes: i)), 'app$i.exe', 'title');
      }
      final lines =
          journal.render(t0.add(const Duration(minutes: 12)), max: 5).split('\n');
      expect(lines, hasLength(5));
      expect(lines.last, contains('app11'));
      expect(journal.render(t0.add(const Duration(hours: 3))), isEmpty);
    });

    test('长度有上限', () {
      final journal = ScreenJournal(maxEntries: 5);
      for (var i = 0; i < 9; i++) {
        journal.recordForeground(t0, 'app$i.exe', '');
      }
      expect(journal.entries, hasLength(5));
      expect(journal.entries.first.app, 'app4.exe');
    });
  });

  test('缩略图差异', () {
    final a = Uint8List(256);
    final b = Uint8List(256)..fillRange(0, 256, 40);
    expect(ScreenSense.thumbDifference(a, a), 0);
    expect(ScreenSense.thumbDifference(a, b), 40);
    expect(ScreenSense.thumbDifference(a, Uint8List(0)), 255);
  });

  group('看屏幕的节奏', () {
    late FakeBridge bridge;
    late ScreenJournal journal;
    late DateTime now;
    late ScreenSense sense;
    late List<String> hints;
    const settings = CompanionSettings(screenSense: true);

    Future<String?> describe(Uint8List jpeg, String hint) async {
      hints.add(hint);
      return '在写代码';
    }

    setUp(() {
      bridge = FakeBridge();
      journal = ScreenJournal();
      now = DateTime(2026, 11, 11, 14, 0);
      hints = [];
      sense = ScreenSense(bridge: bridge, journal: journal, clock: () => now);
    });

    test('第一次就看一眼并写进日志', () async {
      await sense.tick(settings, describe: describe);
      await pumpEventQueue();
      expect(bridge.captures, 1);
      expect(hints.single, contains('VS Code'));
      expect(journal.latest!.note, '在写代码');
    });

    test('没到间隔不重复看；画面没变也不再花钱看', () async {
      await sense.tick(settings, describe: describe);
      await pumpEventQueue();
      now = now.add(const Duration(seconds: 30));
      await sense.tick(settings, describe: describe);
      await pumpEventQueue();
      expect(bridge.captures, 1);

      now = now.add(const Duration(seconds: 120));
      await sense.tick(settings, describe: describe);
      await pumpEventQueue();
      expect(bridge.captures, 2, reason: '到点了会截图比较');
      expect(hints, hasLength(1), reason: '缩略图没变化就不调用视觉模型');

      bridge.thumb = Uint8List(256)..fillRange(0, 256, 90);
      now = now.add(const Duration(seconds: 130));
      await sense.tick(settings, describe: describe);
      await pumpEventQueue();
      expect(hints, hasLength(2));
    });

    test('不看的应用、关闭看屏幕、暂停时都不截图', () async {
      bridge.foreground =
          const ForegroundInfo(title: '聊天', process: 'wechat.exe');
      final snapshot = await sense.tick(settings, describe: describe);
      await pumpEventQueue();
      expect(snapshot.blocked, isTrue);
      expect(bridge.captures, 0);
      expect(journal.latest!.private, isTrue);
      expect(await sense.captureForChat(settings), isNull);

      bridge.foreground =
          const ForegroundInfo(title: 'a', process: 'code.exe');
      await sense.tick(const CompanionSettings(), describe: describe);
      await sense.tick(settings.copyWith(paused: true), describe: describe);
      await pumpEventQueue();
      expect(bridge.captures, 0);
    });

    test('聊天时可以取一张当前截图', () async {
      await sense.tick(settings);
      expect(await sense.captureForChat(settings), isNotNull);
      expect(await sense.captureForChat(const CompanionSettings()), isNull);
    });
  });

  test('进程名单解析', () {
    expect(CompanionSettings.parseApps('WeChat.exe， qq ;steam.exe  qq'),
        ['wechat.exe', 'qq.exe', 'steam.exe']);
    expect(CompanionSettings.parseApps('  '), isEmpty);
  });
}
