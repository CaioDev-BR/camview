import 'dart:convert';

import 'package:crypto/crypto.dart';

const _charset = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

/// Hash proprietário "Sofia" usado no login DVRIP das câmeras Xiongmai/iCSee.
///
/// É o MD5 da senha, mas com cada par de bytes somado (mod 62) e mapeado para
/// um alfabeto base62 - não é o MD5 hexadecimal comum.
String sofiaHash(String password) {
  final digest = md5.convert(utf8.encode(password)).bytes;
  final buffer = StringBuffer();
  for (var i = 0; i < digest.length; i += 2) {
    buffer.write(_charset[(digest[i] + digest[i + 1]) % 62]);
  }
  return buffer.toString();
}
