import 'package:flutter/material.dart';

import 'glass.dart';

/// 面向桌面大屏与低开销过渡的丝滑路由：
/// - 独立不透明图层（[opaque]: true），避免转场时穿透重绘底部 WebView / 模糊面板；
/// - 将目标页包在 [RepaintBoundary] + [GlassBackdrop] 内，减少转场每一帧的重绘面积；
/// - 采用 200ms 柔和淡入与 2.5% 微距轻移，推拉切换更顺滑。
PageRoute<T> smoothPageRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 200),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (context, animation, secondaryAnimation) => RepaintBoundary(
      child: GlassBackdrop(child: page),
    ),
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.025),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
