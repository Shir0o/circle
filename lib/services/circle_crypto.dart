import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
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

  static bool isDeviceEncrypted(String value) =>
      value.startsWith(_devicePrefix);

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

/// Why the device key could not be provided.
enum CircleKeyProblem {
  /// The key store answered, but holds no key for this install.
  missing,

  /// The key store could not be read at all.
  unreadable,
}

class CircleKeyUnavailable implements Exception {
  const CircleKeyUnavailable(this.problem, [this.cause]);

  final CircleKeyProblem problem;
  final Object? cause;

  @override
  String toString() => 'CircleKeyUnavailable(${problem.name}): $cause';
}

/// Provides the 32-byte key used to encrypt local Circle data at rest.
abstract class CircleKeyStore {
  /// The key for data that is already encrypted. Throws
  /// [CircleKeyUnavailable] when it is missing or unreadable; never creates
  /// one.
  Future<List<int>> existingKey();

  /// The key to encrypt new data with. A key is created only when none is
  /// stored and no encrypted circle exists; otherwise this throws
  /// [CircleKeyUnavailable] rather than strand the encrypted circle.
  Future<List<int>> keyForWriting();
}

/// Keeps the device key in the platform secure store (Keychain, Keystore,
/// libsecret, Windows credential store).
///
/// Two rules keep encrypted data from being stranded:
///   * A key is never written over another: each new key gets a fresh entry
///     name, recorded in preferences. Old entries are left in place, so a key
///     that is only temporarily unreadable can still be used later.
///   * A key is never created while an encrypted circle exists. If its key is
///     missing or unreadable, the app shows a recovery screen instead.
///
/// When the secure store cannot be used and no encrypted circle exists yet,
/// the key is kept in preferences next to the data (see
/// [keyKeptInAppStorage]); the Privacy screen says so. It is moved into the
/// secure store once that works again.
class SecureCircleKeyStore implements CircleKeyStore {
  SecureCircleKeyStore({
    FlutterSecureStorage? storage,
    Future<SharedPreferences> Function()? preferences,
  }) : _storage = storage ?? defaultStorage,
       _preferences = preferences ?? SharedPreferences.getInstance;

  /// The store the app uses. On Android, `resetOnError` must be false: the
  /// plugin's default (true) wipes every stored secret, including this key,
  /// whenever the Keystore reports an error. That would leave the encrypted
  /// circle unreadable for good. With it off, an error is surfaced and the
  /// key stays put for a later retry.
  static const FlutterSecureStorage defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  /// The single key store the app uses, so key creation is serialized.
  static final SecureCircleKeyStore instance = SecureCircleKeyStore();

  /// The entry name used before keys were named per creation.
  static const String legacyEntryName = 'circle_device_key';
  static const String _entryNamePref = 'circle_device_key_name';
  static const String _fallbackPref = 'circle_device_key_fallback';

  /// Preferences that hold data encrypted with the device key, and must never
  /// be left without it. The sync token is not listed: it uses the same key,
  /// so an unreadable token alone means there is no encrypted circle to
  /// protect, and the token can be re-entered.
  static const List<String> protectedPrefs = ['circle_people_v1'];

  final FlutterSecureStorage _storage;
  final Future<SharedPreferences> Function() _preferences;
  Future<List<int>>? _pendingWrite;

  /// True when the key is not protected by the platform: on the web (the
  /// plugin keeps its own wrapping key in browser storage) or when the key
  /// had to be kept in preferences.
  static Future<bool> keyKeptInAppStorage({SharedPreferences? prefs}) async {
    if (kIsWeb) return true;
    final p = prefs ?? await SharedPreferences.getInstance();
    return (p.getString(_fallbackPref) ?? '').isNotEmpty;
  }

  @override
  Future<List<int>> existingKey() async {
    final key = await _readKey();
    if (key == null) {
      throw const CircleKeyUnavailable(CircleKeyProblem.missing);
    }
    return key;
  }

  @override
  Future<List<int>> keyForWriting() {
    // One at a time, so two callers never create two different keys.
    return _pendingWrite ??= _keyForWriting().whenComplete(
      () => _pendingWrite = null,
    );
  }

  Future<List<int>> _keyForWriting() async {
    final prefs = await _preferences();
    try {
      final key = await _readKey();
      if (key != null) return key;
      if (_protectedDataExists(prefs)) {
        throw const CircleKeyUnavailable(CircleKeyProblem.missing);
      }
    } on CircleKeyUnavailable catch (error) {
      if (_protectedDataExists(prefs)) rethrow;
      debugPrint(
        'Circle: secure key store unreadable ($error); creating a new key.',
      );
    }
    return _createKey(prefs);
  }

  bool _protectedDataExists(SharedPreferences prefs) => protectedPrefs.any(
    (name) => CircleCrypto.isDeviceEncrypted(prefs.getString(name) ?? ''),
  );

  /// Reads the current key: null when none is stored, [CircleKeyUnavailable]
  /// when the store cannot be read and there is no preferences fallback.
  Future<List<int>?> _readKey() async {
    final prefs = await _preferences();
    final fallback = prefs.getString(_fallbackPref) ?? '';
    final entry = prefs.getString(_entryNamePref) ?? legacyEntryName;
    String? encoded;
    try {
      encoded = await _storage.read(key: entry);
    } on Object catch (error) {
      if (fallback.isNotEmpty) return base64Url.decode(fallback);
      throw CircleKeyUnavailable(CircleKeyProblem.unreadable, error);
    }
    if (encoded != null && encoded.isNotEmpty) return base64Url.decode(encoded);
    if (fallback.isEmpty) return null;

    // A key kept in preferences during an outage: move it into the secure
    // store now that it answers, under a fresh entry name.
    try {
      await _writeNewEntry(prefs, fallback);
      await prefs.remove(_fallbackPref);
    } on Object catch (error) {
      debugPrint(
        'Circle: could not move the key into the secure store ($error).',
      );
    }
    return base64Url.decode(fallback);
  }

  Future<List<int>> _createKey(SharedPreferences prefs) async {
    final encoded = base64Url.encode(CircleCrypto.randomBytes(32));
    try {
      await _writeNewEntry(prefs, encoded);
    } on Object catch (error) {
      debugPrint(
        'Circle: secure key store unavailable ($error); keeping the key in '
        'app storage.',
      );
      await prefs.setString(_fallbackPref, encoded);
    }
    return base64Url.decode(encoded);
  }

  /// Writes [encoded] under a name no other key uses, then points the
  /// preferences at it. An existing entry is never overwritten.
  Future<void> _writeNewEntry(SharedPreferences prefs, String encoded) async {
    final suffix = CircleCrypto.randomBytes(6)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final entry = '${legacyEntryName}_$suffix';
    await _storage.write(key: entry, value: encoded);
    await prefs.setString(_entryNamePref, entry);
  }
}
