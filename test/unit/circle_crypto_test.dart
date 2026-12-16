import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/services/circle_crypto.dart';

class _FakeSecureStorage extends FlutterSecureStorage {
  _FakeSecureStorage();

  final Map<String, String> values = {};
  bool failReads = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failReads) throw Exception('secure store unavailable');
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failReads) throw Exception('secure store unavailable');
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

void main() {
  final key = List<int>.generate(32, (i) => i);

  test('device-key encryption round-trips and hides the plaintext', () async {
    final encrypted = await CircleCrypto.encrypt('{"name":"Maya Chen"}', key);

    expect(CircleCrypto.isEncrypted(encrypted), isTrue);
    expect(encrypted, isNot(contains('Maya')));
    expect(await CircleCrypto.decrypt(encrypted, key), '{"name":"Maya Chen"}');
  });

  test('device-key decryption rejects the wrong key', () async {
    final encrypted = await CircleCrypto.encrypt('secret', key);
    final wrongKey = List<int>.generate(32, (i) => 255 - i);

    await expectLater(
      CircleCrypto.decrypt(encrypted, wrongKey),
      throwsFormatException,
    );
  });

  test('passphrase encryption round-trips with PBKDF2+AES-GCM', () async {
    final encrypted = await CircleCrypto.encryptWithPassphrase(
      'circle backup payload',
      'correct horse battery staple',
      iterations: 1000,
    );

    expect(CircleCrypto.isPassphraseEncrypted(encrypted), isTrue);
    expect(encrypted, isNot(contains('circle backup payload')));
    expect(
      await CircleCrypto.decryptWithPassphrase(
        encrypted,
        'correct horse battery staple',
      ),
      'circle backup payload',
    );
  });

  test('passphrase decryption rejects the wrong passphrase', () async {
    final encrypted = await CircleCrypto.encryptWithPassphrase(
      'circle backup payload',
      'right passphrase',
      iterations: 1000,
    );

    await expectLater(
      CircleCrypto.decryptWithPassphrase(encrypted, 'wrong passphrase'),
      throwsFormatException,
    );
  });

  test('malformed envelopes are rejected', () async {
    await expectLater(
      CircleCrypto.decrypt('enc:v1:bad', key),
      throwsFormatException,
    );
    await expectLater(
      CircleCrypto.decryptWithPassphrase('enc:p1:bad', 'pass'),
      throwsFormatException,
    );
    await expectLater(
      CircleCrypto.decrypt(jsonEncode({'not': 'encrypted'}), key),
      throwsFormatException,
    );
  });

  test(
    'device key survives a secure-store outage and is adopted back',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = _FakeSecureStorage()..failReads = true;

      final first = SecureCircleKeyStore(
        storage: storage,
        preferences: () async => prefs,
      );
      final outageKey = await first.deviceKey();
      expect(prefs.getString('circle_device_key_fallback'), isNotNull);

      storage.failReads = false;
      final second = SecureCircleKeyStore(
        storage: storage,
        preferences: () async => prefs,
      );

      expect(await second.deviceKey(), outageKey);
      expect(storage.values['circle_device_key'], isNotNull);
      expect(prefs.getString('circle_device_key_fallback'), isNull);
    },
  );
}
