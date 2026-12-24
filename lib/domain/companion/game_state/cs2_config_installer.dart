import 'dart:io';

import 'official_gsi_adapters.dart';

/// 把 CS2 官方“游戏状态”接口（GSI）的配置文件放进游戏目录。
///
/// 这是 Valve 自己提供的只读接口：游戏把血量、比分发到本机 127.0.0.1，不碰游戏内存。
/// 只会新建或更新我们自己这一个文件，别家的配置不动。
class Cs2ConfigInstaller {
  Cs2ConfigInstaller({Future<String?> Function()? steamPath})
      : _steamPath = steamPath ?? _readSteamPath;

  final Future<String?> Function() _steamPath;

  static const fileName = 'gamestate_integration_aigirlfriend.cfg';
  static const _cfgInLibrary =
      'steamapps/common/Counter-Strike Global Offensive/game/csgo/cfg';

  /// CS2 的配置目录；没装 Steam 或没装 CS2 时返回 null。
  Future<Directory?> findConfigDirectory() async {
    final steam = await _steamPath();
    if (steam == null) return null;
    final libraries = <String>{steam};
    final list = File('$steam/steamapps/libraryfolders.vdf');
    if (await list.exists()) {
      libraries.addAll(libraryPaths(await list.readAsString()));
    }
    for (final library in libraries) {
      final directory = Directory('$library/$_cfgInLibrary');
      if (await directory.exists()) return directory;
    }
    return null;
  }

  /// 装好了没有：文件在，而且内容就是这一版要的。
  Future<bool> isInstalled() async {
    final directory = await findConfigDirectory();
    if (directory == null) return false;
    final file = File('${directory.path}/$fileName');
    return await file.exists() &&
        await file.readAsString() == ValveGsiServer.cs2ConfigContent();
  }

  /// 装上，返回要告诉你的话。
  Future<({bool ok, String message})> install() async {
    try {
      final directory = await findConfigDirectory();
      if (directory == null) {
        return (ok: false, message: '没找到 CS2：请确认是用 Steam 安装的');
      }
      await File('${directory.path}/$fileName')
          .writeAsString(ValveGsiServer.cs2ConfigContent(), flush: true);
      return (ok: true, message: '装好了。CS2 正开着的话，重开一次游戏才生效');
    } on FileSystemException catch (error) {
      return (ok: false, message: '写不进游戏目录：${error.osError?.message ?? error.message}');
    }
  }

  /// 从 Steam 的 libraryfolders.vdf 里取出各个游戏库的位置。
  static List<String> libraryPaths(String vdf) => [
        for (final match in RegExp(r'"path"\s+"([^"]+)"').allMatches(vdf))
          match.group(1)!.replaceAll(r'\\', '/'),
      ];

  static Future<String?> _readSteamPath() async {
    if (!Platform.isWindows) return null;
    try {
      final result = await Process.run(
          'reg', ['query', r'HKCU\Software\Valve\Steam', '/v', 'SteamPath']);
      if (result.exitCode != 0) return null;
      return RegExp(r'SteamPath\s+REG_SZ\s+(.+)')
          .firstMatch('${result.stdout}')
          ?.group(1)
          ?.trim();
    } on ProcessException {
      return null;
    }
  }
}
