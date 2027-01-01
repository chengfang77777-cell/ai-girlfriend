import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// 按下去缩一点、松手弹回来，用弹簧算，不是固定时长的动画：连着点也不会顿。
/// [hover] 大于 1 时鼠标移上来会微微浮起。
///
/// 只管手感，不接点击；里面照常放 InkWell。没人碰时没有动画在跑，不会让界面一直重画。
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressed = .92,
    this.hover = 1,
  });

  final Widget child;
  final bool enabled;
  final double pressed;
  final double hover;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  // 松手时略微冲过头再回来
  static const _bounce =
      SpringDescription(mass: 1, stiffness: 520, damping: 24);

  late final AnimationController _scale =
      AnimationController.unbounded(vsync: this, value: 1)
        ..addStatusListener(_onStatus);
  bool _down = false, _sinking = false, _over = false;

  double get _rest => _over ? widget.hover : 1;

  void _press() {
    if (!widget.enabled || _down) return;
    _down = _sinking = true;
    _scale.animateTo(widget.pressed,
        duration: const Duration(milliseconds: 90), curve: Curves.easeOut);
  }

  void _release() {
    if (!_down) return;
    _down = false;
    // 点得很快时也先沉到底再弹，不然看不出按过
    if (!_sinking) _spring();
  }

  void _onStatus(AnimationStatus status) {
    if (!_sinking || status != AnimationStatus.completed) return;
    _sinking = false;
    if (!_down) _spring();
  }

  void _spring() => _scale.animateWith(SpringSimulation(
      _bounce, _scale.value, _rest, _scale.velocity,
      tolerance: const Tolerance(distance: .001, velocity: .02)));

  void _hover(bool over) {
    if (_over == over) return;
    _over = over;
    if (!_down && !_sinking && widget.enabled) _spring();
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget child = Listener(
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: ScaleTransition(scale: _scale, child: widget.child),
    );
    if (widget.hover != 1) {
      child = MouseRegion(
          opaque: false,
          onEnter: (_) => _hover(true),
          onExit: (_) => _hover(false),
          child: child);
    }
    return child;
  }
}
