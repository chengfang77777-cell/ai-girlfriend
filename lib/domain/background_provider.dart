import 'dart:async';

import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/backgrounds.dart';
import '../core/constants.dart';
import '../core/rooms.dart';
import '../data/storage_service.dart';
import '../data/user_profile.dart';
import 'companion/daily_life.dart';
import 'companion/world_context.dart';
import 'character_provider.dart';

/// 当前背景ID状态
final backgroundIdProvider = StateProvider<String?>((ref) => null);

final backgroundMotionProvider = StateProvider<BackgroundMotion>((ref) {
  final saved = ref
      .read(storageServiceProvider)
      .getSetting<String>(AppConstants.backgroundMotionKey);
  return BackgroundMotion.values.firstWhere((mode) => mode.name == saved,
      orElse: () => BackgroundMotion.gentle);
});

void saveBackgroundMotion(WidgetRef ref, BackgroundMotion mode) {
  ref.read(backgroundMotionProvider.notifier).state = mode;
  ref
      .read(storageServiceProvider)
      .setSetting(AppConstants.backgroundMotionKey, mode.name);
}

/// 背景变化通知器（用于触发VRM viewer更新）
final backgroundChangeProvider = StateProvider<int>((ref) => 0);

/// 用户选的房间光线：null 是跟着时间走
final roomLightChoiceProvider = StateProvider<RoomLight?>((ref) {
  final saved = ref
      .read(storageServiceProvider)
      .getSetting<String>(AppConstants.roomLightKey);
  return RoomLight.values.where((light) => light.name == saved).firstOrNull;
});

void saveRoomLight(WidgetRef ref, RoomLight? light) {
  ref.read(roomLightChoiceProvider.notifier).state = light;
  ref
      .read(storageServiceProvider)
      .setSetting(AppConstants.roomLightKey, light?.name ?? 'auto');
}

/// 用户选的窗外天气：null 是跟着所在城市的真实天气
final roomWeatherChoiceProvider = StateProvider<RoomWeather?>((ref) {
  final saved = ref
      .read(storageServiceProvider)
      .getSetting<String>(AppConstants.roomWeatherKey);
  return RoomWeather.values.where((kind) => kind.name == saved).firstOrNull;
});

void saveRoomWeather(WidgetRef ref, RoomWeather? kind) {
  ref.read(roomWeatherChoiceProvider.notifier).state = kind;
  ref
      .read(storageServiceProvider)
      .setSetting(AppConstants.roomWeatherKey, kind?.name ?? 'auto');
}

/// 她窗外此刻的天气。跟着真实天气时每 10 分钟看一次，过期了就重新查；没填城市就一直是晴天。
final roomWeatherProvider = Provider<RoomWeather>((ref) {
  final forced = ref.watch(roomWeatherChoiceProvider);
  if (forced != null) return forced;
  final storage = ref.watch(storageServiceProvider);
  if (ref.watch(currentRoomProvider) == null ||
      WorldContext.configuredCity(storage).isEmpty) {
    return RoomWeather.clear;
  }
  var gone = false;
  final timer = Timer(const Duration(minutes: 10), ref.invalidateSelf);
  ref.onDispose(() {
    gone = true;
    timer.cancel();
  });
  final kind = WorldContext.cachedWindowWeather(storage);
  if (kind != null) return _lastWeather = kind;
  unawaited(WorldContext.refreshWeather(storage, needCode: true).then((found) {
    if (found != null && !gone) ref.invalidateSelf();
  }));
  // 查到之前先保持上一次的样子，不要闪回晴天
  return _lastWeather;
});
RoomWeather _lastWeather = RoomWeather.clear;

