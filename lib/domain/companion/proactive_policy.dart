import 'screen_sense.dart';

/// 她主动开口的起因。
enum ProactiveTrigger {
  /// 你刚打开应用
  appOpen,

  /// 你离开了一阵子，刚回到电脑前
  returned,

  /// 你说过的一件事快到了，或者刚过去（该关心一句、问问结果）
  followUp,

  /// 一天里固定的几个时刻：早安、午饭、晚饭、晚安
  daily,

  /// 已经是深夜
  lateNight,

  /// 连续用电脑很久了
  longSession,

  /// 你刚换到另一个应用
  appSwitch,

  /// 工作时：同一个报错盯了好一会儿
  workStuck,

  /// 工作时：盯了一阵的报错解决了
  workSolved,

  /// 工作时：一口气忙了很久，刚停下来
  workBreather,

  /// 你们好一阵没说话
  silence,
}

/// 一天里她会主动说一句的几个时刻，每个一天一次。
enum DailyMoment {
  morning('早安', 5 * 60 + 30, 10 * 60 + 30),
  lunch('午饭', 11 * 60 + 40, 13 * 60 + 10),
  dinner('晚饭', 18 * 60, 19 * 60 + 40),

  /// 跨过零点：22:40 到第二天 00:30
  night('晚安', 22 * 60 + 40, 24 * 60 + 30);

  const DailyMoment(this.label, this.fromMinute, this.toMinute);

  final String label;

  /// 从当天零点算起的分钟数；[night] 的结束时间超过 24 小时
  final int fromMinute;
  final int toMinute;

  /// 这一刻在不在这个时段里。
  bool covers(DateTime now) {
    final minute = now.hour * 60 + now.minute;
    return (minute >= fromMinute && minute < toMinute) ||
        (minute + 24 * 60 >= fromMinute && minute + 24 * 60 < toMinute);
  }

  /// 这个时段算哪一天的（[night] 过了零点还算前一天的）。
  DateTime dayOf(DateTime now) {
    final minute = now.hour * 60 + now.minute;
    final today = DateTime(now.year, now.month, now.day);
    return minute >= fromMinute
        ? today
        : today.subtract(const Duration(days: 1));
  }

  /// 此刻所在的时段；不在任何时段里返回 null。
  static DailyMoment? at(DateTime now) {
    for (final moment in values) {
      if (moment.covers(now)) return moment;
    }
    return null;
  }
}

/// 做决定所需的全部输入。全部由调用方给出，策略本身不读时钟、不掷骰子，
/// 所以每条规则都可以被单元测试精确覆盖。
class ProactiveInput {
  const ProactiveInput({
    required this.now,
    required this.mode,
    required this.talkativeness,
    required this.sessionStartedAt,
    this.busy = false,
    this.muted = false,
    this.lastUserMessageAt,
    this.lastAssistantAt,
    this.lastProactiveAt,
    this.lastDeclinedAt,
    this.ignoredCount = 0,
    this.returnedAt,
    this.appSwitchedAt,
    this.lastRestReminderAt,
    this.lastLateNightAt,
    this.jitter = 0.5,
    this.appOpenedAt,
    this.dailyDue = false,
    this.followUpDue = false,
    this.allowWatching = false,
    this.activeScreenCompanion = false,
    this.proactiveMinSeconds,
    this.proactiveMaxSeconds,
  });

  final DateTime now;
  final ScreenMode mode;

  /// 0 少、1 适中、2 多
  final int talkativeness;

  /// 这一段连续使用电脑的开始时间（离开回来后重新计）
  final DateTime sessionStartedAt;

  /// 她正在回复、正在说话，或者你正在对她说话
  final bool busy;

  /// 被明确要求安静：暂停陪伴、陪学专注、没有可用的模型等
  final bool muted;

  final DateTime? lastUserMessageAt;
  final DateTime? lastAssistantAt;
  final DateTime? lastProactiveAt;

  /// 上一次她自己决定“这次不说”的时间
  final DateTime? lastDeclinedAt;

  /// 她连续主动开口、而你一直没回应的次数
  final int ignoredCount;

  /// 你刚从离开状态回来的时间（还没被问候过）
  final DateTime? returnedAt;

  /// 最近一次切换应用的时间（还没被搭过话）
  final DateTime? appSwitchedAt;

  final DateTime? lastRestReminderAt;
  final DateTime? lastLateNightAt;

