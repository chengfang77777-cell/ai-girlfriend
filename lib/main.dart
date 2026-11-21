import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'core/theme.dart';
import 'data/desktop_bridge.dart';
import 'data/storage_service.dart';
import 'data/voice_log.dart';
import 'domain/character_provider.dart';
import 'domain/background_provider.dart';
import 'domain/companion/companion_controller.dart';
import 'presentation/pages/splash_page.dart';
import 'presentation/widgets/glass.dart';

late StorageService globalStorageService;

/// 只有真实启动的应用才开启桌面陪伴；测试直接挂载 [AiGirlfriendApp] 时保持关闭，
/// 不会有定时器、托盘或麦克风被拉起来。
bool companionAutoStart = false;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();

  final desktopBridge = createDesktopBridge();
  globalStorageService = StorageService();
  await globalStorageService.init(bridge: desktopBridge);
  companionAutoStart = desktopBridge.isSupported;
  if (desktopBridge.isSupported) {
    // 语音对话的诊断日志（文档/ai_girlfriend_logs/voice.log）
    await VoiceLog.init((await getApplicationDocumentsDirectory()).path);
  }

  runApp(
    ProviderScope(
      overrides: [
        storageServiceProvider.overrideWithValue(globalStorageService),
        desktopBridgeProvider.overrideWithValue(desktopBridge),
      ],
      child: const AiGirlfriendApp(),
    ),
  );
}

class AiGirlfriendApp extends ConsumerStatefulWidget {
  const AiGirlfriendApp({super.key});

  @override
  ConsumerState<AiGirlfriendApp> createState() => _AiGirlfriendAppState();
}

class _AiGirlfriendAppState extends ConsumerState<AiGirlfriendApp> {
  @override
  void initState() {
    super.initState();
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
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI 女友',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      // 所有页面共用一层柔光背景；各页的 Scaffold 是透明的，卡片半透明
      builder: (context, child) =>
          GlassBackdrop(child: child ?? const SizedBox.shrink()),
      home: const SplashPage(),
    );
  }
}
