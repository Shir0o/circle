import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/models/quick_add.dart';
import 'package:circle/providers/people_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final today = DateTime(2026, 12, 19);

  Person person(int id, String name, {String location = '', String notes = ''}) {
    return Person(
      id: id,
      name: name,
      stage: LifeStage.college,
      location: location,
      notes: notes,
    );
  }

  group('QuickAddLine.parse', () {
    test('reads names, place and note', () {
      final line = QuickAddLine.parse(
        'Mario, Brittney, Kaylee @ Costco Santa Ana - talked about NACT',
      );
      expect(line.names, ['Mario', 'Brittney', 'Kaylee']);
      expect(line.place, 'Costco Santa Ana');
      expect(line.note, 'talked about NACT');
    });

    test('place and note are optional', () {
      final line = QuickAddLine.parse('Ana Colon,  Leo ');
      expect(line.names, ['Ana Colon', 'Leo']);
      expect(line.place, '');
      expect(line.note, '');
    });

    test('a note without a place', () {
      final line = QuickAddLine.parse('Mario - likes sticky rice');
      expect(line.names, ['Mario']);
      expect(line.place, '');
      expect(line.note, 'likes sticky rice');
    });

    test('a hyphen inside a name is not a note', () {
      final line = QuickAddLine.parse('Mary-Jane @ park');
      expect(line.names, ['Mary-Jane']);
      expect(line.place, 'park');
      expect(line.note, '');
    });

    test('the note keeps later dashes and @', () {
      final line = QuickAddLine.parse('Mario - met @ lunch - nice');
      expect(line.names, ['Mario']);
      expect(line.place, '');
      expect(line.note, 'met @ lunch - nice');
    });

    test('reads the city after each name', () {
      final line = QuickAddLine.parse(
        'Mario from Santa Ana, Ana Colon, leo From  tustin @ Costco - hi',
      );
      expect(line.people, [
        (name: 'Mario', city: 'Santa Ana'),
        (name: 'Ana Colon', city: ''),
        (name: 'leo', city: 'tustin'),
      ]);
      expect(line.place, 'Costco');
      expect(line.note, 'hi');
    });

    test('from in the place or the note is not a city', () {
      final line = QuickAddLine.parse(
        'Mario @ lunch from church - a friend from Tustin',
      );
      expect(line.people, [(name: 'Mario', city: '')]);
      expect(line.place, 'lunch from church');
      expect(line.note, 'a friend from Tustin');
    });

    test('from without a city is dropped, and only a whole word counts', () {
      expect(QuickAddLine.parse('Mario from').people, [
        (name: 'Mario', city: ''),
      ]);
      expect(QuickAddLine.parse('Mario from @ Costco').people, [
        (name: 'Mario', city: ''),
      ]);
      expect(QuickAddLine.parse('Ana Fromm').people, [
        (name: 'Ana Fromm', city: ''),
      ]);
    });

    test('empty input has no names', () {
      expect(QuickAddLine.parse('   ').names, isEmpty);
    });

    test('note line is dated and joins what was given', () {
      expect(
        QuickAddLine.parse('A @ Costco - hi').noteLine(today),
        '2026-12-19 · Costco · hi',
      );
      expect(QuickAddLine.parse('A - hi').noteLine(today), '2026-12-19 · hi');
      expect(QuickAddLine.parse('A').noteLine(today), '');
    });
  });

  group('matchQuickAdd', () {
    final people = [
      person(1, 'Brittney Fernandez'),
      person(2, 'Kaylee Fernandez'),
      person(3, 'Ana Colon'),
      person(4, 'Ana Rivera'),
    ];

    test('one match is that person, none is new, several are unsure', () {
      final entries = matchQuickAdd(
        QuickAddLine.parse('brittney, Mario, Ana'),
        people,
      );
      expect(entries[0].person?.id, 1);
      expect(entries[1].isNew, isTrue);
      expect(entries[1].newName, 'Mario');
      expect(entries[2].isUnsure, isTrue);
      expect(entries[2].candidates.map((p) => p.id), [3, 4]);
    });

    test('a full name matches exactly', () {
      final entries = matchQuickAdd(QuickAddLine.parse('ana colon'), people);
      expect(entries.single.person?.id, 3);
    });

    test('names are matched without the city', () {
      final entries = matchQuickAdd(
        QuickAddLine.parse('Brittney from Tustin, Mario from Santa Ana'),
        people,
      );
      expect(entries[0].person?.id, 1);
      expect(entries[0].city, 'Tustin');
      expect(entries[1].newName, 'Mario');
      expect(entries[1].city, 'Santa Ana');
    });

    test('picks settle unsure names', () {
      final line = QuickAddLine.parse('Ana, Kaylee');
      final entries = matchQuickAdd(
        line,
        people,
        picks: {'ana': 4, 'kaylee': null},
      );
      expect(entries[0].person?.id, 4);
      expect(entries[1].isNew, isTrue);
    });
  });

  group('applyQuickAdd', () {
    test('adds new people and notes existing ones', () {
      final people = [
        person(5, 'Brittney Fernandez', notes: 'Cat: Coco'),
        person(9, 'Kaylee Fernandez', location: 'Santa Ana'),
      ];
      final line = QuickAddLine.parse(
        'mario, Brittney, Kaylee @ Costco - talked about NACT',
      );
      final next = applyQuickAdd(
        people,
        matchQuickAdd(line, people),
        line: line,
        today: today,
      );

      expect(next, hasLength(3));
      final mario = next.last;
      expect(mario.id, 10);
      expect(mario.name, 'Mario');
      expect(mario.location, '');
      expect(mario.notes, '2026-12-19 · Costco · talked about NACT');

      expect(next[0].notes, 'Cat: Coco\n2026-12-19 · Costco · talked about NACT');
      expect(next[0].location, '');
      expect(next[1].location, 'Santa Ana');
      expect(next[1].notes, '2026-12-19 · Costco · talked about NACT');
    });

    test('the city is saved as the location, apart from the place', () {
      final people = [
        person(1, 'Ana Colon'),
        person(2, 'Leo Rivera', location: 'Irvine'),
      ];
      final line = QuickAddLine.parse(
        'Mario from Santa Ana, Ana from Tustin, Leo from Orange @ Costco',
      );
      final entries = matchQuickAdd(line, people);
      expect(entries.map((e) => e.addsCity), [false, true, false]);
      expect(entries.map((e) => e.keepsOtherCity), [false, false, true]);

      final next = applyQuickAdd(people, entries, line: line, today: today);
      expect(next.map((p) => p.location), ['Tustin', 'Irvine', 'Santa Ana']);
      expect(
        next.map((p) => p.notes),
        everyElement('2026-12-19 · Costco'),
      );
    });

    test('a city alone fills an empty location and leaves the notes', () {
      final people = [person(1, 'Ana Colon', notes: 'Cat: Coco')];
      final line = QuickAddLine.parse('Ana from Tustin');
      final next = applyQuickAdd(
        people,
        matchQuickAdd(line, people),
        line: line,
        today: today,
      );
      expect(next.single.location, 'Tustin');
      expect(next.single.notes, 'Cat: Coco');
    });

    test('the same city in other letter case is not a different one', () {
      final people = [person(1, 'Ana Colon', location: 'Santa Ana')];
      final entry = matchQuickAdd(
        QuickAddLine.parse('Ana from santa ana'),
        people,
      ).single;
      expect(entry.keepsOtherCity, isFalse);
    });

    test('a person named twice gets the note once', () {
      final people = [person(1, 'Kaylee Fernandez')];
      final line = QuickAddLine.parse('Kaylee, kaylee fernandez - hi');
      final next = applyQuickAdd(
        people,
        matchQuickAdd(line, people),
        line: line,
        today: today,
      );
      expect(next.single.notes, '2026-12-19 · hi');
    });

    test('unsure names are skipped', () {
      final people = [person(1, 'Ana Colon'), person(2, 'Ana Rivera')];
      final line = QuickAddLine.parse('Ana - hi');
      final next = applyQuickAdd(
        people,
        matchQuickAdd(line, people),
        line: line,
        today: today,
      );
      expect(next.map((p) => p.notes), ['', '']);
    });
  });

  test('PeopleProvider.quickAdd saves the line', () async {
    SharedPreferences.setMockInitialValues({
      'circle_people_v1': jsonEncode([
        person(1, 'Brittney Fernandez').toJson(),
      ]),
    });
    final prefs = await SharedPreferences.getInstance();
    final provider = PeopleProvider(
      prefs: prefs,
      clock: Clock(() => today),
    );
    await provider.init();

    final line = QuickAddLine.parse('Mario, Brittney @ Costco - hi');
    await provider.quickAdd(line, matchQuickAdd(line, provider.people));

    expect(provider.people.map((p) => p.name), [
      'Brittney Fernandez',
      'Mario',
    ]);
    expect(provider.people.first.notes, '2026-12-19 · Costco · hi');

    final reopened = PeopleProvider(prefs: prefs, clock: Clock(() => today));
    await reopened.init();
    expect(reopened.people.map((p) => p.name), ['Brittney Fernandez', 'Mario']);
  });
}
