import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// AES-256-GCM envelopes used for local data at rest and encrypted backups.
///
/// Envelope shapes:
///   * `enc:v2:<keyId>:<nonce>:<ciphertext>:<mac>` — encrypted with a 32-byte
///     device key. `keyId` ([keyIdOf]) names the key without revealing it, so
///     the right key can be found wherever it is kept.
///   * `enc:v1:<nonce>:<ciphertext>:<mac>` — the earlier device envelope with
///     no key id. Still read; never written.
///   * `enc:p1:<iterations>:<salt>:<nonce>:<ciphertext>:<mac>` — encrypted with
///     a key derived from a person's backup passphrase (PBKDF2-HMAC-SHA256).
class CircleCrypto {
  const CircleCrypto._();

  static const String _deviceV1Prefix = 'enc:v1:';
  static const String _devicePrefix = 'enc:v2:';
  static const String _passphrasePrefix = 'enc:p1:';
  static const int passphraseIterations = 100000;

  static final AesGcm _aes = AesGcm.with256bits();

  static bool isEncrypted(String value) =>
      isDeviceEncrypted(value) || value.startsWith(_passphrasePrefix);

  static bool isDeviceEncrypted(String value) =>
      value.startsWith(_devicePrefix) || value.startsWith(_deviceV1Prefix);

  static bool isPassphraseEncrypted(String value) =>
      value.startsWith(_passphrasePrefix);

  /// A short, non-secret name for [key]: the first 12 bytes of its SHA-256.
  static Future<String> keyIdOf(List<int> key) async {
    final hash = await Sha256().hash(key);
    return _b64(hash.bytes.sublist(0, 12));
  }

  /// The key id a device envelope names, or null for a v1 envelope (or
  /// anything that is not a device envelope).
  static String? keyIdIn(String envelope) {
    if (!envelope.startsWith(_devicePrefix)) return null;
    final end = envelope.indexOf(':', _devicePrefix.length);
    return end < 0 ? null : envelope.substring(_devicePrefix.length, end);
  }

  static Future<String> encrypt(String plaintext, List<int> key) async {
    final box = await _aes.encrypt(
      utf8.encode(plaintext),
      secretKey: SecretKey(key),
    );
    return '$_devicePrefix${await keyIdOf(key)}:${_b64(box.nonce)}:'
        '${_b64(box.cipherText)}:${_b64(box.mac.bytes)}';
  }