  /// 0~1 的随机数，由调用方在每次开口后重新抽取
  final double jitter;

  /// 应用打开的时间；她还没打过招呼时有值，打过（或不需要打）之后为 null
  final DateTime? appOpenedAt;

  /// 现在正在某个固定时刻里（早安、饭点、晚安），而且今天这一次还没说过
  final bool dailyDue;

  /// 有一件你说过的事该关心或该问结果了
  final bool followUpDue;

  /// 看剧陪伴下允许在全屏视频场景主动搭话（游戏/看剧高频陪聊开启）。
  final bool allowWatching;

  /// 游戏陪伴与看剧陪伴下的高频看屏互动节奏（22~34 秒即可围绕画面找话说）。
  final bool activeScreenCompanion;

  /// 用户自定义（并按角色性格系数缩放后）的主动开口间隔区间（秒）。
  final int? proactiveMinSeconds;
  final int? proactiveMaxSeconds;
}

/// 主动搭话的时机策略：先由这些本地规则挑出时机，再把“说不说、说什么”
/// 交给模型决定。规则只回答“现在适不适合开口”，不产生任何文案。
class ProactivePolicy {
  const ProactivePolicy();

  // 档位 0~2 是设置里的“话多程度”；3 只给游戏陪伴用（像队友一样勤）。
  static const _minGapMinutes = [8, 4, 2, 1];
  static const _silenceMinutes = [20, 10, 5, 2];
  static const _appSwitchChance = [0.0, 0.35, 0.7, 0.0];

  /// 应用打开后过这么久她才开口：等形象加载完、挥完手。
  static const openGreetingDelay = Duration(seconds: 8);

  /// 打开应用超过这么久还没轮到她开口（你一直在说话、在开会），这次招呼就不打了。
  static const openGreetingWindow = Duration(minutes: 3);

  /// 被无视得越多退得越远，最多拉长到 4 倍。
  static int backoff(int ignoredCount) {
    if (ignoredCount <= 0) return 1;
    if (ignoredCount == 1) return 2;
    return 4;
  }

  static Duration minGap(int talkativeness, int ignoredCount) => Duration(
      minutes:
          _minGapMinutes[talkativeness.clamp(0, 3)] * backoff(ignoredCount));

  static Duration silenceThreshold(
      int talkativeness, int ignoredCount, double jitter) {
    final base =
        _silenceMinutes[talkativeness.clamp(0, 3)] * backoff(ignoredCount);
    // 上下浮动 20%，免得她像闹钟一样准点开口
    return Duration(seconds: (base * 60 * (0.8 + 0.4 * jitter)).round());
  }

  static bool _isLateNight(DateTime now) {
    final minutes = now.hour * 60 + now.minute;
    return minutes >= 30 && minutes < 5 * 60;
  }

