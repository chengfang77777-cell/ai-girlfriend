import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show EdgeInsets, Rect;
import 'package:flutter/services.dart';

/// 前台窗口信息（来自 Windows 原生桥）。
class ForegroundInfo {
  const ForegroundInfo({
    this.title = '',
    this.process = '',
    this.fullscreen = false,
    this.isSelf = false,
    this.selfMinimized = false,
  });

  /// 窗口标题
  final String title;

  /// 进程名（小写，带 .exe）
  final String process;

  /// 是否全屏（独占全屏、无边框全屏或系统判定的全屏应用）
  final bool fullscreen;

  /// 前台是否就是本应用
  final bool isSelf;

  /// 她的窗口此刻是不是最小化在任务栏里
  final bool selfMinimized;

  static const none = ForegroundInfo();
}

/// 一次截图：整块显示器缩小后的 JPEG，以及 16x16 灰度缩略图（用于判断画面是否变化）。
class ScreenShot {
  const ScreenShot({
    required this.jpeg,
    required this.thumb,
    required this.width,
    required this.height,
    this.detail,
  });

  final Uint8List jpeg;
  final Uint8List thumb;
  final int width;
  final int height;

  /// 从同一张原图里放大出来的几块（血量、比分这类小字），从上到下拼成一张
  final Uint8List? detail;
}

/// 托盘菜单项；[label] 为 `-` 时是分隔线。
class TrayItem {
  const TrayItem(this.id, this.label, {this.checked = false, this.group = ''});
  final String id;
  final String label;
  final bool checked;

  /// 不为空时收进这个名字的下一级菜单
  final String group;
}

/// 工作模式原生文本快照（UI Automation + 剪贴板 + Windows 本地离线 OCR）。
class WorkContextSnapshot {
  const WorkContextSnapshot({
    this.process = '',
    this.title = '',
    this.url = '',
    this.selectedText = '',
    this.focusedText = '',
    this.clipboardText = '',
    this.ocrText = '',
  });

  /// 文字是从哪个窗口读来的：你在跟她打字时，是她窗口后面、你刚才在用的那个。
  final String process;
  final String title;
  final String url;
  final String selectedText;
  final String focusedText;
  final String clipboardText;
  final String ocrText;

  bool get isEmpty =>
      url.isEmpty &&
      selectedText.isEmpty &&
      focusedText.isEmpty &&
      clipboardText.isEmpty &&
      ocrText.isEmpty;
}

/// Apex Legends 专属 HUD 纯外置 DXGI 像素 + 本地离线 OCR 快照（100% EAC 安全）。
class ApexHudSnapshot {
  const ApexHudSnapshot({
    this.hudDetected = false,
    this.viewportWidth = 0,
    this.viewportHeight = 0,
    this.hpPercent = -1,
    this.shieldPercent = -1,
    this.shieldTier = 'none',
    this.knocked = false,
    this.topRightOcr = '',
    this.centerOcr = '',
  });

  final bool hudDetected;
  final int viewportWidth;
  final int viewportHeight;
  final int hpPercent;
  final int shieldPercent;
  final String shieldTier;
  final bool knocked;
  final String topRightOcr;
  final String centerOcr;
}

/// 主窗口的位置（物理像素）与可见性。
typedef WindowRect = ({int x, int y, int width, int height, bool visible});

/// 桌面陪伴用到的系统能力。Windows 上由 runner 里的 `DesktopBridge` 实现，
/// 其余平台与单元测试使用 [NoopDesktopBridge]。
/// 一个录音设备。
class MicDevice {
  const MicDevice({
    required this.id,
    required this.name,
    this.isDefault = false,
    this.muted = false,
    this.volume = 1,
  });

  /// Windows 里的设备编号，拔插之后不变
  final String id;
  final String name;

  /// Windows 的默认录音设备
  final bool isDefault;

  /// 在 Windows 声音设置里被静音了（耳机自己的静音开关读不到）
  final bool muted;