  static Future<String> decrypt(String envelope, List<int> key) async {
    final List<String> parts;
    if (envelope.startsWith(_devicePrefix)) {
      final all = envelope.substring(_devicePrefix.length).split(':');
      if (all.length != 4) {
        throw const FormatException('That encrypted data is malformed.');
      }
      if (all[0] != await keyIdOf(key)) {
        throw const FormatException('That encrypted data uses another key.');
      }
      parts = all.sublist(1);
    } else if (envelope.startsWith(_deviceV1Prefix)) {
      parts = envelope.substring(_deviceV1Prefix.length).split(':');
      if (parts.length != 3) {
        throw const FormatException('That encrypted data is malformed.');
      }
    } else {
      throw const FormatException('That data is not in a recognised format.');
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

/// Why no key for some encrypted data could be provided.
enum CircleKeyProblem {
  /// Every key store answered, and none holds the key.
  missing,

  /// A key store could not be read, so the key may still exist.
  unreadable,
}

class CircleKeyUnavailable implements Exception {
  const CircleKeyUnavailable(this.problem, [this.cause]);

  final CircleKeyProblem problem;
  final Object? cause;

  @override
  String toString() => 'CircleKeyUnavailable(${problem.name}): $cause';
}

/// Provides the 32-byte keys used to encrypt local Circle data at rest.
abstract class CircleKeyStore {
  /// The key that opens [envelope]: the one its key id names, or for an old
  /// envelope without an id, the first stored key that decrypts it. Never
  /// creates a key. Throws [CircleKeyUnavailable] when no key here opens it.
  /// With [fresh], keys are read from storage again instead of the session
  /// cache.
  Future<List<int>> keyFor(String envelope, {bool fresh = false});

  /// The key to encrypt new data with. While an encrypted circle is stored
  /// this is only ever that circle's key; otherwise the current key, created
  /// if there is none.
  Future<List<int>> keyForWriting();

  /// Removes every stored key (Delete all local data).
  Future<void> deleteAllKeys();
}

class _StoredKey {
  const _StoredKey(this.key, this.entry);

  final List<int> key;

  /// The secure-store entry holding it, or null for the preferences fallback.
  final String? entry;
}

/// Keeps device keys in the platform secure store (Keychain, Keystore,
/// libsecret, Windows credential store).
///
/// Encrypted data names its key by id (see [CircleCrypto.encrypt]), so the
/// key is looked up by what encrypted the data, never by where keys happen to
/// be readable at the moment:
///   * While an encrypted circle is stored, [keyForWriting] returns only its
///     key. A key store that is briefly unreadable makes saving fail; it
///     never switches to another key.
///   * A new key is made only when no encrypted circle is stored, under a
///     fresh entry name, so no stored key is ever overwritten.
///
/// When the secure store cannot be written and no encrypted circle exists,
/// the new key is kept in preferences next to the data (see
/// [keyKeptInAppStorage]); the Privacy screen says so. It is copied into the
/// secure store once that works, keeping the same key and id, and the
/// preferences copy is removed only after a later launch has read the secure
/// copy back. A failed copy is tried at most once per launch.
class SecureCircleKeyStore implements CircleKeyStore {
  SecureCircleKeyStore({
    FlutterSecureStorage? storage,
    Future<SharedPreferences> Function()? preferences,
  }) : _storage = storage ?? defaultStorage,
       _preferences = preferences ?? SharedPreferences.getInstance;

  /// The store the app uses. On Android, `resetOnError` must be false: the
  /// plugin's default (true) wipes every stored secret, including these keys,
  /// whenever the Keystore reports an error. That would leave the encrypted
  /// circle unreadable for good. With it off, an error is surfaced and the
  /// key stays put for a later retry.
  static const FlutterSecureStorage defaultStorage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );

  /// The single key store the app uses, so key creation is serialized.
  static final SecureCircleKeyStore instance = SecureCircleKeyStore();

  /// The entry name used before keys were named per creation; every entry
  /// name starts with it.
  static const String legacyEntryName = 'circle_device_key';
  static const String _entryNamePref = 'circle_device_key_name';
  static const String _fallbackPref = 'circle_device_key_fallback';

  /// The secure-store entry the fallback key was copied to, awaiting a read
  /// in a later launch before the fallback is removed.
  static const String _fallbackCopiedPref = 'circle_device_key_fallback_copy';

  /// The preference holding the encrypted circle. While it is set, no other
  /// key may be used for writing.
  static const String protectedPref = 'circle_people_v1';

  final FlutterSecureStorage _storage;
  final Future<SharedPreferences> Function() _preferences;

  /// Keys already proven to belong to stored data this session, by key id.
  final Map<String, _StoredKey> _verified = {};
  Future<List<int>>? _pendingWrite;

  /// Whether this launch already tried to write a key to the secure store
  /// and failed, or copied the fallback key there. Either way, no more
  /// attempts until the next launch.
  bool _secureWriteSettled = false;

  /// Whether a fallback copy from an earlier launch has been checked.
  bool _copyChecked = false;

  /// Forgets what this instance learned this session, as a new launch would.
  @visibleForTesting
  void resetForTesting() => _forget();

  void _forget() {
    _verified.clear();
    _pendingWrite = null;
    _secureWriteSettled = false;
    _copyChecked = false;
  }

  /// True when the key is not protected by the platform: on the web (the
  /// plugin keeps its own wrapping key in browser storage) or when the key
  /// had to be kept in preferences.
  static Future<bool> keyKeptInAppStorage({SharedPreferences? prefs}) async {
    if (kIsWeb) return true;
    final p = prefs ?? await SharedPreferences.getInstance();
    return (p.getString(_fallbackPref) ?? '').isNotEmpty;
  }

  @override
  Future<List<int>> keyFor(String envelope, {bool fresh = false}) async =>
      (await _find(envelope, fresh: fresh)).key;

  /// Finds the stored key that opens [envelope] without changing which key
  /// is current: an old copy's key must not become the key new data uses.
  Future<_StoredKey> _find(String envelope, {bool fresh = false}) async {
    final id = CircleCrypto.keyIdIn(envelope);
    if (!fresh && id != null && _verified[id] != null) return _verified[id]!;

    final (keys, readError) = await _storedKeys();
    for (final stored in keys) {
      final storedId = await CircleCrypto.keyIdOf(stored.key);
      final opens = id != null
          ? storedId == id
          : await _decrypts(envelope, stored.key);
      if (!opens) continue;
      _verified[storedId] = stored;
      return stored;
    }
    throw CircleKeyUnavailable(
      readError == null
          ? CircleKeyProblem.missing
          : CircleKeyProblem.unreadable,
      readError,
    );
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
    final circle = prefs.getString(protectedPref) ?? '';
    if (CircleCrypto.isDeviceEncrypted(circle)) {
      final stored = await _find(circle);
      await _makeCurrent(stored);
      return stored.key;
    }

    // No encrypted circle: keep using the current key, or make one.
    final (keys, readError) = await _storedKeys();
    if (keys.isNotEmpty) {
      await _makeCurrent(keys.first);
      return keys.first.key;
    }
    if (readError != null) {
      debugPrint(
        'Circle: key store unreadable ($readError); making a new key.',
      );
    }
    final encoded = base64Url.encode(CircleCrypto.randomBytes(32));
    try {
      await _writeNewEntry(prefs, encoded);
    } on Object catch (error) {
      _secureWriteSettled = true;
      debugPrint(
        'Circle: secure key store unavailable ($error); keeping the key in '
        'app storage.',
      );
      if (!await prefs.setString(_fallbackPref, encoded)) {
        throw StateError('could not store the new key');
      }
    }
    return base64Url.decode(encoded);
  }

  /// Removes every key. Throws [CircleKeyUnavailable] when the secure store
  /// could not be read or cleared, so keys may remain there; everything else
  /// is still removed.
  @override
  Future<void> deleteAllKeys() async {
    _forget();
    final prefs = await _preferences();
    await prefs.remove(_fallbackPref);
    await prefs.remove(_fallbackCopiedPref);
    await prefs.remove(_entryNamePref);
    Object? failure;
    try {
      final all = await _storage.readAll();
      for (final name in all.keys) {
        if (!name.startsWith(legacyEntryName)) continue;
        try {
          await _storage.delete(key: name);
        } on Object catch (error) {
          failure ??= error;
        }
      }
    } on Object catch (error) {
      failure ??= error;
    }
    if (failure != null) {
      throw CircleKeyUnavailable(CircleKeyProblem.unreadable, failure);
    }
  }

  static Future<bool> _decrypts(String envelope, List<int> key) async {
    try {
      await CircleCrypto.decrypt(envelope, key);
      return true;
    } on FormatException {
      return false;
    }
  }

  /// Every stored key, the current one first, and the first read error.
  Future<(List<_StoredKey>, Object?)> _storedKeys() async {
    final prefs = await _preferences();
    final found = <_StoredKey>[];
    final seen = <String>{};
    Object? readError;

    void add(String? encoded, String? entry) {
      if (encoded == null || encoded.isEmpty) return;
      try {
        final key = base64Url.decode(encoded);
        if (key.length == 32) found.add(_StoredKey(key, entry));
      } on FormatException {
        // Not a key; ignore it.
      }
    }

    final names = [?prefs.getString(_entryNamePref), legacyEntryName];
    for (final name in names) {
      if (!seen.add(name)) continue;
      try {
        add(await _storage.read(key: name), name);
      } on Object catch (error) {
        readError ??= error;
      }
    }
    add(prefs.getString(_fallbackPref), null);
    try {
      final all = await _storage.readAll();
      for (final entry in all.entries) {
        if (entry.key.startsWith(legacyEntryName) && seen.add(entry.key)) {
          add(entry.value, entry.key);
        }
      }
    } on Object catch (error) {
      readError ??= error;
    }
    await _confirmFallbackCopy(prefs, found);
    return (found, readError);
  }

  /// Once per launch: if an earlier launch copied the fallback key into the
  /// secure store and that copy has now been read back intact, the copy in
  /// preferences is no longer needed and is removed.
  Future<void> _confirmFallbackCopy(
    SharedPreferences prefs,
    List<_StoredKey> found,
  ) async {
    if (_copyChecked) return;
    _copyChecked = true;
    final copied = prefs.getString(_fallbackCopiedPref);
    final fallback = prefs.getString(_fallbackPref);
    if (copied == null || fallback == null) return;
    final readBack = found.any(
      (stored) =>
          stored.entry == copied && base64Url.encode(stored.key) == fallback,
    );
    if (!readBack) return;
    await prefs.remove(_fallbackPref);
    await prefs.remove(_fallbackCopiedPref);
    found.removeWhere((stored) => stored.entry == null);
  }

  /// Makes [stored] the key new data is written with. A key from the
  /// preferences fallback is copied into the secure store when it answers
  /// (tried once per launch); the fallback is kept until a later launch has
  /// read that copy back (see [_confirmFallbackCopy]).
  Future<void> _makeCurrent(_StoredKey stored) async {
    final prefs = await _preferences();
    final entry = stored.entry;
    if (entry != null) {
      if (prefs.getString(_entryNamePref) != entry) {
        await prefs.setString(_entryNamePref, entry);
      }
      return;
    }
    if (_secureWriteSettled) return;
    _secureWriteSettled = true;
    try {
      final copied = await _writeNewEntry(prefs, base64Url.encode(stored.key));
      await prefs.setString(_fallbackCopiedPref, copied);
      final id = await CircleCrypto.keyIdOf(stored.key);
      _verified[id] = _StoredKey(stored.key, copied);
    } on Object catch (error) {
      debugPrint('Circle: key stays in app storage for now ($error).');
    }
  }

  /// Writes [encoded] under a name no other key uses, checks it reads back,
  /// then points the preferences at it. An existing entry is never
  /// overwritten.
  Future<String> _writeNewEntry(SharedPreferences prefs, String encoded) async {
    final suffix = CircleCrypto.randomBytes(
      6,
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    final entry = '${legacyEntryName}_$suffix';
    await _storage.write(key: entry, value: encoded);
    if (await _storage.read(key: entry) != encoded) {
      throw StateError('the new key did not read back');
    }
    if (!await prefs.setString(_entryNamePref, entry)) {
      throw StateError('could not record the new key');
    }
    return entry;
  }
}