  /// 返回这一刻的开口起因；不该开口时返回 null。
  ProactiveTrigger? decide(ProactiveInput input) {
    if (input.muted || input.busy) return null;
    // 开会、人不在：一律不打扰；全屏视频仅在明确开启「看剧陪伴」时主动陪聊
    if (input.mode == ScreenMode.quiet ||
        (input.mode == ScreenMode.watching && !input.allowWatching) ||
        input.mode == ScreenMode.away) {
      return null;
    }
    final now = input.now;
    final lastUser = input.lastUserMessageAt;

    // 0. 你刚打开应用：等她挥完手就先开口。你已经先说话了就不用她再打招呼。
    final opened = input.appOpenedAt;
    if (opened != null &&
        lastUser == null &&
        now.difference(opened) >= openGreetingDelay &&
        now.difference(opened) <= openGreetingWindow) {
      return ProactiveTrigger.appOpen;
    }

    final hasCustomRange =
        input.proactiveMinSeconds != null && input.proactiveMaxSeconds != null;
    final customMin =
        hasCustomRange ? input.proactiveMinSeconds!.clamp(8, 600) : 0;
    final customMax =
        hasCustomRange ? input.proactiveMaxSeconds!.clamp(customMin, 600) : 0;
    final double customScale = !hasCustomRange || input.activeScreenCompanion
        ? 1.0
        : input.ignoredCount <= 0
            ? 1.0
            : input.ignoredCount == 1
                ? 1.35
                : 1.8;

    // 刚启动或刚切换陪伴：自定义秒数下预热 8~15 秒即可进入正常陪伴节奏
    final warmup = hasCustomRange
        ? Duration(seconds: customMin.clamp(8, 15))
        : input.activeScreenCompanion
            ? const Duration(seconds: 15)
            : const Duration(minutes: 1);
    if (now.difference(input.sessionStartedAt) < warmup &&
        input.returnedAt == null) {
      return null;
    }
    // 你们正聊着，不插话
    final chatCooldown = hasCustomRange
        ? Duration(seconds: customMin.clamp(8, 20))
        : input.activeScreenCompanion
            ? const Duration(seconds: 15)
            : const Duration(seconds: 45);
    if (lastUser != null && now.difference(lastUser) < chatCooldown) {
      return null;
    }
    final lastAssistant = input.lastAssistantAt;
    if (lastAssistant != null &&
        now.difference(lastAssistant) < chatCooldown) {
      return null;
    }

    final gap = hasCustomRange
        ? Duration(seconds: (customMin * customScale).round())
        : input.activeScreenCompanion
            ? const Duration(seconds: 25)
            : minGap(input.talkativeness, input.ignoredCount);
    final declineGap = hasCustomRange
        ? Duration(seconds: (customMin ~/ 2).clamp(8, 240))
        : input.activeScreenCompanion
            ? const Duration(seconds: 15)
            : gap ~/ 2;
    final lastProactive = input.lastProactiveAt;
    final lastDeclined = input.lastDeclinedAt;
    final gapPassed =
        lastProactive == null || now.difference(lastProactive) >= gap;
    // 她刚决定过“不说”，隔半个间隔（游戏/看剧 15 秒）再问她
    final declinePassed =
        lastDeclined == null || now.difference(lastDeclined) >= declineGap;
    // 这几种起因比其他的宽松：只要求离上次开口超过两分钟
    final shortGapPassed = lastProactive == null ||
        now.difference(lastProactive) >= const Duration(minutes: 2);

    // 1. 你回来了
    final returned = input.returnedAt;
    if (returned != null &&
        now.difference(returned) >= const Duration(seconds: 3) &&
        now.difference(returned) <= const Duration(minutes: 2) &&
        shortGapPassed) {
      return ProactiveTrigger.returned;
    }

    // 2. 你说过的事快到了 / 刚过去：这是她记在心上的事，不受“话多程度”限制
    if (input.followUpDue && shortGapPassed && declinePassed) {
      return ProactiveTrigger.followUp;
    }

    // 3. 早安、饭点、晚安：一天一次，也不受“话多程度”限制
    if (input.dailyDue && shortGapPassed && declinePassed) {
      return ProactiveTrigger.daily;
    }

    if (!gapPassed || !declinePassed) return null;

    // 4. 深夜提醒，一晚一次
    final lastLate = input.lastLateNightAt;
    if (_isLateNight(now) &&
        (lastLate == null ||
            now.difference(lastLate) >= const Duration(hours: 12))) {
      return ProactiveTrigger.lateNight;
    }

    // 5. 久坐提醒，90 分钟一次
    final lastRest = input.lastRestReminderAt;
    if (now.difference(input.sessionStartedAt) >=
            const Duration(minutes: 90) &&
        (lastRest == null ||
            now.difference(lastRest) >= const Duration(minutes: 90))) {
      return ProactiveTrigger.longSession;
    }

    // 6. 刚换应用：等你在新应用里待稳 20 秒，过了 3 分钟就不算“刚换”
    final switched = input.appSwitchedAt;
    if (switched != null &&
        input.mode == ScreenMode.normal &&
        now.difference(switched) >= const Duration(seconds: 20) &&
        now.difference(switched) <= const Duration(minutes: 3) &&
        input.jitter < _appSwitchChance[input.talkativeness.clamp(0, 3)]) {
      return ProactiveTrigger.appSwitch;
    }

    // 7. 好一阵没说话（支持用户设定的 [min, max] 秒数区间及角色系数）
    var quietSince = input.sessionStartedAt;
    for (final time in [lastUser, lastAssistant, lastProactive]) {
      if (time != null && time.isAfter(quietSince)) quietSince = time;
    }
    final silenceWindow = hasCustomRange
        ? Duration(
            seconds: ((customMin + (customMax - customMin) * input.jitter) *
                    customScale)
                .round())
        : input.activeScreenCompanion
            ? Duration(seconds: (22 + 12 * input.jitter).round())
            : silenceThreshold(
                input.talkativeness, input.ignoredCount, input.jitter);
    if (now.difference(quietSince) >= silenceWindow) {
      return ProactiveTrigger.silence;
    }
    return null;
  }

