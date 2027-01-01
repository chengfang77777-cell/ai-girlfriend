import 'package:flutter/material.dart';

import 'glass.dart';

/// 全应用统一的页面切换：新页面淡入，同时从右边轻轻滑到位；返回时反过来。
Route<T> softRoute<T>(Widget page) => SoftPageRoute<T>(page);

class SoftPageRoute<T> extends PageRouteBuilder<T> {
  SoftPageRoute(Widget page)
      : super(
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 200),
          pageBuilder: (_, __, ___) => page,
          transitionsBuilder: _transition,
        );

  /// 整页第一次排版、第一次画要占掉两三帧。这段时间先让它几乎全透明地画着，
  /// 画完再开始动，动起来的每一帧才都是轻的，看着不会先顿一下。
  static const _settle = .2;

  /// 不能是 0：全透明时引擎会跳过这一页，重活又落到动画里
  static const _unseen = .004;

  static Widget _transition(BuildContext context, Animation<double> animation,
      Animation<double> secondary, Widget child) {
    final leaving = animation.status == AnimationStatus.reverse;
    final opacity = animation.drive(leaving
        ? CurveTween(curve: const Interval(.2, 1, curve: Curves.easeIn))
        : Tween<double>(begin: _unseen, end: 1).chain(CurveTween(
            curve: const Interval(_settle, .62, curve: Curves.easeOut))));
    final offset = animation.drive(
        Tween<Offset>(begin: const Offset(28, 0), end: Offset.zero).chain(
            CurveTween(
                curve: leaving
                    ? Curves.easeInCubic
                    : const Interval(_settle, 1,
                        curve: Cubic(.05, .7, .1, 1)))));
    return FadeTransition(
      opacity: opacity,
      // 页面本身是透明的，底色在整个应用最下面，要等前一页被移走才露出来：
      // 不带着自己的底色一起淡入，动画结束那一下就会突然跳一下底色
      child: GlassBackdrop(
        child: AnimatedBuilder(
          animation: offset,
          builder: (_, child) =>
              Transform.translate(offset: offset.value, child: child),
          child: child,
        ),
      ),
    );
  }
}
