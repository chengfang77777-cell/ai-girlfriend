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
        CompanionMode.game || CompanionMode.watch => const Duration(seconds: 20),
        _ => const Duration(seconds: 60),
      };

  /// 主动搭话的档位（见 ProactivePolicy）：工作时话最少，游戏与看剧时活跃陪聊。
  int talkativeness(int userSetting) => switch (this) {
        CompanionMode.chat => userSetting,
        CompanionMode.work => 0,
        CompanionMode.game || CompanionMode.watch => 3,
      };

  /// 写进提示词，告诉她现在是什么场合、该怎么说话。
  String? get brief => switch (this) {
        CompanionMode.chat => null,
        CompanionMode.work => '我开了「工作陪伴」：你在旁边安静地陪我工作，能看到我的屏幕。'
            '少说话，别打断我的思路；看到我卡住、忙完一段、或者坐太久了，再轻轻说一句。'
            '我主动找你时可以多聊几句。',
        CompanionMode.game => '我开了「游戏陪伴」：你像坐在旁边一起开黑的队友/搭档，能实时看到我的游戏画面。'
            '多结合屏幕上正在发生的战况、操作、角色或好玩细节主动找我聊，说话简短口语有情绪——可以叫好、吐槽、提醒、分析局势，'
            '遇到想说的就直接开口，别一直憋着，也别每次都说差不多的话。',
        CompanionMode.watch => '我开了「看剧陪伴」：我们在旁边一起看电影或追剧/看视频，你能看到我的屏幕画面。'
            '看到有趣的弹幕梗、剧情反转、帅气/搞笑镜头或角色互动时，直接自然地跟我就画面聊两句、一起吐槽或感叹；'
            '说话轻快有共鸣，不要剧透后面的剧情，遇到想说的就直接说。',
      };
}
