import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/backup_service.dart';
import '../widgets/glass.dart';

/// 数据打不开时的界面（原来是一片空白）：说明原因，可以重试、换回最近的备份。
class StartupErrorApp extends StatefulWidget {
  const StartupErrorApp({
    super.key,
    required this.error,
    required this.backups,
    required this.onRetry,
  });

  final Object error;
  final BackupService backups;
  final Future<void> Function() onRetry;

  @override
  State<StartupErrorApp> createState() => _StartupErrorAppState();
}

class _StartupErrorAppState extends State<StartupErrorApp> {
  bool _busy = false;

  /// 数据文件被别的进程占着：多半是应用已经开着一个了
  bool get _locked =>
      widget.error is FileSystemException ||
      '${widget.error}'.toLowerCase().contains('lock');

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final latest = widget.backups.list().firstOrNull;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.current,
      home: GlassBackdrop(
        child: Scaffold(
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Builder(
                            builder: (context) => Text('无法打开聊天数据',
                                style:
                                    Theme.of(context).textTheme.headlineSmall)),
                        const SizedBox(height: 10),
                        Text(
                            _locked
                                ? '应用可能已在运行，请检查任务栏托盘图标，退出后重试。数据未被改动。'
                                : '无法识别数据文件。可能更换过电脑或 Windows 账户，或文件已损坏。原文件未被改动。'
                                    '请先重试。如仍无法打开，可以恢复最近的备份，或重新开始。',
                            style: TextStyle(
                                height: 1.7, color: AppTheme.textSecondary)),
                        const SizedBox(height: 22),
                        Wrap(spacing: 10, runSpacing: 10, children: [
                          FilledButton(
                              onPressed:
                                  _busy ? null : () => _run(widget.onRetry),
                              child: const Text('重试')),
                          if (latest != null && !_locked)
                            OutlinedButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(() async {
                                          await widget.backups
                                              .requestRestore(latest);
                                          await widget.onRetry();
                                        }),
                                child: Text(
                                    '恢复 ${latest.time.month} 月 ${latest.time.day} 日的备份')),
                          if (!_locked)
                            TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _run(() async {
                                          await widget.backups.setAside();
                                          await widget.onRetry();
                                        }),
                                child: const Text('重新开始（保留旧文件）')),
                        ]),
                      ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
