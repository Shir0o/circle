import 'package:flutter_test/flutter_test.dart';
import 'package:circle/models/person.dart';
import 'package:circle/models/life_stage.dart';

void main() {
  group('Person Model Tests', () {
    test('calculate initials correctly', () {
      final person1 = Person(
        id: 1,
        name: 'Maya Chen',
        stage: LifeStage.college,
        bMonth: 3,
        bDay: 12,
      );
      expect(person1.initials, 'MC');

      final person2 = Person(
        id: 2,
        name: 'Jordan',
        stage: LifeStage.working,
        bMonth: 7,
        bDay: 8,
      );
      expect(person2.initials, 'J');

      final person3 = Person(
        id: 3,
        name: 'Sofia De La Cruz',
        stage: LifeStage.kids,
        bMonth: 1,
        bDay: 1,
      );
      expect(person3.initials, 'SD');
    });

    test('calculate age based on reference date', () {
      final refDate = DateTime(2026, 7, 4);
      final person = Person(
        id: 1,
        name: 'Maya Chen',
        stage: LifeStage.college,
        bMonth: 3,
        bDay: 12,
        bYear: 2004,
      );

      expect(person.getAge(referenceDate: refDate), 22);

      final person2 = Person(
        id: 2,
        name: 'Jordan Ellis',
        stage: LifeStage.working,
        bMonth: 8,
        bDay: 10,
        bYear: 2000,
      );
      // Birthday hasn't happened yet in 2026-07-04
      expect(person2.getAge(referenceDate: refDate), 25);
    });

    test('age-only birth year advances with calendar year', () {
      final person = Person(id: 1, name: 'Sofia', stage: LifeStage.kids, bYear: 2021);
      expect(person.getAge(referenceDate: DateTime(2026, 7, 4)), 5);
      expect(person.getAge(referenceDate: DateTime(2030, 1, 1)), 9);
    });

    test('flags an estimated age only for age-only people', () {
      final guess = Person(
        id: 1,
        name: 'Sofia',
        stage: LifeStage.kids,
        bYear: 2021,
        ageEstimated: true,
      );
      expect(guess.isAgeEstimate, isTrue);
      expect(
        guess.subLine(referenceDate: DateTime(2026, 7, 4)),
        'Age ~5 (est.)',
      );
      // A birthday pins the age down, so the flag no longer applies.
      final withBirthday = guess.copyWith(bMonth: 3);
      expect(withBirthday.isAgeEstimate, isFalse);
      expect(
        Person(id: 2, name: 'Ana', stage: LifeStage.kids, bYear: 2021)
            .isAgeEstimate,
        isFalse,
      );
    });

    test('round-trips ageEstimated and defaults it to false', () {
      final guess = Person(
        id: 1,
        name: 'Sofia',
        stage: LifeStage.kids,
        bYear: 2021,
        ageEstimated: true,
      );
      expect(Person.fromJson(guess.toJson()).ageEstimated, isTrue);
      expect(
        Person.fromJson({'id': 3, 'name': 'Old', 'stage': 'child'}).ageEstimated,
        isFalse,
      );
    });

    test('subLine formatting per life stage', () {
      final refDate = DateTime(2026, 7, 4);
      final collegePerson = Person(
        id: 1,
        name: 'Maya',
        stage: LifeStage.college,
        bMonth: 3,
        bDay: 12,
        year: 'Junior',
        major: 'Psychology',
        school: 'UCLA',
      );
      expect(
        collegePerson.subLine(referenceDate: refDate),
        'Junior · Psychology · UCLA',
      );

      final workingPerson = Person(
        id: 2,
        name: 'Noah',
        stage: LifeStage.working,
        bMonth: 9,
        bDay: 14,
        occupation: 'Software Engineer',
      );
      expect(
        workingPerson.subLine(referenceDate: refDate),
        'Software Engineer',
      );

      final childPerson = Person(
        id: 3,
        name: 'Sofia',
        stage: LifeStage.kids,
        bMonth: 7,
        bDay: 19,
        bYear: 2016,
        grade: '4th grade',
      );
      expect(childPerson.subLine(referenceDate: refDate), 'Age 9 · 4th grade');
    });

    test('toJson and fromJson roundtrip', () {
      final person = Person(
        id: 42,
        name: 'Test Member',
        stage: LifeStage.teens,
        bMonth: 11,
        bDay: 2,
        bYear: 2010,
        grade: '10th grade',
        school: 'Lincoln HS',
        location: 'Portland',
        interests: ['Basketball', 'Gaming'],
        dietary: ['Vegetarian'],
        howKnow: 'Neighbor',
        notes: 'Test note',
      );

      final json = person.toJson();
      final restored = Person.fromJson(json);

      expect(restored.id, person.id);
      expect(restored.name, person.name);
      expect(restored.stage, person.stage);
      expect(restored.bMonth, person.bMonth);
      expect(restored.bDay, person.bDay);
      expect(restored.bYear, person.bYear);
      expect(restored.grade, person.grade);
      expect(restored.interests, person.interests);
      expect(restored.dietary, person.dietary);
      expect(restored.notes, person.notes);
    });
  });

  group('LifeStage', () {
    test('serialises to existing storage strings', () {
      expect(LifeStage.kids.serialized, 'child');
      expect(LifeStage.teens.serialized, 'teen');
      expect(LifeStage.college.serialized, 'college');
      expect(LifeStage.working.serialized, 'working');
    });

    test('exposes the display labels', () {
      expect(LifeStage.kids.label, 'Kids');
      expect(LifeStage.teens.label, 'Teens');
      expect(LifeStage.college.label, 'College');
      expect(LifeStage.working.label, 'Working');
    });

    test('fromStorage resolves each known storage string', () {
      expect(LifeStage.fromStorage('child'), LifeStage.kids);
      expect(LifeStage.fromStorage('teen'), LifeStage.teens);
      expect(LifeStage.fromStorage('college'), LifeStage.college);
      expect(LifeStage.fromStorage('working'), LifeStage.working);
    });

    test('fromStorage falls back to College for unknown values', () {
      expect(LifeStage.fromStorage('alien'), LifeStage.college);
      expect(LifeStage.fromStorage(''), LifeStage.college);
      expect(LifeStage.fromStorage(null), LifeStage.college);
    });

    test(
      'round-trips through toJson and fromJson keeping the same stage string',
      () {
        final person = Person(
          id: 1,
          name: 'Test',
          stage: LifeStage.kids,
          bMonth: 1,
          bDay: 1,
        );
        final json = person.toJson();
        expect(json['stage'], 'child');
        final restored = Person.fromJson(json);
        expect(restored.stage, LifeStage.kids);
      },
    );

    test('fromJson falls back to College for unknown stored stage', () {
      final restored = Person.fromJson({
        'id': 1,
        'name': 'Test',
        'stage': 'alien',
        'bMonth': 1,
        'bDay': 1,
      });
      expect(restored.stage, LifeStage.college);
    });
  });

  group('Person without a birthday', () {
    final refDate = DateTime(2026, 7, 4);
    final noBirthday = Person(
      id: 1,
      name: 'No Birthday',
      stage: LifeStage.working,
    );

    test('reports no birthday and produces no dates', () {
      expect(noBirthday.hasBirthday, isFalse);
      expect(noBirthday.birthdayLabel, isNull);
      expect(noBirthday.getAge(referenceDate: refDate), isNull);
    });

    test('round-trips null birthday fields through JSON', () {
      final restored = Person.fromJson(noBirthday.toJson());
      expect(restored.hasBirthday, isFalse);
      expect(restored.bMonth, isNull);
      expect(restored.bDay, isNull);
      expect(restored.bYear, isNull);
    });

    test('fromJson treats missing birthday fields as null', () {
      final restored = Person.fromJson({
        'id': 1,
        'name': 'Test',
        'stage': 'working',
      });
      expect(restored.hasBirthday, isFalse);
    });
  });

  group('Person with a day-less birthday', () {
    final refDate = DateTime(2026, 7, 4);
    final dayLess = Person(
      id: 1,
      name: 'Day Less',
      stage: LifeStage.working,
      bMonth: 8,
      bYear: 1990,
    );

    test('has a birthday', () {
      expect(dayLess.hasBirthday, isTrue);
    });

    test('derives age from the month when the day is unknown', () {
      // Born Aug 1990, reference Jul 2026: turns 36 next month -> currently 35.
      expect(dayLess.getAge(referenceDate: refDate), 35);
      // Born in a month already passed this year -> full age.
      final passed = Person(
        id: 2,
        name: 'Passed',
        stage: LifeStage.working,
        bMonth: 4,
        bYear: 1990,
      );
      expect(passed.getAge(referenceDate: refDate), 36);
    });

    test('round-trips a day-less birthday through JSON', () {
      final restored = Person.fromJson(dayLess.toJson());
      expect(restored.bMonth, 8);
      expect(restored.bYear, 1990);
      expect(restored.bDay, isNull);
    });

    test('formats a day-less birthday as month and year', () {
      expect(dayLess.birthdayLabel, 'Aug 1990');
    });

    test('formats a full birthday, with the year only when known', () {
      final full = Person(
        id: 3,
        name: 'Full',
        stage: LifeStage.working,
        bMonth: 5,
        bDay: 20,
        bYear: 2003,
      );
      expect(full.birthdayLabel, 'May 20, 2003');

      final noYear = Person(
        id: 4,
        name: 'No Year',
        stage: LifeStage.working,
        bMonth: 5,
        bDay: 20,
      );
      expect(noYear.birthdayLabel, 'May 20');
    });
  });
}
