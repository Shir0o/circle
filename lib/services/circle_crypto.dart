import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AES-256-GCM envelopes used for local data at rest and encrypted backups.
///
/// Two envelope shapes are produced:
///   * `enc:v1:<nonce>:<ciphertext>:<mac>` — encrypted with a 32-byte device
///     key kept in the platform secure store (SharedPreferences is only a
///     fallback for platforms/tests without a secure-store plugin).
///   * `enc:p1:<iterations>:<salt>:<nonce>:<ciphertext>:<mac>` — encrypted with
///     a key derived from a person's backup passphrase (PBKDF2-HMAC-SHA256).
class CircleCrypto {
  const CircleCrypto._();

  static const String _devicePrefix = 'enc:v1:';
  static const String _passphrasePrefix = 'enc:p1:';
  static const int passphraseIterations = 100000;

  static final AesGcm _aes = AesGcm.with256bits();

  static bool isEncrypted(String value) =>
      value.startsWith(_devicePrefix) || value.startsWith(_passphrasePrefix);

  static bool isPassphraseEncrypted(String value) =>
      value.startsWith(_passphrasePrefix);

  static Future<String> encrypt(String plaintext, List<int> key) async {
    final box = await _aes.encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(key),
    );
    return '$_devicePrefix${_b64(box.nonce)}:${_b64(box.cipherText)}:${_b64(box.mac.bytes)}';
  }

  static Future<String> decrypt(String envelope, List<int> key) async {
    if (!envelope.startsWith(_devicePrefix)) {
      throw const FormatException('That data is not in a recognised format.');
    }
    final parts = envelope.substring(_devicePrefix.length).split(':');
    if (parts.length != 3) {
      throw const FormatException('That encrypted data is malformed.');
    }
    try {
      final box = SecretBox(
        _unb64(parts[1]),
        nonce: _unb64(parts[0]),
        mac: Mac(_unb64(parts[2])),
      );
      final clear = await _aes.decrypt(box, secretKey: SecretKey(key));
      return utf8.decode(clear);
    } on Object {
      throw const FormatException('That encrypted data could not be unlocked.');
    }
  }

  static Future<String> encryptWithPassphrase(
    String plaintext,
    String passphrase, {
    int iterations = passphraseIterations,
    List<int>? salt,
    List<int>? nonce,
  }) async {
    final actualSalt = salt ?? randomBytes(16);
    final key = await _deriveKey(passphrase, actualSalt, iterations);
    final box = await _aes.encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(key),
      nonce: nonce,
    );
    return '$_passphrasePrefix$iterations:${_b64(actualSalt)}:'
        '${_b64(box.nonce)}:${_b64(box.cipherText)}:${_b64(box.mac.bytes)}';
  }

  static Future<String> decryptWithPassphrase(
    String envelope,
    String passphrase,
  ) async {
    if (!envelope.startsWith(_passphrasePrefix)) {
      throw const FormatException('That backup is not passphrase-encrypted.');
    }
    final parts = envelope.substring(_passphrasePrefix.length).split(':');
    if (parts.length != 5) {
      throw const FormatException('That encrypted backup is malformed.');
    }
    try {
      final iterations = int.parse(parts[0]);
      if (iterations <= 0) throw const FormatException();
      final salt = _unb64(parts[1]);
      final box = SecretBox(
        _unb64(parts[3]),
        nonce: _unb64(parts[2]),
        mac: Mac(_unb64(parts[4])),
      );
      final key = await _deriveKey(passphrase, salt, iterations);
      final clear = await _aes.decrypt(box, secretKey: SecretKey(key));
      return utf8.decode(clear);
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException(
        'That backup could not be unlocked. Check the passphrase.',
      );
    }
  }

  static Future<List<int>> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) async {
    final kdf = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final key = await kdf.deriveKey(
      secretKey: SecretKey(utf8.encode(passphrase)),
      nonce: salt,
    );
    return key.extractBytes();
  }

  static List<int> randomBytes(int length) {
    final random = Random.secure();
    return List<int>.generate(length, (_) => random.nextInt(256));
  }

  static String _b64(List<int> bytes) => base64Url.encode(bytes);

  static List<int> _unb64(String value) => base64Url.decode(value);
}

/// Provides the 32-byte key used to encrypt local Circle data at rest.
abstract class CircleKeyStore {
  Future<List<int>> deviceKey();
}

/// Stores the device key in the platform secure store (Keychain / Keystore /
/// libsecret / Windows credential store). Tests and unsupported platforms fall
/// back to a generated key in SharedPreferences so the app still starts.
class SecureCircleKeyStore implements CircleKeyStore {
  SecureCircleKeyStore({
    FlutterSecureStorage? storage,
    Future<SharedPreferences> Function()? preferences,
  }) : _storage = storage ?? const FlutterSecureStorage(),
       _preferences = preferences ?? SharedPreferences.getInstance;

  static const String _secureKey = 'circle_device_key';
  static const String _fallbackKey = 'circle_device_key_fallback';

  final FlutterSecureStorage _storage;
  final Future<SharedPreferences> Function() _preferences;
  List<int>? _cached;

  @override
  Future<List<int>> deviceKey() async {
    final cached = _cached;
    if (cached != null) return cached;

    String? encoded;
    var usedFallback = false;
    try {
      encoded = await _storage.read(key: _secureKey);
      if (encoded == null || encoded.isEmpty) {
        final prefs = await _preferences();
        final fallback = prefs.getString(_fallbackKey);
        if (fallback != null && fallback.isNotEmpty) {
          // Recover a key written while the secure store was unavailable so
          // data encrypted under it stays readable, then finish migrating it.
          encoded = fallback;
          await _storage.write(key: _secureKey, value: encoded);
          await prefs.remove(_fallbackKey);
        } else {
          encoded = base64Url.encode(CircleCrypto.randomBytes(32));
          await _storage.write(key: _secureKey, value: encoded);
        }
      }
    } on Object {
      usedFallback = true;
    }

    if (usedFallback) {
      final prefs = await _preferences();
      encoded = prefs.getString(_fallbackKey);
      if (encoded == null || encoded.isEmpty) {
        encoded = base64Url.encode(CircleCrypto.randomBytes(32));
        await prefs.setString(_fallbackKey, encoded);
      }
    }

    final key = base64Url.decode(encoded!);
    _cached = key;
    return key;
  }
}