  /// Windows 里调的输入音量，0～1
  final double volume;
}

abstract class DesktopBridge {
  bool get isSupported;

  Future<ForegroundInfo> foregroundInfo();
  Future<int> idleSeconds();
  /// 截取前台窗口所在的屏幕。[maxPixels] 给了时，总像素不超过它（按比例缩小）。
  Future<ScreenShot?> captureScreen(
      {int maxWidth = 1280, int quality = 70, int? maxPixels});

  /// 游戏画面：一张清楚的全图，加上 [crops] 指定的几块放大图。
  /// [crops] 每四个数一块：左、上、宽、高，都是占整个画面的千分比。
  Future<ScreenShot?> captureGame(
      {required List<int> crops, int maxWidth = 1600, int quality = 80});

  /// 切换桌宠小窗。[seeThrough] 为 true 时窗口没有背景，只有画出来的东西留在桌面上。
  /// [figure] 是她在窗口里站的位置：开着的时候再调用只改大小，脚下那一点不动。
  Future<void> setPetMode(bool enabled,
      {int width = 340, int height = 500, Rect? figure, bool seeThrough = false});

  /// 拖着小窗走：`start`、`move`、`end`，位置按真实的鼠标算。
  Future<void> petDrag(String phase);

  /// 让小窗回到屏幕右下角。
  Future<void> resetPetPosition();

  /// 她所在的屏幕上，一厘米是多少逻辑像素。
  Future<double> pixelsPerCm();

  /// 在鼠标的位置弹出托盘那份菜单。
  Future<void> showMenu();

  /// 去掉背景的小窗里，哪些地方能点（逻辑像素）；其余地方的点击落到后面的窗口上。
  Future<void> setHitRegions(List<Rect> regions);
  Future<void> setWindowVisible(bool visible);

  /// 铺满整个屏幕、不要标题栏；返回现在是不是全屏。
  Future<bool> setFullscreen(bool enabled);

  /// 点窗口右上角的叉时只收进托盘，不退出（托盘图标在的时候才有效）。
  Future<void> setCloseToTray(bool enabled);
  Future<WindowRect?> windowRect();

  Future<void> setTray({
    required bool enabled,
    String tooltip = '',
    List<TrayItem> items = const [],
  });

  /// [virtualKey] 为 Windows 虚拟键码，0 表示关闭按键说话。
  Future<void> setPushToTalkKey(int virtualKey);

  /// 现在能用的录音设备。
  Future<List<MicDevice>> micDevices();

  /// [device] 是 [MicDevice.id]；空串、或者那个设备已经拔掉时用系统默认的。
  Future<bool> micStart({String device = ''});
  Future<void> micStop();
  Future<void> quit();

  /// 使用平台本机能力（如 Windows DPAPI）加密 / 解密本地敏感密钥字节。
  Future<Uint8List?> protectBytes(Uint8List plain);
  Future<Uint8List?> unprotectBytes(Uint8List cipher);

  /// 调起系统原生文件打开/保存对话框；[filter] 格式为 `"描述|*.ext|全部|*.*"`。
  Future<String?> pickFile({String title = '', String filter = ''});
  Future<String?> saveFile(
      {String title = '', String defaultName = '', String filter = ''});

  /// 从系统剪贴板读取图片并压缩为 JPEG 字节（无图片时返回 null）。
  Future<Uint8List?> readClipboardImage({int maxWidth = 1920, int quality = 85});

  /// 工作模式原生文本感知：读取前台窗口 UI Automation 文本、URL、剪贴板变更，必要时本地离线 OCR 兜底。
  Future<WorkContextSnapshot?> readWorkContext({
    String process = '',
    bool ocrFallback = true,
    int maxChars = 1400,
  });

  /// Apex Legends 专属外置 HUD 局部解析（纯 DXGI 像素 + 本地 en-US OCR，不碰游戏进程内存）。
  Future<ApexHudSnapshot?> captureApexHud({
    bool runTopRightOcr = true,
    bool runCenterOcr = true,
    bool forceOcr = false,
  });

