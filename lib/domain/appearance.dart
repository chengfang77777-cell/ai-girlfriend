import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import 'character_provider.dart';

/// 外观：跟随系统 / 浅色 / 深色。默认浅色（一直以来的样子），由你自己切换。
final themeModeProvider = StateProvider<ThemeMode>((ref) {
  final saved = ref
      .read(storageServiceProvider)
      .getSetting<String>(AppConstants.themeModeKey);
  return ThemeMode.values
      .firstWhere((mode) => mode.name == saved, orElse: () => ThemeMode.light);
});

void saveThemeMode(WidgetRef ref, ThemeMode mode) {
  ref.read(themeModeProvider.notifier).state = mode;
  ref
      .read(storageServiceProvider)
      .setSetting(AppConstants.themeModeKey, mode.name);
}
