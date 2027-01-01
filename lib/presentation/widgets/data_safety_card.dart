import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/app_log.dart';
import '../../data/app_restart.dart';
import '../../data/backup_service.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/data_safety.dart';
import 'confirm_dialog.dart';

/// 设置页「数据」里的备份与恢复：立刻备份、看有哪些备份、换回某一份。
class DataSafetyCard extends ConsumerStatefulWidget {
  const DataSafetyCard({super.key});

  @override
  ConsumerState<DataSafetyCard> createState() => _DataSafetyCardState();
}

class _DataSafetyCardState extends ConsumerState<DataSafetyCard> {
  bool _busy = false;
  bool _showAll = false;

  /// 折起来时先显示几份
  static const _shown = 4;

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _backup() async {
    setState(() => _busy = true);
    final done = await backupNow(
        ProviderScope.containerOf(context, listen: false), BackupReason.manual);
    if (!mounted) return;
    setState(() => _busy = false);
    _notice(done == null ? '备份失败，请检查磁盘空间' : '备份完成');
  }

  Future<void> _restore(BackupService service, BackupInfo backup) async {
    final confirmed = await confirmAction(context,
        title: '恢复此备份',
        message: '聊天记录、角色、记忆和设置将恢复到 ${_time(backup.time)}。\n'
            '当前数据会先自动备份。恢复后应用将自动重启。',
        confirmLabel: '恢复并重启');
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await service.requestRestore(backup);
      await restartApp(ref.read(desktopBridgeProvider));
    } catch (error, stack) {
      AppLog.error('恢复备份', error, stack);
      if (mounted) setState(() => _busy = false);
      _notice('自动重启失败，请手动退出并重新打开，备份将在启动时恢复');
    }
  }

  static String _time(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year} 年 ${t.month} 月 ${t.day} 日 ${two(t.hour)}:${two(t.minute)}';
  }

  static String _size(int bytes) => bytes < 1024 * 1024
      ? '${(bytes / 1024).ceil()} KB'
      : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(backupServiceProvider);
    if (service == null) return const SizedBox.shrink();
    final all = service.list();
    final visible = _showAll ? all : all.take(_shown).toList();
    final logs = AppLog.directory;
    return Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ListTile(
          leading: const Icon(Icons.shield_outlined),
          title: const Text('自动备份'),
          subtitle: Text('每天首次启动时自动备份，保留最近 ${BackupService.keepDaily} 天。'
              '清除聊天记录前也会备份。备份仅保存在本机。'),
          trailing: FilledButton.tonal(
              onPressed: _busy ? null : _backup,
              child: Text(_busy ? '请稍等…' : '现在备份')),
        ),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 0, 20, 16),
            child: Text('暂无备份',
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          ),
        for (final backup in visible)
          Padding(
            padding: const EdgeInsets.fromLTRB(56, 0, 12, 0),
            child: Row(children: [
              Expanded(
                  child: Text(
                      '${_time(backup.time)}　${backup.reason.label} · ${_size(backup.bytes)}',
                      style: TextStyle(
                          fontSize: 13.5, color: AppTheme.textPrimary))),
              TextButton(
                  onPressed: _busy ? null : () => _restore(service, backup),
                  child: const Text('恢复')),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(44, 4, 12, 12),
          child: Wrap(children: [
            if (all.length > _shown)
              TextButton(
                  onPressed: () => setState(() => _showAll = !_showAll),
                  child: Text(_showAll ? '收起' : '全部 ${all.length} 份')),
            TextButton(
                onPressed: () => openFolder(service.root),
                child: const Text('打开备份文件夹')),
            if (logs != null)
              TextButton(
                  onPressed: () => openFolder(logs),
                  child: const Text('打开日志文件夹')),
          ]),
        ),
      ]),
    );
  }
}
