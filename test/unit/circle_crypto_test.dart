import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/services/circle_crypto.dart';

import '../helpers/fake_secure_storage.dart';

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

  group('SecureCircleKeyStore', () {
    late SharedPreferences prefs;
    late FakeSecureStorage storage;

    SecureCircleKeyStore store() =>
        SecureCircleKeyStore(storage: storage, preferences: () async => prefs);

    Future<void> seed(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      prefs = await SharedPreferences.getInstance();
      storage = FakeSecureStorage();
    }

    test('the app store never resets itself on Android errors', () {
      expect(
        SecureCircleKeyStore.defaultStorage.aOptions.toMap()['resetOnError'],
        'false',
      );
    });

    test('creates one key under a fresh entry and reuses it', () async {
      await seed({});
      final keys = store();

      final results = await Future.wait([
        keys.keyForWriting(),
        keys.keyForWriting(),
      ]);
      expect(results[0], results[1]);
      expect(storage.writes, hasLength(1));
      expect(
        storage.writes.single,
        isNot(SecureCircleKeyStore.legacyEntryName),
      );

      expect(await store().existingKey(), results[0]);
      expect(await store().keyForWriting(), results[0]);
      expect(storage.writes, hasLength(1));
    });

    test('reads the key stored before entries were named', () async {
      await seed({});
      final legacy = List<int>.generate(32, (i) => i * 3 % 256);
      storage.values[SecureCircleKeyStore.legacyEntryName] = base64Url.encode(
        legacy,
      );

      expect(await store().existingKey(), legacy);
      expect(await store().keyForWriting(), legacy);
      expect(storage.writes, isEmpty);
    });

    test(
      'a missing key with an encrypted circle is reported, never replaced',
      () async {
        await seed({'circle_people_v1': 'enc:v1:a:b:c'});

        await expectLater(
          store().existingKey(),
          throwsA(
            isA<CircleKeyUnavailable>().having(
              (e) => e.problem,
              'problem',
              CircleKeyProblem.missing,
            ),
          ),
        );
        await expectLater(
          store().keyForWriting(),
          throwsA(isA<CircleKeyUnavailable>()),
        );
        expect(storage.writes, isEmpty);
        expect(prefs.getString('circle_device_key_fallback'), isNull);
      },
    );

    test(
      'a read error with an encrypted circle creates no key anywhere',
      () async {
        await seed({'circle_people_v1': 'enc:v1:a:b:c'});
        storage.failReads = true;

        await expectLater(
          store().keyForWriting(),
          throwsA(
            isA<CircleKeyUnavailable>().having(
              (e) => e.problem,
              'problem',
              CircleKeyProblem.unreadable,
            ),
          ),
        );
        expect(storage.writes, isEmpty);
        expect(prefs.getString('circle_device_key_fallback'), isNull);
        expect(prefs.getString('circle_device_key_name'), isNull);
      },
    );

    test('a new key never overwrites an unreadable entry', () async {
      await seed({});
      storage.values[SecureCircleKeyStore.legacyEntryName] = 'old-key';
      storage.unreadable.add(SecureCircleKeyStore.legacyEntryName);

      await store().keyForWriting();

      expect(storage.values[SecureCircleKeyStore.legacyEntryName], 'old-key');
      expect(
        storage.writes,
        isNot(contains(SecureCircleKeyStore.legacyEntryName)),
      );
    });

    test('without a secure store the key is kept in app storage, said so, and '
        'moved into the secure store later', () async {
      await seed({});
      storage
        ..failReads = true
        ..failWrites = true;

      final key = await store().keyForWriting();
      expect(prefs.getString('circle_device_key_fallback'), isNotNull);
      expect(
        await SecureCircleKeyStore.keyKeptInAppStorage(prefs: prefs),
        isTrue,
      );
      expect(await store().existingKey(), key);

      storage
        ..failReads = false
        ..failWrites = false;
      expect(await store().existingKey(), key);
      expect(storage.values.values, contains(base64Url.encode(key)));
      expect(prefs.getString('circle_device_key_fallback'), isNull);
      expect(
        await SecureCircleKeyStore.keyKeptInAppStorage(prefs: prefs),
        isFalse,
      );
      expect(await store().existingKey(), key);
    });
  });
}