/// 今天房间里过什么节；平常日子是 null。每 10 分钟看一次，过了零点自己换。
final roomFestivalProvider = Provider<RoomFestival?>((ref) {
  final timer = Timer(const Duration(minutes: 10), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return WorldContext.roomFestival(DateTime.now(),
      about: UserProfile.load(ref.watch(storageServiceProvider)));
});

/// 她现在待的 3D 房间；没有房间、或者选了 2D 背景时为 null。
final currentRoomProvider = Provider<({String id, String name, String model})?>((ref) {
  final chosen = ref.watch(backgroundIdProvider);
  if (chosen != null && chosen != Rooms.backgroundId) return null;
  return Rooms.of(ref.watch(currentCharacterProvider));
});

/// 房间里此刻的光线。跟着时间走时每分钟看一次，变了才通知。
final roomLightProvider = Provider<RoomLight>((ref) {
  final forced = ref.watch(roomLightChoiceProvider);
  if (forced != null) return forced;
  final character = ref.watch(currentCharacterProvider);
  final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  final now = DateTime.now();
  return Rooms.lightAt(now,
      asleep: character != null &&
          DailyLife.at(character, now,
                  storage: ref.read(storageServiceProvider))
              .asleep);
});

/// 页面上 2D 背景用哪张。在房间里时它不显示，房间加载不出来才露出来，所以给角色默认的那张。
final flatBackgroundIdProvider = Provider<String>((ref) {
  if (ref.watch(currentRoomProvider) == null) {
    return ref.watch(currentBackgroundProvider).id;
  }
  final character = ref.watch(currentCharacterProvider);
  return PresetBackgrounds.getCharacterDefault(character?.name ?? '').id;
});

/// 获取当前角色的背景配置
final currentBackgroundProvider = Provider<BackgroundConfig>((ref) {
  final room = ref.watch(currentRoomProvider);
  if (room != null) {
    final light = ref.watch(roomLightProvider);
    return BackgroundConfig(
      id: Rooms.backgroundId,
      name: room.name,
      description: '她自己的房间，光线跟着时间走',
      gradientColors: light.dark
          ? const [Color(0xFF2A3052), Color(0xFF6B4630)]
          : const [Color(0xFFDDEBF5), Color(0xFFC9A578)],
      dark: light.dark,
    );
  }
  final chosen = ref.watch(backgroundIdProvider);
  // 选的是房间，但这个角色没有房间：用她默认的 2D 背景
  final bgId = chosen == Rooms.backgroundId ? null : chosen;
  final currentChar = ref.watch(currentCharacterProvider);

  // 如果用户手动选择了背景
  if (bgId != null) {
    return PresetBackgrounds.getById(bgId) ?? PresetBackgrounds.dreamyStarry;
  }

  // 否则使用角色默认背景
  if (currentChar != null) {
    return PresetBackgrounds.getCharacterDefault(currentChar.name);
  }

  return PresetBackgrounds.dreamyStarry;
});

/// 保存用户的背景选择
void saveBackgroundChoice(WidgetRef ref, String bgId) {
  ref.read(backgroundIdProvider.notifier).state = bgId;
  // 触发背景变化通知
  ref.read(backgroundChangeProvider.notifier).state++;
  final storage = ref.read(storageServiceProvider);
  storage.setSetting(AppConstants.backgroundKey, bgId);
}

/// 照相棚里换背景只是拍照用，不存；退出时用 [restoreBackgroundChoice] 换回平时的。
void previewBackground(WidgetRef ref, String bgId) {
  ref.read(backgroundIdProvider.notifier).state = bgId;
  ref.read(backgroundChangeProvider.notifier).state++;
}

void restoreBackgroundChoice(WidgetRef ref) {
  final saved = ref
      .read(storageServiceProvider)
      .getSetting<String>(AppConstants.backgroundKey);
  if (ref.read(backgroundIdProvider) == saved) return;
  ref.read(backgroundIdProvider.notifier).state = saved;
  ref.read(backgroundChangeProvider.notifier).state++;
}

/// 重置为用户未选择背景（使用角色默认背景）
void resetBackgroundChoice(WidgetRef ref) {
  ref.read(backgroundIdProvider.notifier).state = null;
  // 触发背景变化通知，让 VRM viewer 即时刷新
  ref.read(backgroundChangeProvider.notifier).state++;
  final storage = ref.read(storageServiceProvider);
  storage.setSetting(AppConstants.backgroundKey, null);
}

/// 有了 3D 房间以后第一次打开（七个角色都有房间时换了记号，会再来一次）：以前选过的 2D 背景清掉一次，让她先待在自己房间里。
/// 之后再选什么就一直是什么。启动时、界面出来之前调用。
Future<void> introduceRoomOnce(StorageService storage) async {
  if (storage.getSetting<bool>(AppConstants.roomIntroducedKey) == true) return;
  await storage.setSetting(AppConstants.backgroundKey, null);
  await storage.setSetting(AppConstants.roomIntroducedKey, true);
}

/// 加载用户的背景选择
void loadBackgroundChoice(WidgetRef ref) {
  final storage = ref.read(storageServiceProvider);
  final bgId = storage.getSetting<String>(AppConstants.backgroundKey);
  if (bgId != null) {
    ref.read(backgroundIdProvider.notifier).state = bgId;
  }
}
