import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup_service.dart';
import 'character_provider.dart';

/// 本机备份；测试和没有文件系统的平台上为 null。
final backupServiceProvider = Provider<BackupService?>((ref) => null);

/// 这次启动刚恢复了哪份备份，主页据此提示一声；没有时为 null。
final restoredBackupProvider = StateProvider<BackupInfo?>((ref) => null);

/// 立刻备份一份：先把没写完的写完再复制。失败返回 null（不拦着后面的操作）。
Future<BackupInfo?> backupNow(
    ProviderContainer container, BackupReason reason) async {
  final service = container.read(backupServiceProvider);
  if (service == null) return null;
  try {
    await container.read(storageServiceProvider).flush();
    return await service.create(reason);
  } catch (error) {
    debugPrint('[Backup] failed: $error');
    return null;
  }
}
