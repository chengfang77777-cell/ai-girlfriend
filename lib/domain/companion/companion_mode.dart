/// 她现在以哪种方式陪着你。
///
/// 只有 [work]、[game]、[watch] 会把屏幕截图发给视觉模型；[chat] 下既不截图，
/// 也不把窗口标题、应用名写进提示词。每次启动都从 [chat] 开始，不记住上次的选择。
enum CompanionMode {
  chat,
  work,
  game,
  watch;

  /// 是否会看屏幕
  bool get watchesScreen =>
      this == CompanionMode.work ||
      this == CompanionMode.game ||
      this == CompanionMode.watch;

  String get label => switch (this) {
        CompanionMode.chat => '聊天',
        CompanionMode.work => '工作陪伴',
        CompanionMode.game => '游戏陪伴',
        CompanionMode.watch => '看剧陪伴',
      };

  /// 没有新变化时，隔多久再看一次屏幕。
  Duration get noteInterval => switch (this) {
        CompanionMode.game => const Duration(seconds: 20),
        CompanionMode.watch => const Duration(seconds: 90),
        _ => const Duration(seconds: 60),
      };

  /// 主动搭话的档位（见 ProactivePolicy）：工作时话最少，游戏时最勤。
  int talkativeness(int userSetting) => switch (this) {
        CompanionMode.chat => userSetting,
        CompanionMode.work => 0,
        CompanionMode.game => 3,
        CompanionMode.watch => 1,
      };

  /// 写进提示词，告诉她现在是什么场合、该怎么说话。
  String? get brief => switch (this) {
        CompanionMode.chat => null,
        CompanionMode.work => '我开了「工作陪伴」：你在旁边安静地陪我工作，能看到我的屏幕。'
            '少说话，别打断我的思路；看到我卡住、忙完一段、或者坐太久了，再轻轻说一句。'
            '我主动找你时可以多聊几句。',
        CompanionMode.game => '我开了「游戏陪伴」：你像一起开黑的队友，能看到我的游戏画面。'
            '说话要短、口语、有情绪，可以叫好、吐槽、提醒、帮我看局势，'
            '别在紧张的时候长篇大论，也别每次都说差不多的话。',
        CompanionMode.watch => '我开了「看剧陪伴」：你在旁边陪我一起看电影或追剧，能看到我的屏幕画面。'
            '偶尔跟着剧情轻轻吐槽或感叹一两句，不要剧透、也别在关键台词时一直打断我。',
      };
}
