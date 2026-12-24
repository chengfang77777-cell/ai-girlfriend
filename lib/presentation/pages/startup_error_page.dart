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
                            builder: (context) => Text('聊天数据没能打开',
                                style:
                                    Theme.of(context).textTheme.headlineSmall)),
                        const SizedBox(height: 10),
                        Text(
                            _locked
                                ? '可能是应用已经开着一个了（看看任务栏右下角的托盘图标），关掉它再重试。你的数据没有被改动。'
                                : '数据文件认不出来，可能是换过电脑或 Windows 账户，也可能是文件坏了。文件原样留着，没有被改动。'
                                    '可以先重试；还是不行的话，换回最近的备份，或者从头开始。',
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
                                child: const Text('从头开始（旧文件移到一边，不删）')),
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
