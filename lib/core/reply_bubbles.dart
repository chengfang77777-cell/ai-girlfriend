/// 把她的一条回复拆成几条气泡，像连着发了几条消息；短的回复不拆。
///
/// 只影响显示：聊天记录里存的、发给模型的仍然是完整的一条。
/// 规则是从左到右贪心地拼句子，所以流式回复边写边拆时，前面已经显示出来的
/// 气泡不会变，只有最后一条在长。
List<String> splitReplyBubbles(String text, {int maxBubbles = 3}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];

  final bubbles = <String>[];
  // 她自己换了行的地方一定分开
  for (final paragraph in trimmed.split(RegExp(r'\s*\n+\s*'))) {
    if (paragraph.isEmpty) continue;
    var current = '';
    for (final sentence in _sentences(paragraph)) {
      // 这条已经够一句话的分量，再接上下一句就太长：另起一条
      if (current.runes.length >= _minBubble &&
          current.runes.length + sentence.runes.length > _softMax) {
        bubbles.add(current);
        current = sentence;
      } else {
        current += sentence;
      }
    }
    if (current.isNotEmpty) bubbles.add(current);
  }

  // 条数太多时，后面的并进最后一条
  while (bubbles.length > maxBubbles && bubbles.length > 1) {
    final last = bubbles.removeLast();
    bubbles[bubbles.length - 1] = '${bubbles.last}$last';
  }
  return bubbles;
}

/// 少于这么多字的不单独成条（“嗯。”“好啦。”会和后面那句并在一起）。
const _minBubble = 12;

/// 一条气泡大约这么多字；再接一句会超过时另起一条。
const _softMax = 30;

/// 句末标点（连着的算一组），后面紧跟的引号、括号归这一句。
final _sentenceEnd = RegExp(r'[。！？!?…～~]+[”’」』）)]*');

/// 按句末标点切成句子，标点留在句子里；最后没写完的半句也算一句。
List<String> _sentences(String paragraph) {
  final result = <String>[];
  var start = 0;
  for (final match in _sentenceEnd.allMatches(paragraph)) {
    result.add(paragraph.substring(start, match.end));
    start = match.end;
  }
  if (start < paragraph.length) result.add(paragraph.substring(start));
  return result;
}
