import 'package:flutter/material.dart';

import '../../domain/companion/game_state/cs2_config_installer.dart';

/// 设置里“CS2 战况接口”一行：看装没装，点一下装上。
class Cs2ConfigTile extends StatefulWidget {
  const Cs2ConfigTile({super.key, this.installer});

  final Cs2ConfigInstaller? installer;

  @override
  State<Cs2ConfigTile> createState() => _Cs2ConfigTileState();
}

class _Cs2ConfigTileState extends State<Cs2ConfigTile> {
  late final _installer = widget.installer ?? Cs2ConfigInstaller();
  bool? _installed;
  bool _working = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    bool installed;
    try {
      installed = await _installer.isInstalled();
    } catch (_) {
      installed = false;
    }
    if (mounted) setState(() => _installed = installed);
  }

  Future<void> _install() async {
    setState(() => _working = true);
    final result = await _installer.install();
    if (!mounted) return;
    setState(() {
      _working = false;
      _message = result.message;
      if (result.ok) _installed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final installed = _installed ?? false;
    return ListTile(
      leading: const Icon(Icons.cable_rounded),
      title: const Text('CS2 战况接口'),
      subtitle: Text(_message ??
          (installed
              ? '已装好，她能准确知道你的血量、比分和击杀'
              : '往 CS2 目录放一个官方接口的配置文件，她就能准确知道你的血量、比分和击杀')),
      trailing: installed
          ? const Icon(Icons.check_rounded)
          : FilledButton.tonal(
              onPressed: _working || _installed == null ? null : _install,
              child: const Text('装上')),
    );
  }
}
