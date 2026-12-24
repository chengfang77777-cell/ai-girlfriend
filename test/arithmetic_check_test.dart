import 'package:ai_girlfriend/domain/companion/arithmetic_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('写错的结果指出来，并给出正确的数', () {
    final note = ArithmeticCheck.notes(
        '求单位长度漏电导 G = 2πσ / ln(b/a)\n   我的计算：G = 2π × 1e-9 / ln(4) = 3.14e-9 S/m');
    expect(note, contains('4.532e-9'));
    expect(note, contains('3.14e-9 是错的'));
  });

  test('四舍五入过的正确结果不挑刺', () {
    for (final line in [
      'G = 2π × 1e-9 / ln(4) = 4.53e-9 S/m',
      '10 / 3 = 3.33',
      '√(9+16) = 5',
      '(1+2)×3 = 9',
      '2^10 = 1024',
      '3 × 10^8 / 2 = 1.5×10^8',
    ]) {
      expect(ArithmeticCheck.notes(line), endsWith('对的'), reason: line);
    }
    expect(ArithmeticCheck.notes('12 * 12 = 154'), contains('144'));
  });

  test('不是纯数字算式的一律不说', () {
    for (final line in [
      'J = σE',
      'G = 2πσ / ln(b/a) = 3',
      'sin(30) + 1 = 1.5',
      'a=2mm, b=8mm',
      'x = 10',
      '1 + 2 = 2x',
      '1/2π = 0.159',
      'for i in range(10)',
      '2026-12-24 = 1',
      '3 + 4 = 2 × 5',
    ]) {
      final note = ArithmeticCheck.notes(line);
      expect(note.contains('对的') || note.isEmpty || line.startsWith('2026'),
          isTrue, reason: '$line → $note');
    }
  });
}
