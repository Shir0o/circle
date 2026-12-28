import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/providers/people_provider.dart';
import 'package:circle/services/circle_crypto.dart';
import 'package:circle/services/circle_mcp.dart';

import '../helpers/fake_secure_storage.dart';

class _FlakyKeyStore implements CircleKeyStore {
  bool fail = true;
  final List<int> key = List<int>.generate(32, (i) => i);

  @override
  Future<List<int>> keyFor(String envelope, {bool fresh = false}) async =>
      _key();

  @override
  Future<List<int>> keyForWriting() async => _key();

  @override
  Future<void> deleteAllKeys() async {}

  List<int> _key() {
    if (fail) {
      throw const CircleKeyUnavailable(CircleKeyProblem.unreadable);
    }
    return key;
  }
}

/// Hands out keys normally, but makes the secure store unreadable right
/// after the first key is written, as if it failed between write and check.
class _ReadsFailAfterWrite implements CircleKeyStore {
  _ReadsFailAfterWrite(this._inner, this._storage);

  final CircleKeyStore _inner;
  final FakeSecureStorage _storage;

  @override
  Future<List<int>> keyFor(String envelope, {bool fresh = false}) =>
      _inner.keyFor(envelope, fresh: fresh);

  @override
  Future<List<int>> keyForWriting() async {
    final key = await _inner.keyForWriting();
    _storage.failReads = true;
    return key;
  }