  /// 麦克风数据：16 kHz、单声道、16 位小端 PCM，每块约 100 毫秒。
  Stream<Uint8List> get micChunks;

  /// 原生 Silero VAD 语音概率 [0.0, 1.0]；无原生 VAD 时为空流，退回本地能量判定。
  Stream<double> get micVadProb;

  /// 按键说话键的按下（true）与松开（false）。
  Stream<bool> get pttKey;

  /// 按着左 Ctrl 又按了别的键：是快捷键，不是在说话，刚录的不要了。
  Stream<void> get pttCancel;

  /// 她的窗口被别的窗口整个盖住（true）、又露出来（false）。
  Stream<bool> get windowCovered;

  /// 鼠标移进（true）、移出（false）小窗里能点的地方。
  Stream<bool> get petHover;

  /// 小窗挪了位置：窗口有多少伸到了屏幕外面（逻辑像素），气泡和按钮要让开。
  Stream<EdgeInsets> get petPlaced;

  /// 托盘事件：`click` 为左键单击，`show` 是又打开了一次应用，其余为菜单项 id。
  Stream<String> get trayCommands;
}

class NoopDesktopBridge implements DesktopBridge {
  const NoopDesktopBridge();

  @override
  bool get isSupported => false;
  @override
  Future<ForegroundInfo> foregroundInfo() async => ForegroundInfo.none;
  @override
  Future<int> idleSeconds() async => 0;
  @override
  Future<ScreenShot?> captureScreen(
          {int maxWidth = 1280, int quality = 70, int? maxPixels}) async =>
      null;
  @override
  Future<ScreenShot?> captureGame(
          {required List<int> crops, int maxWidth = 1600, int quality = 80}) =>
      captureScreen(maxWidth: maxWidth, quality: quality);
  @override
  Future<void> setPetMode(bool enabled,
      {int width = 340,
      int height = 500,
      Rect? figure,
      bool seeThrough = false}) async {}
  @override
  Future<void> petDrag(String phase) async {}
  @override
  Future<void> resetPetPosition() async {}
  @override
  Future<double> pixelsPerCm() async => 96 / 2.54;
  @override
  Future<void> showMenu() async {}
  @override
  Stream<EdgeInsets> get petPlaced => const Stream.empty();
  @override
  Future<void> setHitRegions(List<Rect> regions) async {}
  @override
  Stream<bool> get petHover => const Stream.empty();
  @override
  Future<void> setWindowVisible(bool visible) async {}
  @override
  Future<bool> setFullscreen(bool enabled) async => false;
  @override
  Future<void> setCloseToTray(bool enabled) async {}
  @override
  Future<WindowRect?> windowRect() async => null;
  @override
  Future<void> setTray({
    required bool enabled,
    String tooltip = '',
    List<TrayItem> items = const [],
  }) async {}
  @override
  Future<void> setPushToTalkKey(int virtualKey) async {}
  @override
  Future<List<MicDevice>> micDevices() async => const [];
  @override
  Future<bool> micStart({String device = ''}) async => false;
  @override
  Future<void> micStop() async {}
  @override
  Future<void> quit() async {}
  @override
  Future<Uint8List?> protectBytes(Uint8List plain) async => null;
  @override
  Future<Uint8List?> unprotectBytes(Uint8List cipher) async => null;
  @override
  Future<String?> pickFile({String title = '', String filter = ''}) async =>
      null;
  @override
  Future<String?> saveFile(
          {String title = '',
          String defaultName = '',
          String filter = ''}) async =>
      null;
  @override
  Future<Uint8List?> readClipboardImage(
          {int maxWidth = 1920, int quality = 85}) async =>
      null;
  @override
  Future<WorkContextSnapshot?> readWorkContext({
    String process = '',
    bool ocrFallback = true,
    int maxChars = 1400,
  }) async =>
      null;
  @override
  Future<ApexHudSnapshot?> captureApexHud({
    bool runTopRightOcr = true,
    bool runCenterOcr = true,
    bool forceOcr = false,
  }) async =>
      null;
  @override
  Stream<Uint8List> get micChunks => const Stream.empty();
  @override
  Stream<double> get micVadProb => const Stream.empty();
  @override
  Stream<bool> get pttKey => const Stream.empty();
  @override
  Stream<void> get pttCancel => const Stream.empty();
  @override
  Stream<bool> get windowCovered => const Stream.empty();
  @override
  Stream<String> get trayCommands => const Stream.empty();
}

