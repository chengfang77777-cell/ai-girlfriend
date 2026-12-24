import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/app_log.dart';
import '../../data/backup_service.dart';
import '../../data/data_transfer.dart';
import '../../domain/background_provider.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';
import '../../domain/companion/companion_controller.dart';
import '../../domain/data_safety.dart';

/// 设置页「数据」里的导出和导入：换电脑、换账户时用。
///
/// 本机的备份是加密的，只有这个 Windows 账户打得开；导出的是普通文件，哪里都能导入。
class DataTransferCard extends ConsumerStatefulWidget {
  const DataTransferCard({super.key});

  @override
  ConsumerState<DataTransferCard> createState() => _DataTransferCardState();
}

class _DataTransferCardState extends ConsumerState<DataTransferCard> {
  bool _withKeys = false;
  bool _busy = false;

  static const _filter = 'JSON 文件 (*.json)|*.json|所有文件 (*.*)|*.*';

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(String what, Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (error, stack) {
      AppLog.error(what, error, stack);
      _notice('$what没有成功');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run('导出', () async {
        final now = DateTime.now();
        final day = '${now.year}${now.month.toString().padLeft(2, '0')}'
            '${now.day.toString().padLeft(2, '0')}';
        final path = await ref.read(desktopBridgeProvider).saveFile(
            title: '导出数据', defaultName: 'ai_girlfriend_$day.json', filter: _filter);
        if (path == null || path.isEmpty) return;
        final json = DataTransfer(ref.read(storageServiceProvider))
            .exportJson(includeApiKeys: _withKeys);
        await File(path).writeAsString(json, flush: true);
        _notice('已导出到 $path');
      });

  Future<void> _import() => _run('导入', () async {
        final path = await ref
            .read(desktopBridgeProvider)
            .pickFile(title: '选择要导入的文件', filter: _filter);
        if (path == null || path.isEmpty) return;
        final raw = await File(path).readAsString();
        if (!mounted) return;
        // 导入会盖掉同名的设置：先留一份
        await backupNow(ProviderScope.containerOf(context, listen: false),
            BackupReason.beforeRestore);
        final done = await DataTransfer(ref.read(storageServiceProvider))
            .importJson(raw);
        ref.read(characterNotifierProvider.notifier).refresh();
        ref.read(messageRefreshProvider.notifier).state++;
        ref.read(apiKeysVersionProvider.notifier).state++;
        ref.read(customLlmVersionProvider.notifier).state++;
        loadBackgroundChoice(ref);
        _notice('已导入 ${done.characters} 个角色、${done.messages} 条消息、'
            '${done.settings} 项设置');
      });

  @override
  Widget build(BuildContext context) {
    final ready = ref.watch(desktopBridgeProvider).isSupported && !_busy;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('导出和导入',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(height: 6),
          Text('换电脑时用。上面的备份只有这台电脑的这个 Windows 账户打得开；这里导出的是没有加密的文件，请自己收好。',
              style: TextStyle(
                  color: AppTheme.textSecondary, fontSize: 13, height: 1.6)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('连同密钥一起导出'),
            subtitle: const Text('密钥会以明文写进文件，默认不带'),
            value: _withKeys,
            onChanged: (value) => setState(() => _withKeys = value),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 8, children: [
            FilledButton.tonalIcon(
                onPressed: ready ? _export : null,
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: const Text('导出')),
            OutlinedButton.icon(
                onPressed: ready ? _import : null,
                icon: const Icon(Icons.download_outlined, size: 18),
                label: const Text('导入')),
          ]),
        ]),
      ),
    );
  }
}
