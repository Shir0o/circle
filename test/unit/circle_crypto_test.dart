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

  test('envelopes name their key and old v1 envelopes still open', () async {
    final encrypted = await CircleCrypto.encrypt('secret', key);
    final id = await CircleCrypto.keyIdOf(key);

    expect(encrypted, startsWith('enc:v2:$id:'));
    expect(CircleCrypto.keyIdIn(encrypted), id);

    final v1 = 'enc:v1:${encrypted.substring('enc:v2:$id:'.length)}';
    expect(CircleCrypto.keyIdIn(v1), isNull);
    expect(CircleCrypto.isDeviceEncrypted(v1), isTrue);
    expect(await CircleCrypto.decrypt(v1, key), 'secret');
  });

  group('SecureCircleKeyStore', () {
    late SharedPreferences prefs;
    late FakeSecureStorage storage;
    final k1 = List<int>.generate(32, (i) => i);
    final k2 = List<int>.generate(32, (i) => 255 - i);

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
      expect(await store().keyForWriting(), results[0]);
      expect(storage.writes, hasLength(1));
    });

    test('finds the key that opens a v1 envelope, including the legacy '
        'entry', () async {
      await seed({});
      storage.values[SecureCircleKeyStore.legacyEntryName] = base64Url.encode(
        k1,
      );
      final v2 = await CircleCrypto.encrypt('x', k1);
      final v1 = 'enc:v1:${v2.split(':').sublist(3).join(':')}';

      expect(await store().keyFor(v1), k1);
      expect(await store().keyFor(v2), k1);
      expect(storage.writes, isEmpty);
    });

    test(
      'a missing key with an encrypted circle is reported, never replaced',
      () async {
        await seed({'circle_people_v1': await CircleCrypto.encrypt('x', k1)});

        await expectLater(
          store().keyForWriting(),
          throwsA(
            isA<CircleKeyUnavailable>().having(
              (e) => e.problem,
              'problem',
              CircleKeyProblem.missing,
            ),
          ),
        );
        expect(storage.writes, isEmpty);
        expect(prefs.getString('circle_device_key_fallback'), isNull);
      },
    );

    test(
      'a read error with an encrypted circle creates no key anywhere',
      () async {
        await seed({'circle_people_v1': await CircleCrypto.encrypt('x', k1)});
        storage.values['circle_device_key_a'] = base64Url.encode(k1);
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
      },
    );

    test('scenario D: a read error never switches an encrypted circle to the '
        'fallback key', () async {
      // The circle is under K1 in the secure store; a stale fallback K2 sits
      // in preferences.
      await seed({
        'circle_people_v1': await CircleCrypto.encrypt('x', k1),
        'circle_device_key_fallback': base64Url.encode(k2),
        'circle_device_key_name': 'circle_device_key_a',
      });
      storage.values['circle_device_key_a'] = base64Url.encode(k1);

      // Fresh session, store briefly unreadable: no key rather than K2.
      storage.failReads = true;
      await expectLater(
        store().keyForWriting(),
        throwsA(isA<CircleKeyUnavailable>()),
      );

      // A session that already proved K1 keeps using it.
      storage.failReads = false;
      final keys = store();
      expect(await keys.keyFor(prefs.getString('circle_people_v1')!), k1);
      storage.failReads = true;
      expect(await keys.keyForWriting(), k1);
    });

    test('scenario A: a circle saved under the fallback key opens after the '
        'secure store recovers', () async {
      // Start fresh during an outage: no circle, secure store down, so the
      // new circle is saved under a fallback key K2.
      await seed({'circle_device_key_name': 'circle_device_key_a'});
      storage.values['circle_device_key_a'] = base64Url.encode(k1);
      storage
        ..failReads = true
        ..failWrites = true;
      final fallback = await store().keyForWriting();
      expect(fallback, isNot(k1));
      await prefs.setString(
        'circle_people_v1',
        await CircleCrypto.encrypt('new circle', fallback),
      );

      // The store recovers and K1 reads again: the circle still opens with
      // K2, which is copied into the secure store; writes keep using K2.
      storage
        ..failReads = false
        ..failWrites = false;
      final keys = store();
      final circle = prefs.getString('circle_people_v1')!;
      expect(await keys.keyFor(circle), fallback);
      expect(await keys.keyForWriting(), fallback);
      // The fallback stays until a later launch reads the copy back.
      expect(prefs.getString('circle_device_key_fallback'), isNotNull);

      final nextLaunch = store();
      expect(await nextLaunch.keyFor(circle), fallback);
      expect(prefs.getString('circle_device_key_fallback'), isNull);
      expect(await store().keyFor(circle), fallback);
      expect(
        await SecureCircleKeyStore.keyKeptInAppStorage(prefs: prefs),
        isFalse,
      );
    });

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

    test('without a secure store the key is kept in app storage and said '
        'so', () async {
      await seed({});
      storage
        ..failReads = true
        ..failWrites = true;

      await store().keyForWriting();

      expect(prefs.getString('circle_device_key_fallback'), isNotNull);
      expect(
        await SecureCircleKeyStore.keyKeptInAppStorage(prefs: prefs),
        isTrue,
      );
    });

    test('the fallback is kept while the copy cannot be read back', () async {
      await seed({});
      storage
        ..failReads = true
        ..failWrites = true;
      final made = await store().keyForWriting();
      await prefs.setString(
        'circle_people_v1',
        await CircleCrypto.encrypt('circle', made),
      );

      // The store accepts writes again and the key is copied there, but in
      // the next launch that copy cannot be read: the fallback must stay.
      storage
        ..failReads = false
        ..failWrites = false;
      expect(await store().keyForWriting(), made);
      storage.failReads = true;
      expect(await store().keyForWriting(), made);
      expect(prefs.getString('circle_device_key_fallback'), isNotNull);
    });

    test('an unwritable store is tried once per launch, not on every '
        'save', () async {
      await seed({});
      storage
        ..failReads = true
        ..failWrites = true;
      final keys = store();
      final made = await keys.keyForWriting();
      await prefs.setString(
        'circle_people_v1',
        await CircleCrypto.encrypt('circle', made),
      );
      final attempts = storage.writeAttempts;

      for (var i = 0; i < 5; i++) {
        expect(await keys.keyForWriting(), made);
      }
      expect(storage.writeAttempts, attempts);

      // A new launch tries once more.
      await store().keyForWriting();
      expect(storage.writeAttempts, attempts + 1);
    });

    test('deleteAllKeys reports a key store it cannot clear', () async {
      await seed({'circle_device_key_fallback': base64Url.encode(k2)});
      storage.failReads = true;

      await expectLater(
        store().deleteAllKeys(),
        throwsA(isA<CircleKeyUnavailable>()),
      );
      expect(prefs.getString('circle_device_key_fallback'), isNull);
    });

    test('deleteAllKeys removes every key entry and the fallback', () async {
      await seed({
        'circle_device_key_fallback': base64Url.encode(k2),
        'circle_device_key_name': 'circle_device_key_a',
      });
      storage.values
        ..['circle_device_key'] = base64Url.encode(k1)
        ..['circle_device_key_a'] = base64Url.encode(k1)
        ..['unrelated'] = 'kept';

      await store().deleteAllKeys();

      expect(storage.values.keys, ['unrelated']);
      expect(prefs.getString('circle_device_key_fallback'), isNull);
      expect(prefs.getString('circle_device_key_name'), isNull);
    });
  });
}
