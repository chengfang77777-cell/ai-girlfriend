import 'package:ai_girlfriend/domain/companion/proactive_policy.dart';
import 'package:ai_girlfriend/domain/companion/screen_sense.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const policy = ProactivePolicy();
  final now = DateTime(2026, 11, 11, 15, 0);
  DateTime ago({int minutes = 0, int seconds = 0}) =>
      now.subtract(Duration(minutes: minutes, seconds: seconds));

  ProactiveInput input({
    DateTime? at,
    ScreenMode mode = ScreenMode.normal,
    int talkativeness = 1,
    DateTime? sessionStartedAt,
    bool busy = false,
    bool muted = false,
    DateTime? lastUser,
    DateTime? lastAssistant,
    DateTime? lastProactive,
    DateTime? lastDeclined,
    int ignored = 0,
    DateTime? returnedAt,
    DateTime? appSwitchedAt,
    DateTime? lastRest,
    DateTime? lastLateNight,
    double jitter = 0.5,
  }) =>
      ProactiveInput(
        now: at ?? now,
        mode: mode,
        talkativeness: talkativeness,
        sessionStartedAt: sessionStartedAt ?? ago(minutes: 30),
        busy: busy,
        muted: muted,
        lastUserMessageAt: lastUser,
        lastAssistantAt: lastAssistant,
        lastProactiveAt: lastProactive,
        lastDeclinedAt: lastDeclined,
        ignoredCount: ignored,
        returnedAt: returnedAt,
        appSwitchedAt: appSwitchedAt,
        lastRestReminderAt: lastRest,
        lastLateNightAt: lastLateNight,
        jitter: jitter,
      );

  test('被要求安静或正忙时不开口', () {
    expect(policy.decide(input(muted: true)), isNull);
    expect(policy.decide(input(busy: true)), isNull);
  });

  test('开会、全屏看视频、人不在时不开口', () {
    for (final mode in [
      ScreenMode.quiet,
      ScreenMode.watching,
      ScreenMode.away
    ]) {
      expect(policy.decide(input(mode: mode)), isNull, reason: '$mode');
    }
  });

  test('刚启动的一分钟内保持安静', () {
    expect(policy.decide(input(sessionStartedAt: ago(seconds: 30))), isNull);
  });

  test('好一阵没说话才开口，正聊着不插话', () {
    expect(policy.decide(input()), ProactiveTrigger.silence);
    expect(policy.decide(input(lastUser: ago(minutes: 5))), isNull);
    expect(policy.decide(input(lastUser: ago(minutes: 11))),
        ProactiveTrigger.silence);
    expect(policy.decide(input(lastUser: ago(seconds: 20))), isNull);
    expect(policy.decide(input(lastAssistant: ago(seconds: 20))), isNull);
  });

  test('打游戏时也会因为沉默开口', () {
    expect(policy.decide(input(mode: ScreenMode.gaming)),
        ProactiveTrigger.silence);
  });

  test('话多程度改变沉默阈值', () {
    final quietFor7 = ago(minutes: 7);
    expect(policy.decide(input(lastUser: quietFor7, talkativeness: 2)),
        ProactiveTrigger.silence);
    expect(policy.decide(input(lastUser: quietFor7, talkativeness: 1)), isNull);
    expect(
        policy.decide(input(lastUser: ago(minutes: 15), talkativeness: 0)),
        isNull);
  });

  test('被连续无视后间隔拉长，最多 4 倍', () {
    expect(ProactivePolicy.backoff(0), 1);
    expect(ProactivePolicy.backoff(1), 2);
    expect(ProactivePolicy.backoff(5), 4);
    // 适中：10 分钟 × 4 = 40 分钟，沉默 30 分钟还不够
    expect(policy.decide(input(ignored: 2)), isNull);
    expect(
        policy.decide(input(ignored: 2, sessionStartedAt: ago(minutes: 45))),
        ProactiveTrigger.silence);
  });

  test('她刚决定过不说，隔半个间隔再问', () {
    expect(policy.decide(input(lastDeclined: ago(minutes: 1))), isNull);
    expect(policy.decide(input(lastDeclined: ago(minutes: 3))),
        ProactiveTrigger.silence);
  });

  test('离开后回来会被问候，但不会紧挨着上一句', () {
    expect(policy.decide(input(returnedAt: ago(seconds: 10))),
        ProactiveTrigger.returned);
    expect(
        policy.decide(input(
            returnedAt: ago(seconds: 10), lastProactive: ago(minutes: 1))),
        isNull);
    expect(
        policy.decide(input(
            returnedAt: ago(seconds: 10), lastProactive: ago(minutes: 3))),
        ProactiveTrigger.returned);
    // 回来太久就不算“刚回来”
    expect(
        policy.decide(input(
            returnedAt: ago(minutes: 5), lastUser: ago(minutes: 2))),
        isNull);
  });

  test('深夜提醒一晚一次', () {
    final night = DateTime(2026, 11, 12, 1, 0);
    final base = night.subtract(const Duration(minutes: 30));
    expect(
        policy.decide(input(
            at: night,
            sessionStartedAt: base,
            lastUser: night.subtract(const Duration(minutes: 2)))),
        ProactiveTrigger.lateNight);
    expect(
        policy.decide(input(
            at: night,
            sessionStartedAt: base,
            lastUser: night.subtract(const Duration(minutes: 2)),
            lastLateNight: night.subtract(const Duration(hours: 1)))),
        isNull);
  });

  test('连续用电脑 90 分钟提醒休息', () {
    expect(
        policy.decide(input(
            sessionStartedAt: ago(minutes: 95), lastUser: ago(minutes: 2))),
        ProactiveTrigger.longSession);
    expect(
        policy.decide(input(
            sessionStartedAt: ago(minutes: 95),
            lastUser: ago(minutes: 2),
            lastRest: ago(minutes: 30))),
        isNull);
  });

  test('换应用只在抽中时搭话，游戏里不搭这种话', () {
    expect(
        policy.decide(input(
            appSwitchedAt: ago(seconds: 30),
            lastUser: ago(minutes: 2),
            jitter: 0.1)),
        ProactiveTrigger.appSwitch);
    expect(
        policy.decide(input(
            appSwitchedAt: ago(seconds: 30),
            lastUser: ago(minutes: 2),
            jitter: 0.9)),
        isNull);
    expect(
        policy.decide(input(
            appSwitchedAt: ago(seconds: 5),
            lastUser: ago(minutes: 2),
            jitter: 0.1)),
        isNull,
        reason: '还没在新应用里待稳');
    expect(
        policy.decide(input(
            mode: ScreenMode.gaming,
            appSwitchedAt: ago(seconds: 30),
            lastUser: ago(minutes: 2),
            jitter: 0.1)),
        isNull);
    expect(
        policy.decide(input(
            talkativeness: 0,
            appSwitchedAt: ago(seconds: 30),
            lastUser: ago(minutes: 2),
            jitter: 0.0)),
        isNull,
        reason: '话少时不对切换应用发表意见');
  });

  test('两次主动开口之间有最小间隔', () {
    expect(ProactivePolicy.minGap(1, 0), const Duration(minutes: 4));
    expect(ProactivePolicy.minGap(2, 1), const Duration(minutes: 4));
    expect(
        policy.decide(input(
            sessionStartedAt: ago(minutes: 95),
            lastUser: ago(minutes: 20),
            lastProactive: ago(minutes: 3))),
        isNull);
  });

  test('打游戏时的起因说明提醒她别分散注意力', () {
    expect(
        ProactivePolicy.reasonText(
            ProactiveTrigger.silence, ScreenMode.gaming),
        contains('打游戏'));
  });

  test('游戏和看剧陪伴允许全屏看片开口，并在 22~34 秒内积极结合画面主动聊天', () {
    // 默认关闭 allowWatching 时全屏看片保持安静
    expect(
        policy.decide(input(mode: ScreenMode.watching, lastUser: ago(minutes: 5))),
        isNull);

    // 开启看剧陪伴 + 高频看屏后：刚切入前 15 秒先看画面，到 22~34 秒即主动围绕画面开口
    expect(
        policy.decide(ProactiveInput(
          now: now,
          mode: ScreenMode.watching,
          talkativeness: 3,
          sessionStartedAt: ago(seconds: 10),
          allowWatching: true,
          activeScreenCompanion: true,
        )),
        isNull);
    expect(
        policy.decide(ProactiveInput(
          now: now,
          mode: ScreenMode.watching,
          talkativeness: 3,
          sessionStartedAt: ago(seconds: 30),
          lastProactiveAt: ago(seconds: 26),
          jitter: 0.2,
          allowWatching: true,
          activeScreenCompanion: true,
        )),
        ProactiveTrigger.silence);
    expect(
        ProactivePolicy.reasonText(ProactiveTrigger.silence, ScreenMode.watching,
            watching: true),
        contains('看剧陪伴'));
  });

  test('自定义主动开口秒数区间按 jitter 精确触发并温和退避', () {
    ProactiveInput custom({
      int secondsAgo = 0,
      double jitter = 0.5,
      int ignored = 0,
    }) =>
        ProactiveInput(
          now: now,
          mode: ScreenMode.normal,
          talkativeness: 1,
          sessionStartedAt: ago(minutes: 5),
          lastProactiveAt: ago(seconds: secondsAgo),
          jitter: jitter,
          ignoredCount: ignored,
          proactiveMinSeconds: 20,
          proactiveMaxSeconds: 40,
        );

    // jitter = 0.5 -> 期望 30 秒
    expect(policy.decide(custom(secondsAgo: 25, jitter: 0.5)), isNull);
    expect(policy.decide(custom(secondsAgo: 30, jitter: 0.5)),
        ProactiveTrigger.silence);

    // 被无视一次后按 1.35 倍温和拉长（30 * 1.35 = 41 秒），而不是立刻暴涨到数分钟
    expect(policy.decide(custom(secondsAgo: 35, jitter: 0.5, ignored: 1)),
        isNull);
    expect(policy.decide(custom(secondsAgo: 42, jitter: 0.5, ignored: 1)),
        ProactiveTrigger.silence);
  });
}
