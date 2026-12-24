import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/constants.dart';

/// 一份备份：一个以时间命名的文件夹，里面是当时的三个数据文件。
class BackupInfo {
  const BackupInfo({
    required this.name,
    required this.path,
    required this.time,
    required this.bytes,
    required this.chatBytes,
    required this.reason,
  });

  final String name;
  final String path;
  final DateTime time;
  final int bytes;

  /// 聊天记录那个文件的大小，用来判断哪一份最完整
  final int chatBytes;
  final BackupReason reason;
}

enum BackupReason {
  daily('每天自动'),
  manual('手动'),
  beforeClear('清除前'),
  beforeRestore('恢复前');

  const BackupReason(this.label);
  final String label;
}

/// 聊天记录、角色、记忆和设置的本机备份。
///
/// 放在“文档/ai_girlfriend_backups”，每份一个文件夹。每天第一次打开时自动备份一份，
/// 清除聊天、恢复旧备份之前也会先留一份。自动备份最多留 [keepDaily] 份，
/// 并且永远保留聊天记录最多的那一份：万一哪天数据坏了，坏掉之后的备份不会把好的顶掉。
class BackupService {
  BackupService(this.documents, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// 数据文件所在目录（文档目录）
  final String documents;
  final DateTime Function() _clock;

  static const int keepDaily = 14;
  static const int keepOther = 10;
  static const List<String> boxes = [
    AppConstants.messagesBox,
    AppConstants.charactersBox,
    AppConstants.settingsBox,
  ];

  /// 整库加密的钥匙（本身由 Windows 账户加密过）。和数据放在同一份备份里，换回来才打得开。
  static const String _keyFile = 'hive_key.dpapi';
  String get _keyPath => _join(_join(documents, 'ai_girlfriend_sec'), _keyFile);

  String get root => _join(documents, 'ai_girlfriend_backups');
  File get _pending => File(_join(root, 'restore_pending.txt'));

  static String _join(String a, String b) => '$a${Platform.pathSeparator}$b';
  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _stamp(DateTime t) =>
      '${t.year}${_two(t.month)}${_two(t.day)}-${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';

  static final _pattern =
      RegExp(r'^(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)-([a-zA-Z]+)$');

  static ({DateTime time, BackupReason reason})? _parse(String name) {
    final m = _pattern.firstMatch(name);
    if (m == null) return null;
    int n(int i) => int.parse(m.group(i)!);
    for (final reason in BackupReason.values) {
      if (reason.name == m.group(7)) {
        return (
          time: DateTime(n(1), n(2), n(3), n(4), n(5), n(6)),
          reason: reason
        );
      }
    }
    return null;
  }

  /// 全部备份，新的在前。
  List<BackupInfo> list() {
    final dir = Directory(root);
    if (!dir.existsSync()) return const [];
    final result = <BackupInfo>[];
    for (final entry in dir.listSync().whereType<Directory>()) {
      final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      final parsed = _parse(name);
      if (parsed == null) continue;
      var total = 0, chat = 0;
      for (final box in boxes) {
        final file = File(_join(entry.path, '$box.hive'));
        if (!file.existsSync()) continue;
        final size = file.lengthSync();
        total += size;
        if (box == AppConstants.messagesBox) chat = size;
      }
      result.add(BackupInfo(
          name: name,
          path: entry.path,
          time: parsed.time,
          bytes: total,
          chatBytes: chat,
          reason: parsed.reason));
    }
    result.sort((a, b) => b.time.compareTo(a.time));
    return result;
  }

  /// 今天还没有自动备份过就备份一份。要在打开数据库之前调用，文件才是完整的。
  Future<BackupInfo?> dailyIfNeeded() async {
    final now = _clock();
    final done = list().any((b) =>
        b.reason == BackupReason.daily &&
        b.time.year == now.year &&
        b.time.month == now.month &&
        b.time.day == now.day);
    return done ? null : create(BackupReason.daily);
  }

  /// 立刻备份一份。没有任何数据文件（第一次运行）时返回 null。
  Future<BackupInfo?> create(BackupReason reason) async {
    final sources = [
      for (final box in boxes) File(_join(documents, '$box.hive'))
    ].where((f) => f.existsSync()).toList();
    if (sources.isEmpty) return null;
    var time = _clock();
    while (
        Directory(_join(root, '${_stamp(time)}-${reason.name}')).existsSync()) {
      time = time.add(const Duration(seconds: 1));
    }
    final name = '${_stamp(time)}-${reason.name}';
    // 先写到临时文件夹、全部写完再改名：中途断电不会留下半份看着像好的备份
    final temp = Directory(_join(root, '$name.part'));
    if (temp.existsSync()) await temp.delete(recursive: true);
    await temp.create(recursive: true);
    for (final file in sources) {
      await file.copy(_join(temp.path, file.uri.pathSegments.last));
    }
    final key = File(_keyPath);
    if (key.existsSync()) await key.copy(_join(temp.path, _keyFile));
    await temp.rename(_join(root, name));
    await _rotate();
    return list().where((b) => b.name == name).firstOrNull;
  }

  Future<void> _rotate() async {
    final all = list();
    if (all.isEmpty) return;
    final fullest = all.reduce((a, b) => b.chatBytes > a.chatBytes ? b : a);
    Future<void> trim(Iterable<BackupInfo> group, int keep) async {
      for (final old in group.skip(keep)) {
        if (old.name == fullest.name) continue;
        try {
          await Directory(old.path).delete(recursive: true);
        } catch (error) {
          debugPrint('[Backup] cannot remove ${old.name}: $error');
        }
      }
    }

    await trim(all.where((b) => b.reason == BackupReason.daily), keepDaily);
    await trim(all.where((b) => b.reason != BackupReason.daily), keepOther);
  }

  /// 数据库开着的时候不能换文件：先记下要恢复哪一份，下次启动、打开数据库之前再换。
  Future<void> requestRestore(BackupInfo backup) async {
    await Directory(root).create(recursive: true);
    await _pending.writeAsString(backup.name, flush: true);
  }

  /// 有等着恢复的备份就换上。返回换上的那份；没有或者备份不见了返回 null。
  Future<BackupInfo?> applyPendingRestore() async {
    if (!_pending.existsSync()) return null;
    final name = (await _pending.readAsString()).trim();
    final backup = list().where((b) => b.name == name).firstOrNull;
    if (backup == null) {
      await _pending.delete();
      return null;
    }
    // 现在的数据也留一份，恢复错了还能换回来（清理旧备份时可能清到要恢复的这份，先读进来）
    final contents = {
      for (final box in boxes)
        if (File(_join(backup.path, '$box.hive')).existsSync())
          box: await File(_join(backup.path, '$box.hive')).readAsBytes()
    };
    final savedKey = File(_join(backup.path, _keyFile));
    final key = savedKey.existsSync() ? await savedKey.readAsBytes() : null;
    await create(BackupReason.beforeRestore);
    if (key != null) {
      await File(_keyPath).parent.create(recursive: true);
      await File(_keyPath).writeAsBytes(key, flush: true);
    }
    for (final entry in contents.entries) {
      final target = _join(documents, '${entry.key}.hive');
      final temp = File('$target.restoring');
      await temp.writeAsBytes(entry.value, flush: true);
      await temp.rename(target);
    }
    await _pending.delete();
    return backup;
  }

  /// 数据读不出来、又不想换回备份时：把现在的文件移到一边（不删），从头开始。
  Future<String> setAside() async {
    final folder = Directory(
        _join(documents, 'ai_girlfriend_unreadable_${_stamp(_clock())}'));
    await folder.create(recursive: true);
    final files = [
      for (final box in boxes) File(_join(documents, '$box.hive')),
      File(_keyPath),
    ];
    for (final file in files) {
      if (file.existsSync()) {
        await file.rename(_join(folder.path, file.uri.pathSegments.last));
      }
    }
    return folder.path;
  }

  /// 密钥刚从明文换成密文：把今天这份自动备份里的设置也换成加密后的。
  Future<void> refreshSettings(BackupInfo backup) async {
    final source = File(_join(documents, '${AppConstants.settingsBox}.hive'));
    if (source.existsSync()) {
      await source.copy(_join(backup.path, '${AppConstants.settingsBox}.hive'));
    }
  }
}
