import 'dart:math' as math;

/// 在本机把屏幕原文里写好的算式重新算一遍。
///
/// 语言模型口算不可靠（把 2π×1e-9/ln4 = 3.14e-9 说成没问题），这里只管能完整算出来的纯数字算式，
/// 带未知数、三角函数（分不清角度还是弧度）的一律跳过，宁可不说也不说错。
class ArithmeticCheck {
  const ArithmeticCheck._();

  /// 逐条写出算过的结果，最多 [max] 条；没有能算的返回空串。
  static String notes(String text, {int max = 6}) {
    final found = <String>[];
    for (final line in text.split('\n')) {
      final parts = line.split(RegExp('[=＝]'));
      for (var i = 0; i + 1 < parts.length && found.length < max; i++) {
        final source = _tail(parts[i]);
        final value = source == null ? null : evaluate(source);
        final written = _leadingNumber(parts[i + 1]);
        if (value == null || written == null) continue;
        found.add(_same(value, written.value, written.text)
            ? '$source = ${written.text}，对的'
            : '$source 应该等于 ${format(value)}，写的 ${written.text} 是错的');
      }
    }
    return found.join('；');
  }

  static String format(double value) {
    if (value == 0) return '0';
    final size = value.abs();
    return size >= 1e6 || size < 1e-3
        ? value.toStringAsExponential(3)
        : double.parse(value.toStringAsPrecision(5)).toString();
  }

  /// 写出来的数按它自己的有效位数算，差半个末位以内都算对。
  static bool _same(double value, double written, String text) {
    final digits = text
        .split(RegExp('[eE×]'))
        .first
        .replaceAll(RegExp(r'[^0-9]'), '')
        .replaceFirst(RegExp('^0+'), '')
        .length;
    final size = written == 0 ? value.abs() : written.abs();
    final slack = math.max(size * 0.006,
        size == 0 ? 0 : math.pow(10, (math.log(size) / math.ln10).floor() - digits + 1) * 0.51);
    return (value - written).abs() <= slack;
  }

  static final _number = RegExp(
      r'^\s*[≈约]?\s*([-+−]?\d+(?:\.\d+)?(?:[eE][-+−]?\d+|\s*[×x*]\s*10\s*\^\s*\(?[-+−]?\d+\)?)?)');

  static ({double value, String text})? _leadingNumber(String part) {
    final match = _number.firstMatch(part);
    if (match == null) return null;
    // 后面还接着算（“= 2 × 3”）就不是结果；接的是未知数（“= 2x”）也不是
    final rest = part.substring(match.end);
    if (RegExp(r'^\s*[-+−*/×÷·^(（]|^[a-zA-Zπ]').hasMatch(rest)) return null;
    final value = evaluate(match.group(1)!, bare: true);
    return value == null ? null : (value: value, text: match.group(1)!.trim());
  }

  /// 等号左边那段里，最后一截像算式的部分（去掉前面的“我的计算：”）。
  static String? _tail(String part) {
    final text = part.split(RegExp('[：:，,；;。]')).last.trim();
    return text.isEmpty || text.length > 80 ? null : text;
  }

  /// 算不出来（有不认识的字、不是算式）返回 null。
  static double? evaluate(String source, {bool bare = false}) {
    final text = source
        .replaceAll(RegExp('[×·∙]'), '*')
        .replaceAll('÷', '/')
        .replaceAll('−', '-')
        .replaceAll('（', '(')
        .replaceAll('）', ')')
        .replaceAll('π', ' pi ')
        .replaceAll('√', ' sqrt ');
    final tokens = <String>[];
    final pattern =
        RegExp(r'\s*(\d+(?:\.\d+)?(?:[eE][-+]?\d+)?|pi|ln|lg|sqrt|exp|[-+*/^()])');
    var at = 0;
    final trimmed = text.trimRight();
    while (at < trimmed.length) {
      final match = pattern.matchAsPrefix(trimmed, at);
      if (match == null) return null;
      tokens.add(match.group(1)!);
      at = match.end;
    }
    // 光一个数字不算算式
    if (!bare && tokens.length < 3) return null;
    try {
      final parser = _Parser(tokens);
      final value = parser.sum();
      return parser.done && value.isFinite ? value : null;
    } on FormatException {
      return null;
    }
  }
}

class _Parser {
  _Parser(this._tokens);

  final List<String> _tokens;
  int _at = 0;

  String? get _next => _at < _tokens.length ? _tokens[_at] : null;
  bool get done => _at == _tokens.length;

  double sum() {
    var value = product();
    while (_next == '+' || _next == '-') {
      value = _tokens[_at++] == '+' ? value + product() : value - product();
    }
    return value;
  }

  double product() {
    var value = signed();
    for (;;) {
      final next = _next;
      if (next == '*') {
        _at++;
        value *= signed();
      } else if (next == '/') {
        _at++;
        value /= signed();
      } else if (next != null && !const {'+', '-', ')', '^'}.contains(next)) {
        // “1/2π” 这样写的到底怎么结合说不准：除号后面省略乘号的不算
        if (_at >= 2 && _tokens[_at - 2] == '/') throw const FormatException();
        value *= signed();
      } else {
        return value;
      }
    }
  }

  double signed() {
    if (_next == '-') {
      _at++;
      return -signed();
    }
    if (_next == '+') {
      _at++;
      return signed();
    }
    final base = atom();
    if (_next != '^') return base;
    _at++;
    return math.pow(base, signed()).toDouble();
  }

  double atom() {
    final token = _next;
    if (token == null) throw const FormatException();
    _at++;
    if (token == '(') {
      final value = sum();
      if (_next != ')') throw const FormatException();
      _at++;
      return value;
    }
    return switch (token) {
      'pi' => math.pi,
      'ln' => math.log(atom()),
      'lg' => math.log(atom()) / math.ln10,
      'sqrt' => math.sqrt(atom()),
      'exp' => math.exp(atom()),
      _ => double.tryParse(token) ?? (throw const FormatException()),
    };
  }
}
