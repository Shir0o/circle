import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/main.dart';
import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/screens/form_screen.dart';
import 'package:circle/theme/design_tokens.dart';

import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 12, 19));

  Future<void> pumpCircle(WidgetTester tester, List<Person> people) async {
    SharedPreferences.setMockInitialValues({
      'circle_people_v1': jsonEncode(people.map((p) => p.toJson()).toList()),
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();
    await settleFonts(tester);
  }

  Future<void> openQuickAdd(WidgetTester tester) async {
    await tester.longPress(find.byKey(const Key('tab-add')));
    await tester.pumpAndSettle();
  }

  testWidgets('long-press Add opens quick add and saves a line', (
    tester,
  ) async {
    await pumpCircle(tester, [
      Person(id: 1, name: 'Brittney Fernandez', stage: LifeStage.college),
    ]);
    await openQuickAdd(tester);

    expect(find.byKey(const Key('quick-add-field')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('quick-add-field')),
      'Mario, Brittney @ Costco - talked about NACT',
    );
    await tester.pumpAndSettle();

    expect(find.text('Match'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    expect(
      find.text('Each gets: 2026-12-19 · Costco · talked about NACT'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('quick-add-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('quick-add-field')), findsNothing);
    final stored = await storedPeople(tester);
    expect(stored.map((p) => p.name), ['Brittney Fernandez', 'Mario']);
    expect(stored.first.notes, '2026-12-19 · Costco · talked about NACT');
    expect(stored.last.location, '');
  });

  testWidgets('shows each city before saving it as the location', (
    tester,
  ) async {
    await pumpCircle(tester, [
      Person(id: 1, name: 'Ana Colon', stage: LifeStage.college),
      Person(
        id: 2,
        name: 'Leo Rivera',
        stage: LifeStage.college,
        location: 'Irvine',
      ),
    ]);
    await openQuickAdd(tester);

    await tester.enterText(
      find.byKey(const Key('quick-add-field')),
      'Mario from Santa Ana, Ana from Tustin, Leo from Orange',
    );
    await tester.pumpAndSettle();

    expect(find.text('Santa Ana · Not in your circle yet'), findsOneWidget);
    expect(find.text('In your circle · adds Tustin'), findsOneWidget);
    expect(
      find.text('Keeps Irvine, not Orange · change it in their profile'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.byKey(const Key('quick-add-save')));
    await tester.tap(find.byKey(const Key('quick-add-save')));
    await tester.pumpAndSettle();

    final stored = await storedPeople(tester);
    expect(stored.map((p) => p.location), ['Tustin', 'Irvine', 'Santa Ana']);
    expect(stored.map((p) => p.notes), ['', '', '']);
  });

  testWidgets('a city alone can be saved for someone who has none', (
    tester,
  ) async {
    await pumpCircle(tester, [
      Person(id: 1, name: 'Ana Colon', stage: LifeStage.college),
    ]);
    await openQuickAdd(tester);

    await tester.enterText(
      find.byKey(const Key('quick-add-field')),
      'Ana from Tustin',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-save')));
    await tester.pumpAndSettle();

    final stored = await storedPeople(tester);
    expect(stored.single.location, 'Tustin');
  });

  testWidgets('a name several people share must be picked first', (
    tester,
  ) async {
    await pumpCircle(tester, [
      Person(id: 1, name: 'Ana Colon', stage: LifeStage.college),
      Person(id: 2, name: 'Ana Rivera', stage: LifeStage.college),
    ]);
    await openQuickAdd(tester);

    await tester.enterText(
      find.byKey(const Key('quick-add-field')),
      'Ana - hi',
    );
    await tester.pumpAndSettle();

    final save = tester.widget<FilledButton>(
      find.byKey(const Key('quick-add-save')),
    );
    expect(save.onPressed, isNull);

    await tester.tap(find.byKey(const Key('quick-add-row-ana')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-add-pick-2')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('quick-add-save')));
    await tester.pumpAndSettle();

    final stored = await storedPeople(tester);
    expect(stored.map((p) => p.notes), ['', '2026-12-19 · hi']);
  });

  testWidgets('the full form is one tap away', (tester) async {
    await pumpCircle(tester, const []);
    await openQuickAdd(tester);

    await tester.tap(find.byKey(const Key('quick-add-full-form')));
    await tester.pumpAndSettle();

    expect(find.byType(FormScreen), findsOneWidget);
  });

  testWidgets('save button uses dark foreground on accent in dark mode', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await pumpCircle(tester, const []);
    await openQuickAdd(tester);
    await tester.enterText(
      find.byKey(const Key('quick-add-field')),
      'Alex from Austin',
    );
    await tester.pumpAndSettle();

    final save = tester.widget<FilledButton>(
      find.byKey(const Key('quick-add-save')),
    );
    expect(
      save.style!.foregroundColor!.resolve(<WidgetState>{}),
      DesignTokens.dark.bg,
    );
  });
}
