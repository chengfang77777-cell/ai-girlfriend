import 'dart:math';

import 'package:flutter/painting.dart';

/// 桌宠小窗怎么摆：窗口多大、她站在哪、气泡和按钮放哪边。全是逻辑像素。
///
/// 去掉背景时窗口比她大一圈：上下各留一条放气泡和按钮，空着的地方是透明的，
/// 点下去落到后面的窗口上，所以她可以很小、又不挤着字。
class PetLayout {
  const PetLayout._(this.window, this.stage, this.figure, this.seeThrough);

  /// [sizeCm] 是她从头顶到脚底的高度，[pixelsPerCm] 是这块屏幕一厘米多少像素。
  factory PetLayout(
      {required double sizeCm,
      required double pixelsPerCm,
      required bool seeThrough}) {
    final tall = max(56.0, sizeCm * pixelsPerCm).roundToDouble();
    if (!seeThrough) {
      // 带背景的是一张小卡片，要放得下顶栏和输入框
      final height = (tall * 1.25).clamp(380.0, 900.0).roundToDouble();
      final window = Size((height * .68).roundToDouble(), height);
      return PetLayout._(window, Offset.zero & window, Offset.zero & window, false);
    }
    final stage = Size((tall * stageWidth).ceilToDouble(),
        (tall * stageHeight).ceilToDouble());
    final width = max(minWidth, stage.width);
    final window = Size(width, stage.height + band * 2);
    final stageRect =
        Offset((width - stage.width) / 2, band) & stage;
    final foot = stageRect.bottom - tall * footRoom;
    return PetLayout._(
        window,
        stageRect,
        // 站着时身体的宽度，伸出去的手不算：靠边时手可以伸到屏幕外
        Rect.fromLTRB(width / 2 - tall * .2, foot - tall, width / 2 + tall * .2,
            foot),
        true);
  }

  /// 画面比她高、比她宽多少：举手、伸懒腰、张开胳膊都要画得下。
  /// `vrm_viewer.html` 的 `_framePet` 按同样的数取景。
  static const double stageHeight = 1.42, stageWidth = 1.3, footRoom = .06;

  /// 上下各留的一条、窗口最窄多少（气泡要放得下一行话）
  static const double band = 210, minWidth = 340;

  final Size window;

  /// 画她的那一块
  final Rect stage;

  /// 她站着占的地方（头顶到脚底）
  final Rect figure;
  final bool seeThrough;

  /// 气泡和按钮放在她头顶上面；她挨着屏幕顶上、放不下时改放脚下。
  /// [hidden] 是窗口四边伸到屏幕外的部分。
  bool above(EdgeInsets hidden) =>
      figure.top - hidden.top >= band * .85 ||
      window.height - figure.bottom - hidden.bottom < band * .85;
}
