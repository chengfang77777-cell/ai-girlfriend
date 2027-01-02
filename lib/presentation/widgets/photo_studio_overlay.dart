import 'package:flutter/material.dart';

import '../../core/backgrounds.dart';
import '../../core/rooms.dart';
import '../../core/theme.dart';
import 'glass.dart';

/// 3D 拍照棚控制面板：机位预设、8 种表情、动作、背景与透明叠加 PNG 导出。
class PhotoStudioOverlay extends StatefulWidget {
  const PhotoStudioOverlay({
    super.key,
    required this.cameraPreset,
    required this.emotion,
    required this.action,
    required this.backgroundId,
    this.roomName,
    this.canCheer = true,
    required this.capturing,
    required this.onCameraPreset,
    required this.onEmotion,
    required this.onAction,
    required this.onBackground,
    required this.onCapture,
    required this.onClose,
  });

  final String cameraPreset;
  final String emotion;
  final String action;
  final String backgroundId;

  /// 她的 3D 房间叫什么；没有房间时为空
  final String? roomName;

  /// 这个角色会不会举手欢呼；文静的角色不列这一项
  final bool canCheer;
  final bool capturing;
  final ValueChanged<String> onCameraPreset;
  final ValueChanged<String> onEmotion;
  final ValueChanged<String> onAction;
  final ValueChanged<String> onBackground;
  final VoidCallback onCapture;
  final VoidCallback onClose;

  @override
  State<PhotoStudioOverlay> createState() => _PhotoStudioOverlayState();
}

class _PhotoStudioOverlayState extends State<PhotoStudioOverlay> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  static const _cameras = [
    (id: 'closeup', label: '特写'),
    (id: 'half', label: '半身'),
    (id: 'full', label: '全身'),
  ];

  static const _emotions = [
    (id: 'neutral', label: '平常'),
    (id: 'happy', label: '开心'),
    (id: 'shy', label: '害羞'),
    (id: 'thankful', label: '温柔'),
    (id: 'surprised', label: '惊喜'),
    (id: 'angry', label: '微愠'),
    (id: 'sad', label: '低落'),
    (id: 'refuse', label: '傲娇'),
  ];

  static const _actions = [
    (id: 'talk', label: '待机'),
    (id: 'greeting', label: '挥手'),
    (id: 'cheer', label: '欢呼'),
    (id: 'bow', label: '鞠躬'),
    (id: 'happy', label: '开心'),
    (id: 'thankful', label: '感谢'),
    (id: 'salute', label: '敬礼'),
    (id: 'blow_kiss', label: '飞吻'),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GlassSurface(
      radius: 24,
      color: Glass.panel,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: ConstrainedBox(
        // 矮窗口里放不下全部选项：露出半行、带滚动条，看得出下面还有
        constraints: BoxConstraints(
            maxHeight:
                (MediaQuery.sizeOf(context).height * .62).clamp(240.0, 460.0)),
        child: Scrollbar(
          thumbVisibility: true,
          controller: _scroll,
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.only(right: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.photo_camera_outlined,
                        size: 18, color: colorScheme.primary),
                    const SizedBox(width: 6),
                    const Text('3D 拍照棚',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: widget.capturing ? null : widget.onCapture,
                      icon: widget.capturing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.camera_alt_rounded, size: 16),
                      label: Text(widget.capturing ? '合成中…' : '拍照保存'),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      tooltip: '退出拍照棚',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('机位',
                        style: TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary)),
                    for (final c in _cameras)
                      ChoiceChip(
                        // 她坐在桌子后面，最远也看不到全身
                        label: Text(c.id == 'full' &&
                                widget.backgroundId == Rooms.backgroundId
                            ? '全景'
                            : c.label),
                        visualDensity: VisualDensity.compact,
                        selected: widget.cameraPreset == c.id,
                        onSelected: (_) => widget.onCameraPreset(c.id),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('表情',
                        style: TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary)),
                    for (final e in _emotions)
                      ChoiceChip(
                        label: Text(e.label),
                        visualDensity: VisualDensity.compact,
                        selected: widget.emotion == e.id,
                        onSelected: (_) => widget.onEmotion(e.id),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('动作',
                        style: TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary)),
                    for (final a in _actions)
                      if (a.id != 'cheer' || widget.canCheer)
                        ChoiceChip(
                          label: Text(a.label),
                          visualDensity: VisualDensity.compact,
                          selected: widget.action == a.id,
                          onSelected: (_) => widget.onAction(a.id),
                        ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('背景',
                        style: TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary)),
                    if (widget.roomName != null)
                      ChoiceChip(
                        label: Text(widget.roomName!),
                        visualDensity: VisualDensity.compact,
                        selected: widget.backgroundId == Rooms.backgroundId,
                        onSelected: (_) =>
                            widget.onBackground(Rooms.backgroundId),
                      ),
                    for (final bg in PresetBackgrounds.all)
                      ChoiceChip(
                        label: Text(bg.name),
                        visualDensity: VisualDensity.compact,
                        selected: widget.backgroundId == bg.id,
                        onSelected: (_) => widget.onBackground(bg.id),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
