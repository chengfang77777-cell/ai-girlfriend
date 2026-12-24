import '../data/deepseek_api.dart';
import '../data/llm_provider.dart';

/// 测试语言 / 识图模型的连接：发一句最短的话，报告用了多久。设置页和首次引导共用。
Future<({bool ok, String message})> checkChatModel(
    LlmProvider provider, String key) async {
  final api = DeepSeekApi(apiKey: key, provider: provider, maxRetries: 1);
  final watch = Stopwatch()..start();
  try {
    final reply = await api.completeText(
      messages: [
        {'role': 'user', 'content': '只回答两个字：你好'},
      ],
      maxTokens: 20,
    );
    final seconds = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
    return (
      ok: true,
      message:
          reply.isEmpty ? '连上了，但模型没有回话（用时 $seconds 秒）' : '连接正常，用时 $seconds 秒'
    );
  } catch (error) {
    final text = '$error';
    for (final message in accountProblemMessages) {
      if (text.contains(message)) return (ok: false, message: message);
    }
    if (text.contains('401') || text.contains('403') || text.contains('认证失败')) {
      return (ok: false, message: '密钥不对：${provider.vendorName}拒绝了这把密钥');
    }
    if (text.contains('402')) {
      return (ok: false, message: '密钥没问题，但${provider.vendorName}的账户余额不足');
    }
    if (text.contains('Timeout') || text.contains('Socket')) {
      return (ok: false, message: '连不上${provider.vendorName}，检查一下网络再试');
    }
    return (
      ok: false,
      message: '连接失败：${text.length > 120 ? text.substring(0, 120) : text}'
    );
  } finally {
    api.dispose();
  }
}