  @override
  Future<void> deleteAllKeys() => _inner.deleteAllKeys();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 7, 4));

  Person person({
    required int id,
    required String name,
    LifeStage stage = LifeStage.adult,
    int bMonth = 1,
    int bDay = 1,
    int? bYear,
  }) {
    return Person(
      id: id,
      name: name,
      stage: stage,
      bMonth: bMonth,
      bDay: bDay,
      bYear: bYear,
    );
  }

  group('PeopleProvider storage', () {
    test('fresh install has zero people and does not write storage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.people, isEmpty);
      expect(prefs.getString('circle_people_v1'), isNull);
    });

    test('corrupt stored JSON is backed up and the app starts empty', () async {
      const corrupt = '{this is "not" valid json';
      SharedPreferences.setMockInitialValues({'circle_people_v1': corrupt});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.people, isEmpty);
      final backup = prefs.getString('circle_people_v1_backup')!;
      expect(backup, startsWith('enc:v2:'));
      expect(backup, isNot(contains(corrupt)));
      expect(
        await CircleCrypto.decrypt(
          backup,
          await SecureCircleKeyStore.instance.keyFor(backup),
        ),
        corrupt,
      );
      // The plaintext payload is removed once the encrypted backup is stored.
      expect(prefs.getString('circle_people_v1'), isNull);
    });

    test('damaged backup is not duplicated on repeated launches', () async {
      const corrupt = '{this is "not" valid json';
      SharedPreferences.setMockInitialValues({'circle_people_v1': corrupt});
      final prefs = await SharedPreferences.getInstance();
      await PeopleProvider(prefs: prefs, clock: clock).init();
      final backup = prefs.getString('circle_people_v1_backup');

      // Simulate a launch where the plaintext could not be removed.
      await prefs.setString('circle_people_v1', corrupt);
      await PeopleProvider(prefs: prefs, clock: clock).init();

      expect(prefs.getString('circle_people_v1'), isNull);
      expect(prefs.getString('circle_people_v1_backup'), backup);
      expect(
        prefs.getKeys().where(
          (k) => k.startsWith('circle_people_v1_backup_'),
        ),
        isEmpty,
      );
    });

    test('valid stored data loads into people', () async {
      final stored = [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college, bMonth: 3),
        person(id: 2, name: 'Diego Morales', bMonth: 4),
      ];
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode(stored.map((p) => p.toJson()).toList()),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.people.map((p) => p.name), [
        'Maya Chen',
        'Diego Morales',
      ]);
    });

    test('legacy plaintext storage is migrated to encrypted on load', () async {
      final legacy = jsonEncode([person(id: 1, name: 'Maya Chen').toJson()]);
      SharedPreferences.setMockInitialValues({'circle_people_v1': legacy});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.people.map((p) => p.name), ['Maya Chen']);
      final stored = prefs.getString('circle_people_v1')!;
      expect(stored, startsWith('enc:v2:'));
      expect(stored, isNot(contains('Maya')));
    });

    test('first save writes encrypted storage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(prefs.getString('circle_people_v1'), isNull);
      await provider.savePerson(person(id: 7, name: 'New Member'));

      final stored = prefs.getString('circle_people_v1');
      expect(stored, isNotNull);
      expect(stored!, startsWith('enc:v2:'));
      expect(stored, isNot(contains('New Member')));
    });

    test('encrypted storage round-trips across provider instances', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final first = PeopleProvider(prefs: prefs, clock: clock);
      await first.init();
      await first.savePerson(person(id: 7, name: 'Maya Chen'));

      final second = PeopleProvider(prefs: prefs, clock: clock);
      await second.init();

      expect(second.people.map((p) => p.name), ['Maya Chen']);
    });

    test('clearAll removes people and stored payloads', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(
        prefs: prefs,
        clock: clock,
        keyStore: SecureCircleKeyStore(
          storage: FakeSecureStorage(),
          preferences: () async => prefs,
        ),
      );
      await provider.init();
      await provider.savePerson(person(id: 1, name: 'Maya Chen'));

      await provider.clearAll();

      expect(provider.people, isEmpty);
      expect(provider.selectedPerson, isNull);
      expect(prefs.getString('circle_people_v1'), isNull);
      expect(prefs.getString('circle_people_v1_backup'), isNull);
    });
  });

  group('PeopleProvider never strands an encrypted circle', () {
    final keyA = List<int>.generate(32, (i) => i);
    final keyB = List<int>.generate(32, (i) => 255 - i);
    late SharedPreferences prefs;
    late FakeSecureStorage storage;

    SecureCircleKeyStore keys() =>
        SecureCircleKeyStore(storage: storage, preferences: () async => prefs);

    String peopleJson(List<Person> people) =>
        jsonEncode(people.map((p) => p.toJson()).toList());

    Future<String> encryptedCircle(
      List<int> key, [
      String name = 'Maya Chen',
    ]) => CircleCrypto.encrypt(peopleJson([person(id: 1, name: name)]), key);

    Future<void> seed(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      prefs = await SharedPreferences.getInstance();
      storage = FakeSecureStorage();
    }

    void storeKey(String entry, List<int> key) {
      storage.values[entry] = base64Url.encode(key);
    }

    Future<PeopleProvider> open([CircleKeyStore? keyStore]) async {
      final provider = PeopleProvider(
        prefs: prefs,
        clock: clock,
        keyStore: keyStore ?? keys(),
      );
      await provider.init();
      return provider;
    }

    Future<void> expectSaveRefused(PeopleProvider provider) async {
      await expectLater(
        provider.savePerson(person(id: 9, name: 'New Person')),
        throwsStateError,
      );
      expect(provider.people.map((p) => p.name), isNot(contains('New Person')));
    }

    Iterable<String> setAside() =>
        prefs.getKeys().where((k) => k.startsWith('circle_people_v1_locked_'));

    test(
      'the wrong key locks the circle; a save does not overwrite it',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({'circle_people_v1': stored});
        storeKey('circle_device_key', keyB);

        final provider = await open();

        expect(provider.storageProblem, CircleStorageProblem.keyMissing);
        expect(provider.people, isEmpty);
        await expectSaveRefused(provider);
        expect(prefs.getString('circle_people_v1'), stored);
        expect(prefs.getString('circle_people_v1_backup'), isNull);
        expect(storage.writes, isEmpty);
      },
    );

    test(
      'tampered encrypted data locks the circle and is kept as is',
      () async {
        final good = await encryptedCircle(keyA);
        final parts = good.split(':');
        parts[4] = parts[4].replaceRange(
          0,
          2,
          parts[4].startsWith('AA') ? 'BB' : 'AA',
        );
        final tampered = parts.join(':');
        await seed({'circle_people_v1': tampered});
        storeKey('circle_device_key', keyA);

        final provider = await open();

        expect(provider.storageProblem, CircleStorageProblem.cannotDecrypt);
        await expectSaveRefused(provider);
        expect(prefs.getString('circle_people_v1'), tampered);
      },
    );

    test('a v1 circle opens with whichever stored key decrypts it', () async {
      final v2 = await encryptedCircle(keyA);
      final v1 = 'enc:v1:${v2.split(':').sublist(3).join(':')}';
      await seed({
        'circle_people_v1': v1,
        'circle_device_key_name': 'circle_device_key_b',
      });
      storeKey('circle_device_key_b', keyB);
      storeKey('circle_device_key_old', keyA);

      final provider = await open();

      expect(provider.isLocked, isFalse);
      expect(provider.people.map((p) => p.name), ['Maya Chen']);
    });

    test('a missing key locks the circle and no new key is made', () async {
      final stored = await encryptedCircle(keyA);
      await seed({'circle_people_v1': stored});

      final provider = await open();

      expect(provider.storageProblem, CircleStorageProblem.keyMissing);
      await expectSaveRefused(provider);
      expect(storage.writes, isEmpty);
      expect(prefs.getString('circle_device_key_fallback'), isNull);
      expect(prefs.getString('circle_people_v1'), stored);
    });

    test(
      'a key read error creates no key, and Try again unlocks once the store '
      'answers',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({'circle_people_v1': stored});
        storeKey('circle_device_key', keyA);
        storage.failReads = true;

        final provider = await open();

        expect(provider.storageProblem, CircleStorageProblem.keyUnreadable);
        await expectSaveRefused(provider);
        expect(storage.writes, isEmpty);
        expect(prefs.getString('circle_device_key_fallback'), isNull);
        expect(prefs.getString('circle_people_v1'), stored);

        // Still failing: stays locked through the retry.
        await provider.retryUnlock();
        expect(provider.isLocked, isTrue);

        storage.failReads = false;
        await provider.retryUnlock();

        expect(provider.isLocked, isFalse);
        expect(provider.people.map((p) => p.name), ['Maya Chen']);
      },
    );

    test('scenario A: Start fresh during an outage, then the store recovers: '
        'the new circle still opens', () async {
      final old = await encryptedCircle(keyA, 'Old Circle');
      await seed({
        'circle_people_v1': old,
        'circle_device_key_name': 'circle_device_key_a',
      });
      storeKey('circle_device_key_a', keyA);
      storage
        ..failReads = true
        ..failWrites = true;

      final provider = await open();
      expect(provider.storageProblem, CircleStorageProblem.keyUnreadable);
      await provider.startFresh();
      await provider.savePerson(person(id: 2, name: 'Diego Morales'));

      storage
        ..failReads = false
        ..failWrites = false;
      final reopened = await open();

      expect(reopened.isLocked, isFalse);
      expect(reopened.people.map((p) => p.name), ['Diego Morales']);
      // And the set-aside circle is offered back now that its key reads.
      expect(reopened.recoverableCopies.single.people.map((p) => p.name), [
        'Old Circle',
      ]);
    });

    test('scenario B: a copy set aside by Start fresh opens once its key '
        'reads again, even after a new key took over', () async {
      final old = await encryptedCircle(keyA, 'Old Circle');
      await seed({
        'circle_people_v1': old,
        'circle_device_key_name': 'circle_device_key_e1',
      });
      storeKey('circle_device_key_e1', keyA);
      storage.unreadable.add('circle_device_key_e1');

      final provider = await open();
      expect(provider.isLocked, isTrue);
      await provider.startFresh();
      await provider.savePerson(person(id: 2, name: 'Diego Morales'));
      expect(
        prefs.getString('circle_device_key_name'),
        isNot('circle_device_key_e1'),
      );

      storage.unreadable.clear();
      final reopened = await open();

      expect(reopened.people.map((p) => p.name), ['Diego Morales']);
      final copy = reopened.recoverableCopies.single;
      expect(copy.people.map((p) => p.name), ['Old Circle']);

      expect((await reopened.mergeCopy(copy)).add.length, 1);
      expect(reopened.people.map((p) => p.name), [
        'Diego Morales',
        'Old Circle',
      ]);
    });

    test('scenario C: a save made before the load finishes waits for it and '
        'never overwrites a locked circle', () async {
      final stored = await encryptedCircle(keyA);
      await seed({'circle_people_v1': stored});

      final provider = PeopleProvider(
        prefs: prefs,
        clock: clock,
        keyStore: keys(),
      );
      // No await on init: save straight away.
      await expectLater(
        provider.savePerson(person(id: 9, name: 'Too Early')),
        throwsStateError,
      );
      expect(provider.isLocked, isTrue);
      expect(prefs.getString('circle_people_v1'), stored);
    });

    test(
      'a save made before the load finishes keeps the loaded people',
      () async {
        await seed({'circle_people_v1': await encryptedCircle(keyA)});
        storeKey('circle_device_key', keyA);

        final provider = PeopleProvider(
          prefs: prefs,
          clock: clock,
          keyStore: keys(),
        );
        await provider.savePerson(person(id: 9, name: 'Diego Morales'));

        expect(provider.people.map((p) => p.name), [
          'Maya Chen',
          'Diego Morales',
        ]);
      },
    );

    test('scenario D: a read error mid-session never re-keys the circle to '
        'the fallback key', () async {
      final stored = await encryptedCircle(keyA);
      await seed({
        'circle_people_v1': stored,
        'circle_device_key_name': 'circle_device_key_a',
        'circle_device_key_fallback': base64Url.encode(keyB),
      });
      storeKey('circle_device_key_a', keyA);

      final provider = await open();
      expect(provider.people.map((p) => p.name), ['Maya Chen']);

      storage.failReads = true;
      await provider.savePerson(person(id: 2, name: 'Diego Morales'));

      final saved = prefs.getString('circle_people_v1')!;
      expect(CircleCrypto.keyIdIn(saved), await CircleCrypto.keyIdOf(keyA));
      storage.failReads = false;
      expect((await open()).people.map((p) => p.name), [
        'Maya Chen',
        'Diego Morales',
      ]);
    });

    test('a failed save leaves the circle in memory unchanged', () async {
      await seed({});
      final flaky = _FlakyKeyStore()..fail = false;
      final fresh = PeopleProvider(prefs: prefs, clock: clock, keyStore: flaky);
      await fresh.savePerson(person(id: 1, name: 'Maya Chen'));
      flaky.fail = true;
      await expectLater(
        fresh.savePerson(person(id: 2, name: 'Diego Morales')),
        throwsA(isA<CircleKeyUnavailable>()),
      );
      expect(fresh.people.map((p) => p.name), ['Maya Chen']);
    });

    test(
      'Start fresh sets the locked circle aside and saves with a new key',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({'circle_people_v1': stored});
        final provider = await open();
        expect(provider.isLocked, isTrue);

        await provider.startFresh();
        await provider.savePerson(person(id: 2, name: 'Diego Morales'));

        expect(setAside(), hasLength(1));
        expect(prefs.getString(setAside().single), stored);
        expect(provider.people.map((p) => p.name), ['Diego Morales']);
        final reopened = await open();
        expect(reopened.people.map((p) => p.name), ['Diego Morales']);
        expect(reopened.unopenableCopies, 1);
      },
    );

    test('Start fresh can restore people from a backup', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      final provider = await open();

      await provider.startFresh(restore: [person(id: 5, name: 'Sofia Reyes')]);

      expect((await open()).people.map((p) => p.name), ['Sofia Reyes']);
    });

    test(
      'a restore that cannot be saved puts the locked circle back',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({'circle_people_v1': stored});
        final flaky = _FlakyKeyStore();
        final provider = await open(flaky);
        expect(provider.isLocked, isTrue);

        await expectLater(
          provider.startFresh(restore: [person(id: 5, name: 'Sofia Reyes')]),
          throwsA(isA<CircleKeyUnavailable>()),
        );

        expect(provider.isLocked, isTrue);
        expect(prefs.getString('circle_people_v1'), stored);
        expect(setAside(), isEmpty);
      },
    );

    test('a 1.9.0 copy in the backup key is offered back when a key opens '
        'it, and reported when none does', () async {
      final copy = await encryptedCircle(keyA, 'Kept By 1.9.0');
      await seed({'circle_people_v1_backup': copy});
      storeKey('circle_device_key', keyA);

      final provider = await open();
      expect(provider.recoverableCopies.single.people.map((p) => p.name), [
        'Kept By 1.9.0',
      ]);
      await provider.restoreCopy(provider.recoverableCopies.single);
      expect(provider.people.map((p) => p.name), ['Kept By 1.9.0']);
      expect(prefs.getString('circle_people_v1_backup'), isNull);

      await seed({'circle_people_v1_backup': copy});
      final noKey = await open();
      expect(noKey.recoverableCopies, isEmpty);
      expect(noKey.unopenableCopies, 1);
    });

    test('E: two saves at once both land, in memory and on disk', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      storeKey('circle_device_key', keyA);
      final provider = await open();

      await Future.wait([
        provider.savePerson(person(id: 2, name: 'Diego Morales')),
        provider.savePerson(person(id: 3, name: 'Sofia Reyes')),
      ]);

      const all = ['Maya Chen', 'Diego Morales', 'Sofia Reyes'];
      expect(provider.people.map((p) => p.name), all);
      expect((await open()).people.map((p) => p.name), all);
    });

    test('E: a save, a delete and an MCP change at once all land', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      storeKey('circle_device_key', keyA);
      final provider = await open();

      await Future.wait<Object?>([
        provider.savePerson(person(id: 2, name: 'Diego Morales')),
        provider.deletePerson(1),
        provider.savePerson(person(id: 3, name: 'Sofia Reyes')),
      ]);

      const left = ['Diego Morales', 'Sofia Reyes'];
      expect(provider.people.map((p) => p.name), left);
      expect((await open()).people.map((p) => p.name), left);
    });

    test(
      'E: a failed write does not stop the writes queued after it',
      () async {
        final flaky = _FlakyKeyStore()..fail = false;
        await seed({
          'circle_people_v1': await CircleCrypto.encrypt(
            peopleJson([person(id: 1, name: 'Maya Chen')]),
            flaky.key,
          ),
        });
        final provider = await open(flaky);

        flaky.fail = true;
        final failed = provider.savePerson(
          person(id: 2, name: 'Diego Morales'),
        );
        await expectLater(failed, throwsA(isA<CircleKeyUnavailable>()));
        flaky.fail = false;
        await provider.savePerson(person(id: 3, name: 'Sofia Reyes'));

        expect(provider.people.map((p) => p.name), [
          'Maya Chen',
          'Sofia Reyes',
        ]);
      },
    );

    test('F: merging keeps both people when an id clashes, counts each kind, '
        'and only then removes the copy', () async {
      final copy = CircleCrypto.encrypt(
        peopleJson([
          person(id: 1, name: 'Maya Chen'),
          person(id: 2, name: 'Diego Changed'),
          person(id: 3, name: 'Sofia Reyes'),
        ]),
        keyA,
      );
      await seed({
        'circle_people_v1': await CircleCrypto.encrypt(
          peopleJson([
            person(id: 1, name: 'Maya Chen'),
            person(id: 2, name: 'Diego Morales'),
          ]),
          keyA,
        ),
        'circle_people_v1_locked_1': await copy,
      });
      storeKey('circle_device_key', keyA);
      final provider = await open();

      final plan = provider.planMerge(provider.recoverableCopies.single);
      expect(plan.add.map((p) => p.name), ['Diego Changed', 'Sofia Reyes']);
      expect(plan.identical, 1);
      expect(plan.renumbered, 1);

      final done = await provider.mergeCopy(provider.recoverableCopies.single);
      expect(done.add.length, 2);
      const merged = [
        'Maya Chen',
        'Diego Morales',
        'Diego Changed',
        'Sofia Reyes',
      ];
      expect(provider.people.map((p) => p.name), merged);
      expect(provider.people.map((p) => p.id).toSet(), hasLength(4));
      expect(
        provider.people.firstWhere((p) => p.name == 'Diego Morales').id,
        2,
      );
      expect(setAside(), isEmpty);
      expect((await open()).people.map((p) => p.name), merged);
    });

    test('F: a failed merge keeps the copy', () async {
      final flaky = _FlakyKeyStore()..fail = false;
      await seed({
        'circle_people_v1': await CircleCrypto.encrypt(
          peopleJson([person(id: 1, name: 'Maya Chen')]),
          flaky.key,
        ),
        'circle_people_v1_locked_1': await CircleCrypto.encrypt(
          peopleJson([person(id: 1, name: 'Maya Changed')]),
          flaky.key,
        ),
      });
      final provider = await open(flaky);
      final copy = provider.recoverableCopies.single;

      flaky.fail = true;
      await expectLater(provider.mergeCopy(copy), throwsA(anything));

      expect(provider.people.map((p) => p.name), ['Maya Chen']);
      expect(setAside(), ['circle_people_v1_locked_1']);
    });

    test('G: restoring a copy while the circle is open sets the circle aside '
        'first', () async {
      await seed({
        'circle_people_v1': await encryptedCircle(keyA, 'Current Person'),
        'circle_people_v1_locked_1': await encryptedCircle(keyA, 'Old Circle'),
      });
      storeKey('circle_device_key', keyA);
      final provider = await open();
      expect(provider.isLocked, isFalse);

      await provider.restoreCopy(provider.recoverableCopies.single);

      expect(provider.people.map((p) => p.name), ['Old Circle']);
      expect(provider.recoverableCopies.single.people.map((p) => p.name), [
        'Current Person',
      ]);
      final reopened = await open();
      expect(reopened.people.map((p) => p.name), ['Old Circle']);
      expect(reopened.recoverableCopies.single.people.map((p) => p.name), [
        'Current Person',
      ]);
    });

    test('G: a failed restore leaves the open circle in place', () async {
      final flaky = _FlakyKeyStore()..fail = false;
      final current = await CircleCrypto.encrypt(
        peopleJson([person(id: 1, name: 'Current Person')]),
        flaky.key,
      );
      await seed({
        'circle_people_v1': current,
        'circle_people_v1_locked_1': await CircleCrypto.encrypt(
          peopleJson([person(id: 1, name: 'Old Circle')]),
          flaky.key,
        ),
      });
      final provider = await open(flaky);

      flaky.fail = true;
      await expectLater(
        provider.restoreCopy(provider.recoverableCopies.single),
        throwsA(anything),
      );

      expect(provider.people.map((p) => p.name), ['Current Person']);
      expect(prefs.getString('circle_people_v1'), current);
      expect(setAside(), ['circle_people_v1_locked_1']);
    });

    test('clearAll still clears the circle when keys cannot be removed, and '
        'says so', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      storeKey('circle_device_key', keyA);
      final provider = await open();
      storage.failReads = true;

      await expectLater(
        provider.clearAll(),
        throwsA(isA<CircleKeyUnavailable>()),
      );

      expect(provider.people, isEmpty);
      expect(prefs.getString('circle_people_v1'), isNull);
    });

    test('clearAll removes set-aside copies and every key', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      final provider = await open();
      await provider.startFresh();
      await provider.savePerson(person(id: 2, name: 'Diego Morales'));

      await provider.clearAll();

      expect(setAside(), isEmpty);
      expect(prefs.getString('circle_people_v1'), isNull);
      expect(
        storage.values.keys.where((k) => k.startsWith('circle_device_key')),
        isEmpty,
      );
      expect(prefs.getString('circle_device_key_fallback'), isNull);
    });

    test('migration swaps in a copy checked against the stored key', () async {
      final plaintext = peopleJson([person(id: 1, name: 'Maya Chen')]);
      await seed({'circle_people_v1': plaintext});

      final provider = await open();

      expect(provider.people.map((p) => p.name), ['Maya Chen']);
      final stored = prefs.getString('circle_people_v1')!;
      expect(stored, startsWith('enc:v2:'));
      expect(
        await CircleCrypto.decrypt(stored, await keys().keyFor(stored)),
        plaintext,
      );
      expect(prefs.getString('circle_people_v1_encrypting'), isNull);
    });

    test(
      'a migration interrupted before the swap reruns on the next launch',
      () async {
        final plaintext = peopleJson([person(id: 1, name: 'Maya Chen')]);
        // The crash left a staged copy, but the plaintext is still in place.
        await seed({
          'circle_people_v1': plaintext,
          'circle_people_v1_encrypting': 'enc:v2:x:half:written:copy',
        });

        final provider = await open();

        expect(provider.people.map((p) => p.name), ['Maya Chen']);
        expect(prefs.getString('circle_people_v1'), startsWith('enc:v2:'));
        expect(prefs.getString('circle_people_v1_encrypting'), isNull);
      },
    );

    test(
      'a migration interrupted after the swap only drops the staged copy',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({
          'circle_people_v1': stored,
          'circle_people_v1_encrypting': stored,
        });
        storeKey('circle_device_key', keyA);

        final provider = await open();

        expect(provider.people.map((p) => p.name), ['Maya Chen']);
        expect(prefs.getString('circle_people_v1'), stored);
        expect(prefs.getString('circle_people_v1_encrypting'), isNull);
      },
    );

    test(
      'a migration whose key does not read back keeps the plaintext',
      () async {
        final plaintext = peopleJson([person(id: 1, name: 'Maya Chen')]);
        await seed({'circle_people_v1': plaintext});
        // The key is made, but the secure store then stops answering, so the
        // staged copy cannot be checked against a stored key.
        storage.failWrites = false;
        final keyStore = keys();
        final provider = PeopleProvider(
          prefs: prefs,
          clock: clock,
          keyStore: _ReadsFailAfterWrite(keyStore, storage),
        );
        await provider.init();

        expect(provider.people.map((p) => p.name), ['Maya Chen']);
        expect(prefs.getString('circle_people_v1'), plaintext);
      },
    );

    test(
      'a failed migration keeps the plaintext and retries next launch',
      () async {
        final plaintext = peopleJson([person(id: 1, name: 'Maya Chen')]);
        await seed({'circle_people_v1': plaintext});
        final flaky = _FlakyKeyStore();

        final first = await open(flaky);

        expect(first.isLocked, isFalse);
        expect(first.people.map((p) => p.name), ['Maya Chen']);
        expect(prefs.getString('circle_people_v1'), plaintext);
        expect(prefs.getString('circle_people_v1_encrypting'), isNull);

        flaky.fail = false;
        final second = await open(flaky);

        expect(second.people.map((p) => p.name), ['Maya Chen']);
        final stored = prefs.getString('circle_people_v1')!;
        expect(await CircleCrypto.decrypt(stored, flaky.key), plaintext);
      },
    );
  });

  group('PeopleProvider date logic uses the injected clock', () {
    test('birthdays-this-month uses the injected clock', () async {
      final stored = [
        person(id: 1, name: 'Maya Chen', bMonth: 7, bDay: 4, bYear: 2000),
        person(id: 2, name: 'Sofia Reyes', bMonth: 7, bDay: 5, bYear: 2016),
        person(id: 3, name: 'Diego Morales', bMonth: 4, bDay: 3, bYear: 1995),
      ];
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode(stored.map((p) => p.toJson()).toList()),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      // July has two birthdays (Maya and Sofia).
      expect(provider.overviewStats.birthdaysThisMonth, 2);
      expect(provider.overviewStats.total, 3);
    });

    test('people without a birthday are not counted this month', () async {
      final stored = [
        Person(id: 1, name: 'No Birthday', stage: LifeStage.adult),
        Person(
          id: 2,
          name: 'Day Less',
          stage: LifeStage.adult,
          bMonth: 8,
          bYear: 1990,
        ),
      ];
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode(stored.map((p) => p.toJson()).toList()),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.overviewStats.total, 2);
      expect(provider.overviewStats.birthdaysThisMonth, 0);
    });

    test('birthdays-this-month includes day-less birthdays by month', () async {
      final stored = [
        Person(
          id: 1,
          name: 'Day Less July',
          stage: LifeStage.adult,
          bMonth: 7,
          bYear: 1990,
        ),
        person(id: 2, name: 'Full July', bMonth: 7, bDay: 10),
        person(id: 3, name: 'August', bMonth: 8, bDay: 1),
      ];
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode(stored.map((p) => p.toJson()).toList()),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.overviewStats.birthdaysThisMonth, 2);
    });
  });

  group('PeopleProvider selection', () {
    test(
      'selecting a missing id never falls back or throws on empty list',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final provider = PeopleProvider(prefs: prefs, clock: clock);
        await provider.init();

        expect(provider.selectedPerson, isNull);
        expect(() => provider.selectPersonById(99), returnsNormally);
        expect(provider.selectedPerson, isNull);
      },
    );

    test('selecting a missing id is null when people exist', () async {
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode([
          person(id: 1, name: 'Maya Chen').toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      provider.selectPersonById(999);
      expect(provider.selectedPerson, isNull);
    });
  });

  group('PeopleProvider directory sort', () {
    test('is case-insensitive', () async {
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode([
          person(id: 1, name: 'alice').toJson(),
          person(id: 2, name: 'Bob').toJson(),
          person(id: 3, name: 'charlie').toJson(),
          person(id: 4, name: 'Amy').toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.filteredPeople.map((p) => p.name).toList(), [
        'alice',
        'Amy',
        'Bob',
        'charlie',
      ]);
    });

    test('recent puts the newest-added first and keeps filters', () async {
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode([
          person(id: 1712000000000, name: 'Older').toJson(),
          person(id: 1765000000000, name: 'Newest').toJson(),
          person(id: 1740000000000, name: 'Middle').toJson(),
          Person(
            id: 1750000000000,
            name: 'Kid',
            stage: LifeStage.kids,
          ).toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(provider.sort, PeopleSort.name);
      provider.setSort(PeopleSort.recent);
      expect(provider.sort, PeopleSort.recent);
      expect(provider.filteredPeople.map((p) => p.name).toList(), [
        'Newest',
        'Kid',
        'Middle',
        'Older',
      ]);

      provider.setStageFilter('child');
      expect(provider.filteredPeople.map((p) => p.name).toList(), ['Kid']);

      // A person added after the others sorts to the top.
      provider.setStageFilter('all');
      await provider.savePerson(person(id: 1766000000000, name: 'Just Added'));
      expect(provider.filteredPeople.first.name, 'Just Added');
    });
  });

  group('PeopleProvider restore', () {
    test('replacePeople writes the backup and notifies', () async {
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode([person(id: 1, name: 'Old').toJson()]),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();
      var notified = 0;
      provider.addListener(() => notified++);

      await provider.replacePeople([person(id: 2, name: 'New')]);

      expect(provider.people.map((p) => p.name), ['New']);
      expect(notified, 1);
      final stored = prefs.getString('circle_people_v1')!;
      expect(stored, startsWith('enc:v2:'));
      expect(stored, isNot(contains('New')));
    });

    test('replacing drops a selection that is no longer present', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();
      await provider.savePerson(person(id: 1, name: 'Selected'));
      provider.selectPersonById(1);

      await provider.replacePeople([person(id: 2, name: 'Other')]);

      expect(provider.selectedPerson, isNull);
    });
  });

  group('PeopleProvider MCP changes', () {
    test('add, update and delete are applied together', () async {
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode([
          person(id: 1, name: 'Maya Chen').toJson(),
          person(id: 2, name: 'Ben Lee').toJson(),
        ]),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      final result = await provider.applyMcpChanges(const [
        CircleMcpChange(
          id: 'a',
          op: 'add',
          person: {'name': 'Dana Kim', 'stage': 'teen', 'bMonth': 4, 'bDay': 2},
        ),
        CircleMcpChange(
          id: 'b',
          op: 'update',
          personId: 2,
          changes: {'occupation': 'Principal'},
        ),
        CircleMcpChange(id: 'c', op: 'delete', personId: 1),
      ]);

      expect(result.applied, 3);
      expect(provider.people.map((p) => p.name), ['Ben Lee', 'Dana Kim']);
      expect(provider.people.first.occupation, 'Principal');
      expect(provider.people.last.id, 3);
      expect(prefs.getString('circle_people_v1'), startsWith('enc:v2:'));
    });

    test('missing targets are skipped and stay queued', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      final result = await provider.applyMcpChanges(const [
        CircleMcpChange(
          id: 'missing',
          op: 'update',
          personId: 99,
          changes: {'notes': 'x'},
        ),
        CircleMcpChange(id: 'nameless', op: 'add', person: {'name': ' '}),
        CircleMcpChange(id: 'unknown', op: 'wat'),
      ]);

      expect(result.applied, 0);
      expect(result.skipped, 3);
      expect(provider.people, isEmpty);
    });
  });
}
