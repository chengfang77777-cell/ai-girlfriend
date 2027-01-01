import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/domain/companion/pet_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 24 寸 1080p、100% 缩放大约是这个数
  const perCm = 36.1;

  PetLayout at(double cm, {bool seeThrough = true}) =>
      PetLayout(sizeCm: cm, pixelsPerCm: perCm, seeThrough: seeThrough);

  test('她在屏幕上就是设定的那么高，最小到最大都放得进窗口', () {
    for (final cm in [
      CompanionSettings.minPetSizeCm,
      CompanionSettings.defaultPetSizeCm,
      CompanionSettings.maxPetSizeCm,
    ]) {
      final layout = at(cm);
      expect(layout.figure.height, closeTo(cm * perCm, 1));
      final window = Offset.zero & layout.window;
      expect(window.contains(layout.stage.topLeft), isTrue);
      expect(layout.stage.right, lessThanOrEqualTo(window.right));
      expect(layout.stage.bottom, lessThanOrEqualTo(window.bottom));
      expect(layout.stage.contains(layout.figure.topLeft), isTrue);
      expect(layout.stage.contains(layout.figure.center), isTrue);
    }
  });

  test('默认是正常桌宠的大小，不是两厘米的小点', () {
    expect(CompanionSettings.defaultPetSizeCm, inInclusiveRange(5, 8));
  });

  test('按钮平时在头顶；头顶伸出屏幕了就换到脚下', () {
    final layout = at(6);
    expect(layout.above(EdgeInsets.zero), isTrue);
    expect(layout.above(EdgeInsets.only(top: layout.figure.top)), isFalse);
  });
}
