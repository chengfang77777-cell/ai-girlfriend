import '../models/message.dart';

/// 在聊天记录里找 [query]，返回命中的消息下标，新的在前。不分大小写，首尾空格不算。
List<int> searchMessages(List<Message> messages, String query) {
  final word = query.trim().toLowerCase();
  if (word.isEmpty) return const [];
  return [
    for (var i = messages.length - 1; i >= 0; i--)
      if (messages[i].content.toLowerCase().contains(word)) i,
  ];
}
