import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/providers/people_provider.dart';
import 'package:circle/services/circle_mcp.dart';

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

    test('first save writes to storage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      expect(prefs.getString('circle_people_v1'), isNull);
      await provider.savePerson(person(id: 7, name: 'New Member'));

      expect(prefs.getString('circle_people_v1'), isNotNull);
    });
  });

  group('PeopleProvider date logic uses the injected clock', () {
    test('next birthday banner, ordering and birthdays-this-month', () async {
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

      // Jul 4 2026: Maya's birthday is today, she turns 26.
      expect(provider.nextBirthdayBannerText, 'Maya turns 26 today! 🎉');
      // Ordering: Maya (0), Sofia (1), Diego (later).
      expect(provider.upcomingBirthdays.map((e) => e.key.name).toList(), [
        'Maya Chen',
        'Sofia Reyes',
        'Diego Morales',
      ]);
      // July has two birthdays (Maya and Sofia).
      expect(provider.overviewStats.birthdaysThisMonth, 2);
      expect(provider.overviewStats.total, 3);
    });

    test('day-less birthdays list at the start of their month but are excluded '
        'from the banner', () async {
      final stored = [
        Person(
          id: 1,
          name: 'Late August',
          stage: LifeStage.working,
          bMonth: 8,
          bDay: 20,
          bYear: 2000,
        ),
        Person(
          id: 2,
          name: 'Day Less',
          stage: LifeStage.working,
          bMonth: 8,
          bYear: 1990,
        ),
        Person(
          id: 3,
          name: 'Mid July',
          stage: LifeStage.working,
          bMonth: 7,
          bDay: 20,
          bYear: 2001,
        ),
      ];
      SharedPreferences.setMockInitialValues({
        'circle_people_v1': jsonEncode(stored.map((p) => p.toJson()).toList()),
      });
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      // The nearest day-bearing birthday drives the banner, ignoring the
      // day-less August entry even though July 20 is closer than August 20.
      expect(provider.nextBirthdayBannerText, 'Mid turns 25 in 16 days');
      expect(provider.upcomingBirthdays.map((e) => e.key.name).toList(), [
        'Mid July',
        'Day Less',
        'Late August',
      ]);
      final dayLess = provider.upcomingBirthdays.firstWhere(
        (e) => e.key.name == 'Day Less',
      );
      expect(dayLess.value, isNull);
    });

    test(
      'people without a birthday are excluded from the list and the banner',
      () async {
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
          'circle_people_v1': jsonEncode(
            stored.map((p) => p.toJson()).toList(),
          ),
        });
        final prefs = await SharedPreferences.getInstance();
        final provider = PeopleProvider(prefs: prefs, clock: clock);
        await provider.init();

        expect(provider.upcomingBirthdays.map((e) => e.key.name).toList(), [
          'Day Less',
        ]);
        expect(provider.nextBirthdayBannerText, 'No birthdays yet');
        expect(provider.overviewStats.total, 2);
        expect(provider.overviewStats.birthdaysThisMonth, 0);
      },
    );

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
      expect(jsonDecode(prefs.getString('circle_people_v1')!), hasLength(1));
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
        CircleMcpChange(id: 'b', op: 'update', personId: 2, changes: {'occupation': 'Principal'}),
        CircleMcpChange(id: 'c', op: 'delete', personId: 1),
      ]);

      expect(result.applied, 3);
      expect(provider.people.map((p) => p.name), ['Ben Lee', 'Dana Kim']);
      expect(provider.people.first.occupation, 'Principal');
      expect(provider.people.last.id, 3);
      expect(jsonDecode(prefs.getString('circle_people_v1')!), hasLength(2));
    });

    test('missing targets are skipped and stay queued', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();

      final result = await provider.applyMcpChanges(const [
        CircleMcpChange(id: 'missing', op: 'update', personId: 99, changes: {'notes': 'x'}),
        CircleMcpChange(id: 'nameless', op: 'add', person: {'name': ' '}),
        CircleMcpChange(id: 'unknown', op: 'wat'),
      ]);

      expect(result.applied, 0);
      expect(result.skipped, 3);
      expect(provider.people, isEmpty);
    });
  });
}
