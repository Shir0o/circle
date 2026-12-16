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
  Future<List<int>> existingKey() async => _key();

  @override
  Future<List<int>> keyForWriting() async => _key();

  List<int> _key() {
    if (fail) {
      throw const CircleKeyUnavailable(CircleKeyProblem.unreadable);
    }
    return key;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 7, 4));

  Person person({
    required int id,
    required String name,
    LifeStage stage = LifeStage.working,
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
      expect(prefs.getString('circle_people_v1_backup'), corrupt);
      // Original key is never overwritten on read.
      expect(prefs.getString('circle_people_v1'), corrupt);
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
      expect(stored, startsWith('enc:v1:'));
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
      expect(stored!, startsWith('enc:v1:'));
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
      final provider = PeopleProvider(prefs: prefs, clock: clock);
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

    Future<String> encryptedCircle(List<int> key) => CircleCrypto.encrypt(
      peopleJson([person(id: 1, name: 'Maya Chen')]),
      key,
    );

    Future<void> seed(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      prefs = await SharedPreferences.getInstance();
      storage = FakeSecureStorage();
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
    }

    test(
      'the wrong key locks the circle; a save does not overwrite it',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({'circle_people_v1': stored});
        storage.values[SecureCircleKeyStore.legacyEntryName] = base64Url.encode(
          keyB,
        );

        final provider = await open();

        expect(provider.storageProblem, CircleStorageProblem.cannotDecrypt);
        expect(provider.people, isEmpty);
        await expectSaveRefused(provider);
        expect(prefs.getString('circle_people_v1'), stored);
        expect(prefs.getString('circle_people_v1_backup'), isNull);
      },
    );

    test('corrupt encrypted data locks the circle and is kept as is', () async {
      const corrupt = 'enc:v1:not:valid:payload';
      await seed({'circle_people_v1': corrupt});
      storage.values[SecureCircleKeyStore.legacyEntryName] = base64Url.encode(
        keyA,
      );

      final provider = await open();

      expect(provider.isLocked, isTrue);
      await expectSaveRefused(provider);
      expect(prefs.getString('circle_people_v1'), corrupt);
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
        storage.values[SecureCircleKeyStore.legacyEntryName] = base64Url.encode(
          keyA,
        );
        storage.failReads = true;

        final provider = await open();

        expect(provider.storageProblem, CircleStorageProblem.keyUnreadable);
        await expectSaveRefused(provider);
        expect(storage.writes, isEmpty);
        expect(prefs.getString('circle_device_key_fallback'), isNull);
        expect(prefs.getString('circle_people_v1'), stored);

        storage.failReads = false;
        await provider.retryUnlock();

        expect(provider.isLocked, isFalse);
        expect(provider.people.map((p) => p.name), ['Maya Chen']);
      },
    );

    test(
      'Start fresh sets the locked circle aside and saves with a new key',
      () async {
        final stored = await encryptedCircle(keyA);
        await seed({'circle_people_v1': stored});
        final provider = await open();
        expect(provider.isLocked, isTrue);

        await provider.startFresh();
        await provider.savePerson(person(id: 2, name: 'Diego Morales'));

        final aside = prefs.getKeys().where(
          (k) => k.startsWith('circle_people_v1_locked_'),
        );
        expect(aside, hasLength(1));
        expect(prefs.getString(aside.single), stored);
        expect(provider.people.map((p) => p.name), ['Diego Morales']);
        final reopened = await open();
        expect(reopened.people.map((p) => p.name), ['Diego Morales']);
      },
    );

    test('Start fresh can restore people from a backup', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      final provider = await open();

      await provider.startFresh(restore: [person(id: 5, name: 'Sofia Reyes')]);

      expect((await open()).people.map((p) => p.name), ['Sofia Reyes']);
    });

    test('clearAll also removes circles set aside by Start fresh', () async {
      await seed({'circle_people_v1': await encryptedCircle(keyA)});
      final provider = await open();
      await provider.startFresh();

      await provider.clearAll();

      expect(
        prefs.getKeys().where((k) => k.startsWith('circle_people_v1_locked_')),
        isEmpty,
      );
    });

    test('migration swaps in a verified encrypted copy', () async {
      final plaintext = peopleJson([person(id: 1, name: 'Maya Chen')]);
      await seed({'circle_people_v1': plaintext});

      final provider = await open();

      expect(provider.people.map((p) => p.name), ['Maya Chen']);
      final stored = prefs.getString('circle_people_v1')!;
      expect(stored, startsWith('enc:v1:'));
      expect(
        await CircleCrypto.decrypt(stored, await keys().existingKey()),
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
          'circle_people_v1_encrypting': 'enc:v1:half:written:copy',
        });

        final provider = await open();

        expect(provider.people.map((p) => p.name), ['Maya Chen']);
        expect(prefs.getString('circle_people_v1'), startsWith('enc:v1:'));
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
        storage.values[SecureCircleKeyStore.legacyEntryName] = base64Url.encode(
          keyA,
        );

        final provider = await open();

        expect(provider.people.map((p) => p.name), ['Maya Chen']);
        expect(prefs.getString('circle_people_v1'), stored);
        expect(prefs.getString('circle_people_v1_encrypting'), isNull);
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
        Person(id: 1, name: 'No Birthday', stage: LifeStage.working),
        Person(
          id: 2,
          name: 'Day Less',
          stage: LifeStage.working,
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
          stage: LifeStage.working,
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
      expect(stored, startsWith('enc:v1:'));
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
      expect(prefs.getString('circle_people_v1'), startsWith('enc:v1:'));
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
