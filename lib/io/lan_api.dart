import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// What the PC tells a phone before pairing. Contains nothing private.
typedef LanHello = Map<String, dynamic> Function();

/// Encrypts Wi-Fi messages with a key made from the pairing code, so other
/// people on the same network cannot read or join.
class LanCipher {
  static const _letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final _aes = AesGcm.with256bits();
  final SecretKey _key;
  LanCipher._(this._key);

  static String newCode() {
    final r = Random.secure();
    final c = List.generate(12, (_) => _letters[r.nextInt(32)]).join();
    return '${c.substring(0, 4)}-${c.substring(4, 8)}-${c.substring(8)}';
  }

  static List<int> newSalt() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256));
  }

  static Future<LanCipher> from(String code, List<int> salt) async {
    final clean = code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    return LanCipher._(await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: 60000, bits: 256)
        .deriveKey(secretKey: SecretKey(utf8.encode(clean)), nonce: salt));
  }

  /// [purpose] stops a request being replayed as a reply.
  Future<Uint8List> lock(Object? json, String purpose) async => (await _aes.encrypt(
          utf8.encode(jsonEncode(json)), secretKey: _key, aad: utf8.encode(purpose)))
      .concatenation();
  Future<Map<String, dynamic>> unlock(Uint8List b, String purpose) async =>
      Map<String, dynamic>.from(jsonDecode(utf8.decode(await _aes.decrypt(
          SecretBox.fromConcatenation(b, nonceLength: 12, macLength: 16),
          secretKey: _key, aad: utf8.encode(purpose)))));
}
