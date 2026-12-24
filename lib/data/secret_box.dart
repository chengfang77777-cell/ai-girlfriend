/// 把密钥加密后再存进本机数据库。Windows 上用系统自带的 DPAPI：
/// 只有这台电脑上的这个 Windows 账户能解开。其余平台原样返回（没有对应能力）。
export 'secret_box_stub.dart' if (dart.library.ffi) 'secret_box_ffi.dart';
