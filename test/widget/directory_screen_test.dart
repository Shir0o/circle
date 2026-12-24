import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/main.dart';
import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/theme/design_tokens.dart';

import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 7, 4));

  Person person({
    required int id,
    required String name,
    LifeStage stage = LifeStage.college,
    int bMonth = 1,
    int bDay = 1,
  }) {
    return Person(id: id, name: name, stage: stage, bMonth: bMonth, bDay: bDay);
  }

  Future<void> pumpCircle(
    WidgetTester tester, {
    List<Person> people = const [],
  }) async {
    SharedPreferences.setMockInitialValues(
      people.isEmpty
          ? {}
          : {
              'circle_people_v1': jsonEncode(
                people.map((p) => p.toJson()).toList(),
              ),
            },
    );
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();
    await settleFonts(tester);
  }

  testWidgets('fresh install shows the first-run empty state', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();
    await settleFonts(tester);

    expect(find.byKey(const Key('circle-tab-bar')), findsOneWidget);
    expect(find.text('Your circle is empty'), findsOneWidget);
    expect(find.text('Add your first person to get started'), findsOneWidget);
    expect(find.text('No people found'), findsNothing);
    expect(prefs.getString('circle_people_v1'), isNull);
  });

  testWidgets('header shows the title and a shown-of-total count line', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college),
        person(id: 2, name: 'Sofia Reyes', stage: LifeStage.kids),
      ],
    );

    expect(find.text('Circle'), findsOneWidget);
    expect(find.text('2 of 2 people'), findsOneWidget);
  });

  testWidgets('count line updates with search and stage filter', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college),
        person(id: 2, name: 'Sofia Reyes', stage: LifeStage.kids),
      ],
    );

    expect(find.text('2 of 2 people'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Sofia');
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 people'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('2 of 2 people'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chip-child')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 2 people'), findsOneWidget);
  });

  testWidgets('Recent sort lists the newest-added person first', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1712000000000, name: 'Abby Older'),
        person(id: 1765000000000, name: 'Zed Newest'),
        person(id: 1740000000000, name: 'Mo Middle'),
      ],
    );

    double top(String name) => tester.getTopLeft(find.text(name)).dy;

    // A–Z by default.
    expect(top('Abby Older'), lessThan(top('Mo Middle')));
    expect(top('Mo Middle'), lessThan(top('Zed Newest')));

    await tester.tap(find.byKey(const Key('sort-recent')));
    await tester.pumpAndSettle();

    expect(top('Zed Newest'), lessThan(top('Mo Middle')));
    expect(top('Mo Middle'), lessThan(top('Abby Older')));
    expect(find.text('3 of 3 people'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sort-name')));
    await tester.pumpAndSettle();
    expect(top('Abby Older'), lessThan(top('Zed Newest')));
  });

  testWidgets('a card with no location or birthday has no blank meta line', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [Person(id: 1, name: 'Ben Okafor', stage: LifeStage.teens)],
    );

    final card = find.ancestor(
      of: find.text('Ben Okafor'),
      matching: find.byType(InkWell),
    );
    final texts = tester
        .widgetList<Text>(
          find.descendant(of: card, matching: find.byType(Text)),
        )
        .map((t) => t.data);
    expect(texts, isNot(contains('')));
  });

  testWidgets('the sort toggle names its options for assistive tech', (
    WidgetTester tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpCircle(tester, people: [person(id: 1, name: 'Maya Chen')]);

    expect(find.bySemanticsLabel('Sort by name'), findsOneWidget);
    expect(find.bySemanticsLabel('Sort by recently added'), findsOneWidget);
    expect(find.byKey(const Key('next-birthday-hint')), findsNothing);
    semantics.dispose();
  });

  testWidgets('chips use high-contrast counts and a dot only when inactive', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college),
        person(id: 2, name: 'Sofia Reyes', stage: LifeStage.kids),
      ],
    );

    final light = DesignTokens.light;

    // All is active by default: no dot, and its count is fully opaque.
    expect(find.byKey(const Key('chip-dot-all')), findsNothing);
    expect(find.text('2'), findsOneWidget);
    final allCountFinder = find.byKey(const Key('chip-count-all'));
    expect(
      find.ancestor(of: allCountFinder, matching: find.byType(Opacity)),
      findsNothing,
    );
    final allCount = tester.widget<Text>(allCountFinder);
    final allLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('chip-all')),
        matching: find.text('All'),
      ),
    );
    expect(allCount.style!.color, Colors.white);
    expect(allLabel.style!.color, Colors.white);
    expect(allCount.style!.fontWeight, FontWeight.w700);
    expect(allLabel.style!.fontWeight, FontWeight.w800);

    // Kids is inactive: its dot is shown, its count uses the muted token
    // rather than Opacity dimming, and it differs from the label colour.
    expect(find.byKey(const Key('chip-dot-child')), findsOneWidget);
    final kidsCountFinder = find.byKey(const Key('chip-count-child'));
    expect(
      find.ancestor(of: kidsCountFinder, matching: find.byType(Opacity)),
      findsNothing,
    );
    final kidsCount = tester.widget<Text>(kidsCountFinder);
    final kidsLabel = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const Key('chip-child')),
        matching: find.text('Kids'),
      ),
    );
    expect(kidsCount.style!.color, light.muted);
    expect(kidsLabel.style!.color, light.chipText);
    expect(kidsCount.style!.color, isNot(kidsLabel.style!.color));
    expect(kidsCount.style!.fontWeight, FontWeight.w700);

    // Activating Kids hides its dot, reveals All's dot, and keeps the active
    // count fully opaque in the active foreground colour.
    await tester.tap(find.byKey(const Key('chip-child')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chip-dot-child')), findsNothing);
    expect(find.byKey(const Key('chip-dot-all')), findsOneWidget);
    final activeKidsCountFinder = find.byKey(const Key('chip-count-child'));
    expect(
      find.ancestor(of: activeKidsCountFinder, matching: find.byType(Opacity)),
      findsNothing,
    );
    final activeKidsCount = tester.widget<Text>(activeKidsCountFinder);
    expect(
      activeKidsCount.style!.color,
      LifeStage.kids.chipText(Brightness.light),
    );
    expect(activeKidsCount.style!.fontWeight, FontWeight.w700);
  });

  testWidgets('a search with no matches shows the no-match empty state', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [person(id: 1, name: 'Maya Chen', stage: LifeStage.college)],
    );

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No one matches that yet.'), findsOneWidget);
    expect(find.text('Your circle is empty'), findsNothing);
    expect(find.text('Maya Chen'), findsNothing);
  });

  testWidgets('renders stored fixtures and allows search', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college, bMonth: 3),
        person(id: 2, name: 'Diego Morales', stage: LifeStage.adult, bMonth: 4),
      ],
    );

    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('Diego Morales'), findsOneWidget);

    final searchField = find.byType(TextField);
    expect(searchField, findsOneWidget);
    await tester.enterText(searchField, 'Maya');
    await tester.pumpAndSettle();

    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('Diego Morales'), findsNothing);

    await tester.enterText(searchField, '');
    await tester.pumpAndSettle();
    expect(find.text('Diego Morales'), findsOneWidget);
  });

  testWidgets('filter chips switch stage views correctly with fixtures', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college, bMonth: 3),
        person(id: 2, name: 'Sofia Reyes', stage: LifeStage.kids, bMonth: 7),
      ],
    );

    await tester.tap(find.byKey(const Key('chip-child')));
    await tester.pumpAndSettle();

    expect(find.text('Sofia Reyes'), findsOneWidget);
    expect(find.text('Maya Chen'), findsNothing);
  });

  testWidgets('directory rows show each birthday with its year', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        Person(
          id: 1,
          name: 'Full Date',
          stage: LifeStage.college,
          bMonth: 5,
          bDay: 20,
          bYear: 2003,
        ),
        Person(
          id: 2,
          name: 'Day Less',
          stage: LifeStage.adult,
          bMonth: 8,
          bYear: 1990,
        ),
      ],
    );

    expect(find.text('May 20, 2003'), findsOneWidget);
    expect(find.text('Aug 1990'), findsOneWidget);
  });

  testWidgets('clear-search button clears the field and restores all people', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college),
        person(id: 2, name: 'Diego Morales', stage: LifeStage.adult),
      ],
    );

    final searchField = find.byKey(const Key('directory-search-field'));
    await tester.enterText(searchField, 'Maya');
    await tester.pumpAndSettle();

    expect(find.text('Diego Morales'), findsNothing);
    expect(find.byKey(const Key('directory-clear-search')), findsOneWidget);

    await tester.tap(find.byKey(const Key('directory-clear-search')));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(searchField).controller!.text, isEmpty);
    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('Diego Morales'), findsOneWidget);
    expect(find.byKey(const Key('directory-clear-search')), findsNothing);
  });

  testWidgets('clear filters resets both the search query and stage filter', (
    WidgetTester tester,
  ) async {
    await pumpCircle(
      tester,
      people: [
        person(id: 1, name: 'Maya Chen', stage: LifeStage.college),
        person(id: 2, name: 'Sofia Reyes', stage: LifeStage.kids),
      ],
    );

    final searchField = find.byKey(const Key('directory-search-field'));
    await tester.tap(find.byKey(const Key('chip-child')));
    await tester.pumpAndSettle();
    await tester.enterText(searchField, 'zzz');
    await tester.pumpAndSettle();

    expect(find.text('No one matches that yet.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('directory-clear-filters')));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(searchField).controller!.text, isEmpty);
    expect(find.text('Maya Chen'), findsOneWidget);
    expect(find.text('Sofia Reyes'), findsOneWidget);
    expect(find.text('2 of 2 people'), findsOneWidget);
    // The All chip is active again, so its dot is hidden.
    expect(find.byKey(const Key('chip-dot-all')), findsNothing);
  });
}
