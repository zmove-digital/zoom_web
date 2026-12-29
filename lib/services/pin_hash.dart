import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Hash com salt do PIN, para que o Supabase nunca armazene o PIN em texto
/// plano. O PIN continua disponível apenas no cache local do dispositivo para
/// cifrar arquivos de backup com [BackupCrypto].
class PinHash {
  const PinHash._();

  static String newSalt() {
    final Random random = Random.secure();
    final List<int> bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64.encode(bytes);
  }

  static String hash(String pin, String salt) {
    final Digest digest = SHA256Digest();
    final Uint8List input = Uint8List.fromList(
      utf8.encode('$salt:$pin'),
    );
    return base64.encode(digest.process(input));
  }

  static bool verify(String pin, String salt, String expectedHash) {
    if (salt.isEmpty || expectedHash.isEmpty) return false;
    final String candidate = hash(pin, salt);
    if (candidate.length != expectedHash.length) return false;
    int diff = 0;
    for (int i = 0; i < candidate.length; i++) {
      diff |= candidate.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
    }
    return diff == 0;
  }
}
