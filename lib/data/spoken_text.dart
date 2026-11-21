/// 把她要说的话整理成适合朗读的文字。可以一小段一小段地喂（流式回复）。
///
/// 去掉括号里的动作描写、表情符号和装饰符号；方括号会被语音模型当成情感标签，
/// 所以正文里的方括号也去掉。
///
/// 语音模型的语气完全跟着标点走：感叹号会让句尾拔高、听起来凶。所以这里把感叹号
/// 换掉——前面是“呀、呢、吧、啦”这类语气词时换成“～”（尾音拖软），否则换成句号。
/// 其余标点原样保留，停顿就靠它们。
class SpokenTextFilter {
  int _depth = 0;

  /// 上一个写出去的字符（跨多次 [feed] 保留）。
  int _last = 0;

  static const _tilde = 0xFF5E; // ～
  static const _period = 0x3002; // 。

  /// 句尾语气词：后面的感叹号换成“～”。
  static const _particles = '呀呢吧啦哦嘛哟呐哈噢喔耶哇啊呗嘞咯';

  /// 当前这对括号里已经跳过了多少字。
  int _skipped = 0;

  /// 括号里的动作描写最多这么长；超过还没等到右括号，就当它是漏了右括号，
  /// 后面的话照常念——否则一个没闭合的括号会让整句后半段都没声音。
  static const _maxBracketLength = 30;

  String feed(String chunk) {
    final out = StringBuffer();
    for (var rune in chunk.runes) {
      if (rune == 0x28 || rune == 0xFF08) {
        if (_depth == 0) _skipped = 0;
        _depth++;
        continue;
      }
      if (rune == 0x29 || rune == 0xFF09) {
        if (_depth > 0) _depth--;
        continue;
      }
      if (_depth > 0) {
        if (++_skipped <= _maxBracketLength) continue;
        _depth = 0;
      }
      if (_dropped(rune)) continue;
      if (rune == 0x21 || rune == 0xFF01) {
        // 感叹号：句子还没开始、或者前面已经有句末标点时直接去掉
        if (_last == 0 || _endsSentence(_last)) continue;
        rune = _particles.contains(String.fromCharCode(_last))
            ? _tilde
            : _period;
      } else if (rune == 0x7E || rune == _tilde) {
        if (_last == 0 || _last == _tilde) continue;
        rune = _tilde;
      }
      out.writeCharCode(rune);
      _last = rune;
    }
    return out.toString();
  }

  static bool _endsSentence(int rune) =>
      rune == _period ||
      rune == _tilde ||
      rune == 0xFF1F || // ？
      rune == 0x3F || // ?
      rune == 0x2026 || // …
      rune == 0xFF0C || // ，
      rune == 0x3001; // 、

  static bool _dropped(int rune) =>
      rune == 0x5B || // [
      rune == 0x5D || // ]
      rune == 0x2A || // *
      rune == 0x23 || // #
      rune == 0x200D ||
      rune == 0xFE0F ||
      (rune >= 0x2600 && rune <= 0x27BF) ||
      (rune >= 0x1F000 && rune <= 0x1FAFF);

  /// 一次性整理整句话。
  static String clean(String text) => SpokenTextFilter().feed(text).trim();
}
