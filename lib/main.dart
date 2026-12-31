import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'data/api_keys.dart';
import 'data/app_log.dart';
import 'data/backup_service.dart';
import 'data/desktop_bridge.dart';
import 'data/storage_service.dart';
import 'data/voice_log.dart';
import 'domain/chat_provider.dart' show switchToAutoModels;
import 'domain/appearance.dart';
import 'domain/character_provider.dart';
import 'domain/background_provider.dart';
import 'domain/companion/companion_controller.dart';
import 'domain/companion/companion_settings.dart';
import 'domain/data_safety.dart';
import 'presentation/pages/onboarding_page.dart';
import 'presentation/pages/splash_page.dart';
import 'presentation/pages/startup_error_page.dart';
import 'presentation/widgets/glass.dart';

late StorageService globalStorageService;

/// 只有真实启动的应用才开启桌面陪伴；测试直接挂载 [AiGirlfriendApp] 时保持关闭，
/// 不会有定时器、托盘或麦克风被拉起来。
bool companionAutoStart = false;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final documents = (await getApplicationDocumentsDirectory()).path;
  AppLog.init(documents);
  AppLog.install();
  _installErrorWidget();
  await _launch(BackupService(documents));
}

/// 打开数据、启动界面；数据打不开时显示说明页，可以重试或换回备份。
Future<void> _launch(BackupService backups) async {
  BackupInfo? restored;
  // 数据的钥匙由 Windows 加密保管，打开数据之前就要用到
  final desktopBridge = createDesktopBridge();
  try {
    // 要在打开数据库之前：恢复要换文件，备份要复制完整的文件
    restored = await backups.applyPendingRestore();
    BackupInfo? daily;
    try {
      daily = await backups.dailyIfNeeded();
    } catch (error, stack) {
      // 备份失败（磁盘满、没权限）不该拦着不让聊天
      AppLog.error('备份', error, stack);
    }
    await Hive.initFlutter();
    globalStorageService = StorageService();
    await globalStorageService.init(bridge: desktopBridge);
    await switchToAutoModels(globalStorageService);
    await introduceRoomOnce(globalStorageService);
    await CompanionSettings.adoptEitherCtrlOnce(globalStorageService);
    if (daily != null && globalStorageService.migratedSecrets) {
      await backups.refreshSettings(daily);
    }
  } catch (error, stack) {
    AppLog.error('启动', error, stack);
    await Hive.close();
    runApp(StartupErrorApp(
        key: UniqueKey(),
        error: error,
        backups: backups,
        onRetry: () => _launch(backups)));
    return;
  }

  companionAutoStart = desktopBridge.isSupported;
  if (desktopBridge.isSupported) {
    // 语音对话的诊断日志（文档/ai_girlfriend_logs/voice.log）
    await VoiceLog.init(backups.documents);
  }

  runApp(
    ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(globalStorageService),
        desktopBridgeProvider.overrideWithValue(desktopBridge),
        backupServiceProvider.overrideWithValue(backups),
        restoredBackupProvider.overrideWith((ref) => restored),
      ],
      child: const AiGirlfriendApp(),
    ),
  );
}

/// 某个组件画不出来时，正式版里只在那一块显示一句话，不是一整片灰。
void _installErrorWidget() {
  if (!kReleaseMode) return;
  ErrorWidget.builder = (details) => Center(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text('这里出了点问题，重新打开这个页面试试',
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontSize: 13,
                  color: AppTheme.textSecondary)),
        ),
      );
}

class AiGirlfriendApp extends ConsumerStatefulWidget {
  const AiGirlfriendApp({super.key});

  @override
  ConsumerState<AiGirlfriendApp> createState() => _AiGirlfriendAppState();
}

class _AiGirlfriendAppState extends ConsumerState<AiGirlfriendApp>
    with WidgetsBindingObserver {
  late final bool _firstRun;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppTheme.isDark = _wantsDark(ref.read(themeModeProvider));
    _firstRun = _needsOnboarding(globalStorageService);
    // 一次性初始化全局状态，避免在 build 中反复用 microtask 设置（Riverpod 反模式）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final storedId = globalStorageService.currentCharacterId;
      if (storedId != null) {
        ref.read(currentCharacterIdProvider.notifier).state = storedId;
      }
      loadBackgroundChoice(ref);
      if (companionAutoStart) {
        ref.read(companionControllerProvider).start();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// 没填过语言模型的密钥、也没聊过天，才算第一次用。
  static bool _needsOnboarding(StorageService storage) {
    if (storage.getSetting<bool>(AppConstants.onboardedKey) == true) {
      return false;
    }
    final keys = ApiKeys(storage);
    return !ApiKeys.legacyKeys.keys.any(keys.has) &&
        storage.messagesBox.isEmpty;
  }

  bool _wantsDark(ThemeMode mode) => switch (mode) {
        ThemeMode.dark => true,
        ThemeMode.light => false,
        ThemeMode.system =>
          WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
      };

  @override
  void didChangePlatformBrightness() =>
      _applyBrightness(ref.read(themeModeProvider));

  /// 切换深浅色。颜色是按 [AppTheme.isDark] 现取的，不走 InheritedWidget，
  /// 所以把整棵树标成要重建（只重建，不重新创建：形象页面不会重新加载）。
  void _applyBrightness(ThemeMode mode) {
    final dark = _wantsDark(mode);
    if (dark == AppTheme.isDark) return;
    setState(() => AppTheme.isDark = dark);
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(themeModeProvider, (_, next) => _applyBrightness(next));
    // 记住选的是谁，下次打开还是她（原来没存，每次都回到第一个角色）
    ref.listen(currentCharacterIdProvider, (_, id) {
      if (id != globalStorageService.currentCharacterId) {
        unawaited(
            globalStorageService.setSetting(AppConstants.currentCharKey, id));
      }
    });
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.current,
      // 所有页面共用一层柔光背景；各页的 Scaffold 是透明的，卡片半透明
      builder: (context, child) => Consumer(
          builder: (context, ref, child) => GlassBackdrop(
              visible: !ref.watch(companionControllerProvider
                  .select((companion) => companion.seeThrough)),
              child: child!),
          child: child ?? const SizedBox.shrink()),
      home: _firstRun ? const OnboardingPage() : const SplashPage(),
    );
  }
}