  /// 一天里固定时刻的起因说明。
  static String dailyText(DailyMoment moment) => switch (moment) {
        DailyMoment.morning =>
          '现在是早上，今天你还没跟我说过早安。说声早安，可以顺口问一句睡得怎么样、今天有什么安排；'
              '刚才聊天里已经说过了就换一句别的关心。',
        DailyMoment.lunch => '到午饭时间了。随口问一句吃了没、打算吃什么，或者提醒我别饿着。',
        DailyMoment.dinner => '到晚饭时间了。随口问一句吃了没、吃的什么，或者提醒我按时吃饭。',
        DailyMoment.night =>
          '时间不早了。说句晚安之类的话，提醒我早点休息；我要是还在忙，就让我别熬太晚。',
      };

  /// 这种起因是不是“这次要开口”的：打开应用的招呼、固定时刻、记挂的事、摸头戳脸，
  /// 都不该被她自己一句“没什么可说的”省掉。
  static bool insists(ProactiveTrigger trigger) =>
      trigger == ProactiveTrigger.appOpen ||
      trigger == ProactiveTrigger.daily ||
      trigger == ProactiveTrigger.followUp;

  /// 写进提示词里的起因说明。
  ///
  /// [working]：用户开着“工作陪伴”。[detail]：[ProactiveTrigger.appOpen]、
  /// [ProactiveTrigger.daily]、[ProactiveTrigger.followUp] 的具体说明，由调用方按当时的情况写好。
  static String reasonText(ProactiveTrigger trigger, ScreenMode mode,
      {bool working = false, bool watching = false, String? detail}) {
    final gaming = mode == ScreenMode.gaming;
    if (working && trigger == ProactiveTrigger.silence) {
      return '我在工作，我们有一阵没说话了。只在值得说的时候开口，说话要短，别打断我的思路；'
          '没什么可说的就不说。';
    }
    return switch (trigger) {
      ProactiveTrigger.appOpen => detail ?? '我刚打开应用，来到你面前。先跟我打个招呼。',
      ProactiveTrigger.daily => detail ?? '到了该关心我一句的时候。',
      ProactiveTrigger.followUp => detail ?? '我之前说过的一件事到时候了，关心我一句。',
      ProactiveTrigger.returned => '我离开电脑一阵子，刚刚回来。',
      ProactiveTrigger.lateNight => '已经是深夜了，我还在用电脑。',
      ProactiveTrigger.longSession => '我已经连续用电脑一个半小时以上了。',
      ProactiveTrigger.appSwitch => '我刚换到了另一个应用。',
      ProactiveTrigger.workStuck => '同一个报错我已经盯了好几分钟${detail == null ? '' : '：$detail'}。'
          '你看出来问题在哪就轻轻提一处，看不出来就陪我一句，别装懂，也别说“加油”。',
      ProactiveTrigger.workSolved => '刚才困住我好一阵的那个报错没了，应该是解决了。替我高兴一句，很短，说完就让我继续。',
      ProactiveTrigger.workBreather => '我一口气忙了快半个小时，刚停下手。趁这个空当轻轻说一句，'
          '可以提一件具体的小事（喝水、站起来、看看窗外），别问我累不累，也别说教。',
      ProactiveTrigger.silence => watching
          ? '我们在开「看剧陪伴」一起看视频/电影，你刚看了最新的屏幕画面。'
              '看到剧情、角色、台词、弹幕或任何好玩的地方就直接主动跟我就画面聊一句，自然简短有共鸣，speak 填 true；'
              '只有画面完全静止没内容可聊时才不说。'
          : gaming
              ? '我在打游戏，你作为搭档正在实时看我的游戏画面。'
                  '根据屏幕里正在发生的事（操作、战况、血量、地图或搞笑细节）主动挑有意思的点聊一句，短促口语有情绪，遇到想说的就直接说（speak 填 true）；'
                  '只有在画面完全没变化时才不说。'
              : '我们有一阵没说话了。按你的角色性格主动找我闲聊一句：可以随口分享个小念头、撒娇、调侃、关心近况或者抛个好玩的话题，自然有活人感，speak 填 true；只有刚聊完还没缓过来时才不说。',
    };
  }
}
