import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'glass.dart';

/// 离线环境白噪音状态控制器（与 WebView 中 `window.ambientNoise` 同步）。
class AmbientNoiseController extends ChangeNotifier {
  static const List<({String id, String label, IconData icon})> tracks = [
    (id: 'rain', label: '细雨声', icon: Icons.water_drop_outlined),
    (id: 'fireplace', label: '壁炉炭火', icon: Icons.local_fire_department_outlined),
    (id: 'ocean', label: '海浪潮汐', icon: Icons.waves_rounded),
    (id: 'cafe', label: '咖啡馆低语', icon: Icons.local_cafe_outlined),
    (id: 'forest', label: '森林微风', icon: Icons.park_outlined),
  ];

  final Map<String, ({bool enabled, double volume})> _state = {
    for (final t in tracks) t.id: (enabled: false, volume: 0.6),
  };
  double _masterVolume = 0.75;
  int _timerMinutes = 0;

  double get masterVolume => _masterVolume;
  int get timerMinutes => _timerMinutes;
  bool get anyPlaying => _state.values.any((s) => s.enabled);

  ({bool enabled, double volume}) trackOf(String id) =>
      _state[id] ?? (enabled: false, volume: 0.6);

  void setTrackLocal(String id, {bool? enabled, double? volume}) {
    final cur = trackOf(id);
    _state[id] = (
      enabled: enabled ?? cur.enabled,
      volume: (volume ?? cur.volume).clamp(0.0, 1.0),
    );
    notifyListeners();
  }

  void setMasterLocal(double volume) {
    _masterVolume = volume.clamp(0.0, 1.0);
    notifyListeners();
  }

  void setTimerLocal(int minutes) {
    _timerMinutes = minutes < 0 ? 0 : minutes;
    notifyListeners();
  }

  void stopAllLocal() {
    for (final id in _state.keys) {
      final cur = trackOf(id);
      _state[id] = (enabled: false, volume: cur.volume);
    }
    _timerMinutes = 0;
    notifyListeners();
  }
}

/// 跨平台离线环境音混音面板。
class AmbientNoiseSheet extends StatelessWidget {
  const AmbientNoiseSheet({
    super.key,
    required this.controller,
    required this.onTrackChanged,
    required this.onMasterChanged,
    required this.onTimerChanged,
    required this.onStopAll,
  });

  final AmbientNoiseController controller;
  final Future<void> Function(String id, bool enabled, double volume)
      onTrackChanged;
  final Future<void> Function(double volume) onMasterChanged;
  final Future<void> Function(int minutes) onTimerChanged;
  final Future<void> Function() onStopAll;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        return GlassSurface(
          radius: 24,
          color: Glass.panel,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.graphic_eq_rounded, color: colorScheme.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '环境白噪音混音（离线合成）',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: controller.anyPlaying
                          ? () {
                              controller.stopAllLocal();
                              onStopAll();
                            }
                          : null,
                      child: const Text('全部停止'),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('定时关闭',
                        style: TextStyle(
                            fontSize: 13, color: AppTheme.textSecondary)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (final mins in [0, 15, 30, 60])
                            ChoiceChip(
                              label: Text(mins == 0 ? '不定时' : '$mins分钟'),
                              selected: controller.timerMinutes == mins,
                              onSelected: (_) {
                                controller.setTimerLocal(mins);
                                onTimerChanged(mins);
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Icon(Icons.volume_up_outlined,
                        size: 18, color: AppTheme.textSecondary),
                    const SizedBox(width: 6),
                    const Text('总音量',
                        style: TextStyle(
                            fontSize: 13, color: AppTheme.textSecondary)),
                    Expanded(
                      child: Slider(
                        value: controller.masterVolume,
                        onChanged: (v) {
                          controller.setMasterLocal(v);
                          onMasterChanged(v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 36,
                      child: Text(
                        '${(controller.masterVolume * 100).round()}%',
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 12),
                for (final t in AmbientNoiseController.tracks)
                  Builder(builder: (context) {
                    final s = controller.trackOf(t.id);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Icon(t.icon,
                              size: 18,
                              color: s.enabled
                                  ? colorScheme.primary
                                  : AppTheme.textSecondary),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 74,
                            child: Text(t.label,
                                style: const TextStyle(fontSize: 13.5)),
                          ),
                          Expanded(
                            child: Slider(
                              value: s.volume,
                              onChanged: s.enabled
                                  ? (v) {
                                      controller.setTrackLocal(t.id, volume: v);
                                      onTrackChanged(t.id, true, v);
                                    }
                                  : null,
                            ),
                          ),
                          Switch(
                            value: s.enabled,
                            onChanged: (enabled) {
                              controller.setTrackLocal(t.id, enabled: enabled);
                              onTrackChanged(t.id, enabled, s.volume);
                            },
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        );
      },
    );
  }
}
