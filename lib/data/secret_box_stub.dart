/// 没有 DPAPI 的平台：不加密。
class SecretBox {
  const SecretBox();

  static const String prefix = 'dpapi:';

  bool get available => false;

  /// 加密失败（或本平台不支持）时返回 null，由调用方决定怎么办。
  String? seal(String plain) => null;

  /// 解不开时返回 null。
  String? open(String sealed) => null;
}
