import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

/// DATA_BLOB（wincrypt.h）
final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptNative = Int32 Function(
    Pointer<_Blob> input,
    Pointer<Void> description,
    Pointer<_Blob> entropy,
    Pointer<Void> reserved,
    Pointer<Void> prompt,
    Uint32 flags,
    Pointer<_Blob> output);
typedef _CryptDart = int Function(Pointer<_Blob>, Pointer<Void>, Pointer<_Blob>,
    Pointer<Void>, Pointer<Void>, int, Pointer<_Blob>);
typedef _AllocNative = Pointer<Void> Function(Uint32 flags, IntPtr bytes);
typedef _AllocDart = Pointer<Void> Function(int flags, int bytes);
typedef _FreeNative = Pointer<Void> Function(Pointer<Void> memory);
typedef _FreeDart = Pointer<Void> Function(Pointer<Void> memory);

/// Windows DPAPI（CryptProtectData / CryptUnprotectData）。
class SecretBox {
  const SecretBox();

  /// 存进数据库的密文前缀；没有它的就是以前留下的明文。
  static const String prefix = 'dpapi:';

  /// CRYPTPROTECT_UI_FORBIDDEN：任何情况下都不弹系统窗口。
  static const int _noUi = 0x1;

  /// LPTR：申请的内存清零。
  static const int _zeroed = 0x40;

  bool get available => Platform.isWindows;

  String? seal(String plain) {
    if (!available) return null;
    final sealed = _run('CryptProtectData', utf8.encode(plain));
    return sealed == null ? null : '$prefix${base64Encode(sealed)}';
  }

  String? open(String sealed) {
    if (!available || !sealed.startsWith(prefix)) return null;
    try {
      final plain = _run(
          'CryptUnprotectData', base64Decode(sealed.substring(prefix.length)));
      return plain == null ? null : utf8.decode(plain);
    } on FormatException {
      return null;
    }
  }

  Uint8List? _run(String function, List<int> input) {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final alloc = kernel.lookupFunction<_AllocNative, _AllocDart>('LocalAlloc');
    final free = kernel.lookupFunction<_FreeNative, _FreeDart>('LocalFree');
    final crypt = DynamicLibrary.open('crypt32.dll')
        .lookupFunction<_CryptNative, _CryptDart>(function);

    // 至少申请 1 字节：空内容时指针也要有效
    final bytes = alloc(_zeroed, input.length + 1).cast<Uint8>();
    final blobs = alloc(_zeroed, sizeOf<_Blob>() * 2).cast<_Blob>();
    if (bytes == nullptr || blobs == nullptr) {
      if (bytes != nullptr) free(bytes.cast());
      if (blobs != nullptr) free(blobs.cast());
      return null;
    }
    final output = blobs + 1;
    try {
      bytes.asTypedList(input.length).setAll(0, input);
      blobs.ref
        ..size = input.length
        ..data = bytes;
      final ok =
          crypt(blobs, nullptr, nullptr, nullptr, nullptr, _noUi, output);
      if (ok == 0) return null;
      final result =
          Uint8List.fromList(output.ref.data.asTypedList(output.ref.size));
      output.ref.data
          .asTypedList(output.ref.size)
          .fillRange(0, output.ref.size, 0);
      free(output.ref.data.cast());
      return result;
    } finally {
      // 明文不在内存里多留
      bytes.asTypedList(input.length).fillRange(0, input.length, 0);
      free(bytes.cast());
      free(blobs.cast());
    }
  }
}
