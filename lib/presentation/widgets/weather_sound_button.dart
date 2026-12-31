import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'glass.dart';

/// 顶栏的环境音按钮：点一下关、再点恢复；鼠标停上去，下面出来一条音量，随手拖。
/// 在按钮上滚滚轮也能调。
class WeatherSoundButton extends StatefulWidget {
  const WeatherSoundButton({
    super.key,
    required this.enabled,
    required this.volume,
    required this.onToggle,
    required this.onVolume,
  });

  final bool enabled;
  final double volume;
  final VoidCallback onToggle;

  /// [done] 为 false 时还在拖：只改听到的大小，松手才存盘。
  final void Function(double volume, {required bool done}) onVolume;

  @override
  State<WeatherSoundButton> createState() => _WeatherSoundButtonState();
}

class _WeatherSoundButtonState extends State<WeatherSoundButton> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _closing;
  double? _dragging;

  double get _shown => _dragging ?? (widget.enabled ? widget.volume : 0);

  @override
  void dispose() {
    _closing?.cancel();
    super.dispose();
  }

  void _open() {
    _closing?.cancel();
    if (!_portal.isShowing) _portal.show();
  }

  void _closeSoon() {
    _closing?.cancel();
    // 从按钮挪到滑条要经过一小段空当，拖着时鼠标也可能跑出去
    _closing = Timer(const Duration(milliseconds: 350), () {
      if (mounted && _dragging == null) _portal.hide();
    });
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (context) => Align(
          alignment: Alignment.topLeft,
          child: CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomCenter,
            followerAnchor: Alignment.topCenter,
            offset: const Offset(0, 8),
            child: MouseRegion(
              onEnter: (_) => _open(),
              onExit: (_) => _closeSoon(),
              child: _panel(),
            ),
          ),
        ),
        child: MouseRegion(
          onEnter: (_) => _open(),
          onExit: (_) => _closeSoon(),
          child: Listener(
            onPointerSignal: (event) {
              if (event is! PointerScrollEvent) return;
              GestureBinding.instance.pointerSignalResolver.register(
                  event,
                  (_) => widget.onVolume(
                      (_shown - event.scrollDelta.dy.sign * .05)
                          .clamp(0.0, 1.0),
                      done: true));
            },
            // 文字提示放到音量条下面，不压着它
            child: TooltipTheme(
                data: TooltipTheme.of(context).copyWith(verticalOffset: 76),
                child: GlassIconButton(
              key: const Key('weather-sound-toggle'),
              tooltip: widget.enabled ? '关掉环境音' : '打开环境音',
              icon: _shown == 0
                  ? Icons.volume_off_rounded
                  : _shown < .35
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded,
              size: 36,
              onPressed: widget.onToggle,
            )),
          ),
        ),
      ),
    );
  }

  Widget _panel() => Material(
        color: AppTheme.bgCardLight,
        elevation: 6,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text('环境音',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textPrimary)),
            SizedBox(
              width: 150,
              height: 40, // 不给高度，滑条会撑满整个窗口
              child: Slider(
                key: const Key('weather-volume-quick'),
                value: _shown,
                onChanged: (value) {
                  setState(() => _dragging = value);
                  widget.onVolume(value, done: false);
                },
                onChangeEnd: (value) {
                  widget.onVolume(value, done: true);
                  setState(() => _dragging = null);
                  _closeSoon();
                },
              ),
            ),
            SizedBox(
              width: 34,
              child: Text('${(_shown * 100).round()}%',
                  textAlign: TextAlign.end,
                  style:
                      TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
            ),
          ]),
        ),
      );
}
