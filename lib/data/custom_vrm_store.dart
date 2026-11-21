import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'storage_service.dart';

/// 已导入的外部 VRM 模型条目。
class CustomVrmEntry {
  const CustomVrmEntry({
    required this.id,
    required this.name,
    required this.relativePath,
    required this.importedMs,
  });

  final String id;
  final String name;

  /// 相对 `${appDir}/vrm/` 的路径，如 `custom/vrm_1730000.vrm`。
  final String relativePath;
  final int importedMs;

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'relativePath': relativePath,
        'importedMs': importedMs,
      };

  static CustomVrmEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final name = raw['name'];
    final rel = raw['relativePath'];
    if (id is! String || name is! String || rel is! String) return null;
    if (id.isEmpty || rel.isEmpty) return null;
    return CustomVrmEntry(
      id: id,
      name: name,
      relativePath: rel,
      importedMs: raw['importedMs'] is int ? raw['importedMs'] as int : 0,
    );
  }
}

/// 外部 `.vrm` 模型的校验、导入存储与清理管理。
class CustomVrmStore {
  CustomVrmStore(
    this._storage, {
    Future<Directory> Function()? documentsDirProvider,
  }) : _documentsDirProvider =
            documentsDirProvider ?? getApplicationDocumentsDirectory;

  final StorageService _storage;
  final Future<Directory> Function() _documentsDirProvider;

  static const _settingsKey = 'custom_vrm_models_v1';

  /// 校验字节是否构成合法的 VRM 0.x / 1.0 (GLB 2.0) 模型，并返回简明错误原因（合法为 null）。
  static String? validateVrmBytes(Uint8List bytes) {
    if (bytes.length < 20) return '文件太小，不是有效的 VRM 模型';
    final data = ByteData.sublistView(bytes);
    final magic = data.getUint32(0, Endian.little);
    final version = data.getUint32(4, Endian.little);
    final totalLen = data.getUint32(8, Endian.little);
    if (magic != 0x46546C67 || version != 2) {
      return '不是 GLB 2.0 / VRM 格式文件';
    }
    if (totalLen != bytes.length) {
      return '文件已损坏或不完整';
    }
    final jsonLen = data.getUint32(12, Endian.little);
    final jsonType = data.getUint32(16, Endian.little);
    if (jsonType != 0x4E4F534A || 20 + jsonLen > bytes.length) {
      return '缺少 GLTF JSON 描述块';
    }
    try {
      final jsonStr = utf8.decode(bytes.sublist(20, 20 + jsonLen)).trim();
      final root = jsonDecode(jsonStr);
      if (root is! Map) return '模型 JSON 结构无效';
      final ext = root['extensions'];
      if (ext is! Map) return '该 GLB 文件不含 VRM 扩展信息';
      final vrm0 = ext['VRM'];
      final vrm1 = ext['VRMC_vrm'];
      if (vrm0 is! Map && vrm1 is! Map) {
        return '仅支持 VRM 0.x 或 VRM 1.0 模型';
      }
      final hasHumanoid = (vrm0 is Map && vrm0['humanoid'] is Map) ||
          (vrm1 is Map && vrm1['humanoid'] is Map);
      if (!hasHumanoid) {
        return '该 VRM 模型缺少人形骨骼 (humanoid) 定义';
      }
      return null;
    } catch (_) {
      return '解析 VRM 描述信息失败';
    }
  }

  /// 从 [modelPath] 解析出本地 HTTP 服务下的相对请求路径（如 `senpai.vrm` 或 `custom/x.vrm`）。
  static String resolveServePath(
    String? modelPath,
    String characterName,
    Map<String, String> builtinModels,
  ) {
    final fallback = builtinModels[characterName] ?? 'senpai.vrm';
    if (modelPath == null || modelPath.trim().isEmpty) return fallback;
    final normalized = modelPath.replaceAll('\\', '/').trim();
    if (normalized.startsWith('custom/') && !normalized.contains('..')) {
      return normalized;
    }
    final marker = normalized.indexOf('/custom/');
    if (marker >= 0 && !normalized.contains('..')) {
      return normalized.substring(marker + 1);
    }
    final last = normalized.split('/').last;
    return last.isNotEmpty ? last : fallback;
  }

  List<CustomVrmEntry> list() {
    final raw = _storage.getSetting<dynamic>(_settingsKey);
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (CustomVrmEntry.fromMap(item) case final entry?) entry,
    ];
  }

  Future<void> _saveList(List<CustomVrmEntry> entries) => _storage.setSetting(
        _settingsKey,
        [for (final e in entries) e.toMap()],
      );

  /// 校验并导入本地 `.vrm` 文件至 `${appDir}/vrm/custom/`。
  Future<CustomVrmEntry> importFile(String sourcePath,
      {String? displayName}) async {
    final source = File(sourcePath);
    if (!await source.exists()) {
      throw const FormatException('所选 VRM 文件不存在');
    }
    final bytes = await source.readAsBytes();
    final err = validateVrmBytes(bytes);
    if (err != null) throw FormatException(err);

    final docs = await _documentsDirProvider();
    final customDir =
        Directory('${docs.path}${Platform.pathSeparator}vrm${Platform.pathSeparator}custom');
    if (!await customDir.exists()) {
      await customDir.create(recursive: true);
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final id = 'vrm_$nowMs';
    final fileName = '$id.vrm';
    final target = File('${customDir.path}${Platform.pathSeparator}$fileName');
    await target.writeAsBytes(bytes, flush: true);

    final rawBaseName = source.uri.pathSegments.isNotEmpty
        ? source.uri.pathSegments.last
        : '自定义模型';
    final cleanName = (displayName?.trim().isNotEmpty == true)
        ? displayName!.trim()
        : rawBaseName.replaceAll(RegExp(r'\.vrm$', caseSensitive: false), '');

    final entry = CustomVrmEntry(
      id: id,
      name: cleanName.isEmpty ? '自定义模型' : cleanName,
      relativePath: 'custom/$fileName',
      importedMs: nowMs,
    );
    final updated = [...list(), entry];
    await _saveList(updated);
    return entry;
  }

  Future<void> remove(String id) async {
    final entries = list();
    CustomVrmEntry? removed;
    final kept = <CustomVrmEntry>[];
    for (final e in entries) {
      if (e.id == id) {
        removed = e;
      } else {
        kept.add(e);
      }
    }
    await _saveList(kept);
    if (removed != null) {
      final docs = await _documentsDirProvider();
      final file = File(
          '${docs.path}${Platform.pathSeparator}vrm${Platform.pathSeparator}${removed.relativePath.replaceAll('/', Platform.pathSeparator)}');
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }
  }
}