/// 通过 `ai_girlfriend/desktop` 通道调用 runner 里的原生实现。
/// 任何调用失败都退回安全默认值，不让陪伴功能拖垮聊天本身。
class WindowsDesktopBridge implements DesktopBridge {
  WindowsDesktopBridge() {
    _channel.setMethodCallHandler(_onNativeCall);
  }

  static const _channel = MethodChannel('ai_girlfriend/desktop');

  final _micChunks = StreamController<Uint8List>.broadcast();
  final _micVadProb = StreamController<double>.broadcast();
  final _pttKey = StreamController<bool>.broadcast();
  final _pttCancel = StreamController<void>.broadcast();
  final _windowCovered = StreamController<bool>.broadcast();
  final _petHover = StreamController<bool>.broadcast();
  final _petPlaced = StreamController<EdgeInsets>.broadcast();
  final _trayCommands = StreamController<String>.broadcast();

  Future<void> _onNativeCall(MethodCall call) async {
    final argument = call.arguments;
    switch (call.method) {
      case 'onMicChunk':
        if (argument is Uint8List) _micChunks.add(argument);
      case 'onMicVad':
        if (argument is num) _micVadProb.add(argument.toDouble());
      case 'onPttKey':
        if (argument is bool) _pttKey.add(argument);
      case 'onPttCancel':
        _pttCancel.add(null);
      case 'onWindowCovered':
        if (argument is bool) _windowCovered.add(argument);
      case 'onPetHover':
        if (argument is bool) _petHover.add(argument);
      case 'onPetPlaced':
        if (argument is List && argument.length == 4) {
          final sides = [for (final v in argument) (v as num).toDouble()];
          _petPlaced
              .add(EdgeInsets.fromLTRB(sides[0], sides[1], sides[2], sides[3]));
        }
      case 'onTrayCommand':
        if (argument is String) _trayCommands.add(argument);
    }
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('[Desktop] $method failed: ${error.code}');
      return null;
    }
  }

  @override
  bool get isSupported => true;

  @override
  Future<ForegroundInfo> foregroundInfo() async {
    final map = await _invoke<Map<Object?, Object?>>('foregroundInfo');
    if (map == null) return ForegroundInfo.none;
    return ForegroundInfo(
      title: map['title'] as String? ?? '',
      process: map['process'] as String? ?? '',
      fullscreen: map['fullscreen'] as bool? ?? false,
      isSelf: map['isSelf'] as bool? ?? false,
      selfMinimized: map['selfMinimized'] as bool? ?? false,
    );
  }

  @override
  Future<int> idleSeconds() async => await _invoke<int>('idleSeconds') ?? 0;

  @override
  Future<ScreenShot?> captureScreen(
          {int maxWidth = 1280, int quality = 70, int? maxPixels}) =>
      _captureScreen({
        'maxWidth': maxWidth,
        'quality': quality,
        if (maxPixels != null) 'maxPixels': maxPixels,
      });

  @override
  Future<ScreenShot?> captureGame(
          {required List<int> crops, int maxWidth = 1600, int quality = 80}) =>
      _captureScreen(
          {'maxWidth': maxWidth, 'quality': quality, 'crops': crops});

  Future<ScreenShot?> _captureScreen(Map<String, Object?> arguments) async {
    final map =
        await _invoke<Map<Object?, Object?>>('captureScreen', arguments);
    final detail = map?['detail'];
    final jpeg = map?['jpeg'];
    if (map == null || jpeg is! Uint8List || jpeg.isEmpty) return null;
    final thumb = map['thumb'];
    return ScreenShot(
      detail: detail is Uint8List && detail.isNotEmpty ? detail : null,
      jpeg: jpeg,
      thumb: thumb is Uint8List ? thumb : Uint8List(0),
      width: map['width'] as int? ?? 0,
      height: map['height'] as int? ?? 0,
    );
  }

  @override
  Stream<bool> get petHover => _petHover.stream;

  @override
  Future<void> setHitRegions(List<Rect> regions) async {
    await _invoke<bool>('setHitRegions', {
      'rects': [
        for (final r in regions) ...[
          r.left.floor(),
          r.top.floor(),
          r.width.ceil(),
          r.height.ceil(),
        ]
      ],
    });
  }

  @override
  Future<void> setPetMode(bool enabled,
      {int width = 340,
      int height = 500,
      Rect? figure,
      bool seeThrough = false}) async {
    await _invoke<bool>('setPetMode', {
      'enabled': enabled,
      'width': width,
      'height': height,
      'seeThrough': seeThrough,
      if (figure != null) ...{
        'figureLeft': figure.left.round(),
        'figureTop': figure.top.round(),
        'figureRight': figure.right.round(),
        'figureBottom': figure.bottom.round(),
      },
    });
  }

  @override
  Stream<EdgeInsets> get petPlaced => _petPlaced.stream;

  @override
  Future<void> petDrag(String phase) async {
    await _invoke<bool>('petDrag', {'phase': phase});
  }

  @override
  Future<void> resetPetPosition() async {
    await _invoke<bool>('resetPetPosition');
  }

  @override
  Future<double> pixelsPerCm() async =>
      await _invoke<double>('pixelsPerCm') ?? 96 / 2.54;

  @override
  Future<void> showMenu() async {
    await _invoke<bool>('showMenu');
  }

  @override
  Future<void> setWindowVisible(bool visible) async {
    await _invoke<bool>('setWindowVisible', {'visible': visible});
  }

  @override
  Future<bool> setFullscreen(bool enabled) async =>
      await _invoke<bool>('setFullscreen', {'enabled': enabled}) ?? false;

  @override
  Future<void> setCloseToTray(bool enabled) async {
    await _invoke<bool>('setCloseToTray', {'enabled': enabled});
  }

  @override
  Future<WindowRect?> windowRect() async {
    final map = await _invoke<Map<Object?, Object?>>('windowRect');
    if (map == null) return null;
    return (
      x: map['x'] as int? ?? 0,
      y: map['y'] as int? ?? 0,
      width: map['width'] as int? ?? 0,
      height: map['height'] as int? ?? 0,
      visible: map['visible'] as bool? ?? true,
    );
  }

  @override
  Future<void> setTray({
    required bool enabled,
    String tooltip = '',
    List<TrayItem> items = const [],
  }) async {
    await _invoke<bool>('setTray', {
      'enabled': enabled,
      'tooltip': tooltip,
      'items': [
        for (final item in items)
          {
            'id': item.id,
            'label': item.label,
            'checked': item.checked,
            'group': item.group,
          },
      ],
    });
  }

  @override
  Future<void> setPushToTalkKey(int virtualKey) async {
    await _invoke<bool>('setPushToTalkKey', {'key': virtualKey});
  }

  @override
  Future<List<MicDevice>> micDevices() async {
    final raw = await _invoke<List<Object?>>('micDevices') ?? const [];
    return [
      for (final item in raw)
        if (item is Map && item['id'] is String)
          MicDevice(
            id: item['id'] as String,
            name: (item['name'] as String?) ?? '',
            isDefault: item['isDefault'] == true,
            muted: item['muted'] == true,
            volume: (item['volume'] as num?)?.toDouble() ?? 1,
          ),
    ];
  }

  @override
  Future<bool> micStart({String device = ''}) async =>
      await _invoke<bool>('micStart', {'device': device}) ?? false;

  @override
  Future<void> micStop() async {
    await _invoke<bool>('micStop');
  }

  @override
  Future<void> quit() async {
    await _invoke<bool>('quit');
  }

  @override
  Future<Uint8List?> protectBytes(Uint8List plain) =>
      _invoke<Uint8List>('protectBytes', {'data': plain});

  @override
  Future<Uint8List?> unprotectBytes(Uint8List cipher) =>
      _invoke<Uint8List>('unprotectBytes', {'data': cipher});

  @override
  Future<String?> pickFile({String title = '', String filter = ''}) =>
      _invoke<String>('pickFile', {'title': title, 'filter': filter});

  @override
  Future<String?> saveFile(
          {String title = '', String defaultName = '', String filter = ''}) =>
      _invoke<String>('saveFile', {
        'title': title,
        'defaultName': defaultName,
        'filter': filter,
      });

  @override
  Future<Uint8List?> readClipboardImage(
          {int maxWidth = 1920, int quality = 85}) =>
      _invoke<Uint8List>(
          'readClipboardImage', {'maxWidth': maxWidth, 'quality': quality});

  @override
  Future<WorkContextSnapshot?> readWorkContext({
    String process = '',
    bool ocrFallback = true,
    int maxChars = 1400,
  }) async {
    final map = await _invoke<Map<Object?, Object?>>('readWorkContext', {
      'process': process,
      'ocrFallback': ocrFallback,
      'maxChars': maxChars,
    });
    if (map == null) return null;
    return WorkContextSnapshot(
      process: map['process'] as String? ?? '',
      title: map['title'] as String? ?? '',
      url: map['url'] as String? ?? '',
      selectedText: map['selectedText'] as String? ?? '',
      focusedText: map['focusedText'] as String? ?? '',
      clipboardText: map['clipboardText'] as String? ?? '',
      ocrText: map['ocrText'] as String? ?? '',
    );
  }

  @override
  Future<ApexHudSnapshot?> captureApexHud({
    bool runTopRightOcr = true,
    bool runCenterOcr = true,
    bool forceOcr = false,
  }) async {
    final map = await _invoke<Map<Object?, Object?>>('captureApexHud', {
      'runTopRightOcr': runTopRightOcr,
      'runCenterOcr': runCenterOcr,
      'forceOcr': forceOcr,
    });
    if (map == null) return null;
    return ApexHudSnapshot(
      hudDetected: map['hudDetected'] as bool? ?? false,
      viewportWidth: (map['viewportWidth'] as num?)?.toInt() ?? 0,
      viewportHeight: (map['viewportHeight'] as num?)?.toInt() ?? 0,
      hpPercent: (map['hpPercent'] as num?)?.toInt() ?? -1,
      shieldPercent: (map['shieldPercent'] as num?)?.toInt() ?? -1,
      shieldTier: map['shieldTier'] as String? ?? 'none',
      knocked: map['knocked'] as bool? ?? false,
      topRightOcr: map['topRightOcr'] as String? ?? '',
      centerOcr: map['centerOcr'] as String? ?? '',
    );
  }

  @override
  Stream<Uint8List> get micChunks => _micChunks.stream;
  @override
  Stream<double> get micVadProb => _micVadProb.stream;
  @override
  Stream<bool> get pttKey => _pttKey.stream;
  @override
  Stream<void> get pttCancel => _pttCancel.stream;
  @override
  Stream<bool> get windowCovered => _windowCovered.stream;
  @override
  Stream<String> get trayCommands => _trayCommands.stream;
}

/// 真实运行时在 Windows 上返回原生桥，其余情况返回空实现。
DesktopBridge createDesktopBridge() =>
    !kIsWeb && Platform.isWindows
        ? WindowsDesktopBridge()
        : const NoopDesktopBridge();
