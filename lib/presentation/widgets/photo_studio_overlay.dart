import 'package:flutter/material.dart';

import '../../core/backgrounds.dart';
import '../../core/theme.dart';
import 'glass.dart';

/// 3D 拍照棚控制面板：机位预设、8 种表情、动作、背景与透明叠加 PNG 导出。
class PhotoStudioOverlay extends StatelessWidget {
  const PhotoStudioOverlay({
    super.key,
    required this.cameraPreset,
    required this.emotion,
    required this.action,
    required this.backgroundId,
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
  final bool capturing;
  final ValueChanged<String> onCameraPreset;
  final ValueChanged<String> onEmotion;
  final ValueChanged<String> onAction;
  final ValueChanged<String> onBackground;
  final VoidCallback onCapture;
  final VoidCallback onClose;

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
        constraints: const BoxConstraints(maxHeight: 285),
        child: SingleChildScrollView(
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
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  FilledButton.icon(
                    onPressed: capturing ? null : onCapture,
                    icon: capturing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.camera_alt_rounded, size: 16),
                    label: Text(capturing ? '合成中…' : '拍照保存'),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: '退出拍照棚',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: onClose,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('机位',
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary)),
                  for (final c in _cameras)
                    ChoiceChip(
                      label: Text(c.label),
                      visualDensity: VisualDensity.compact,
                      selected: cameraPreset == c.id,
                      onSelected: (_) => onCameraPreset(c.id),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('表情',
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary)),
                  for (final e in _emotions)
                    ChoiceChip(
                      label: Text(e.label),
                      visualDensity: VisualDensity.compact,
                      selected: emotion == e.id,
                      onSelected: (_) => onEmotion(e.id),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('动作',
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary)),
                  for (final a in _actions)
                    ChoiceChip(
                      label: Text(a.label),
                      visualDensity: VisualDensity.compact,
                      selected: action == a.id,
                      onSelected: (_) => onAction(a.id),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('背景',
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary)),
                  for (final bg in PresetBackgrounds.all)
                    ChoiceChip(
                      label: Text(bg.name),
                      visualDensity: VisualDensity.compact,
                      selected: backgroundId == bg.id,
                      onSelected: (_) => onBackground(bg.id),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
