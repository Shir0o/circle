import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/main.dart';
import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/screens/directory_screen.dart';
import 'package:circle/screens/form_screen.dart';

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

  Future<SharedPreferences> prefsWith(List<Person> people) async {
    SharedPreferences.setMockInitialValues({
      'circle_people_v1': jsonEncode(people.map((p) => p.toJson()).toList()),
    });
    return SharedPreferences.getInstance();
  }

  const accent = Color(0xFFFF6B4A);

  const accentBg = Color(0xFFFFEEE8);

  BoxDecoration tabDecoration(WidgetTester tester, String id) {
    final container = tester.widget<AnimatedContainer>(
      find.byKey(Key('tab-bg-$id')),
    );
    return container.decoration! as BoxDecoration;
  }

  testWidgets(
    'floating tab bar labels only the active tab and offers a round Add',
    (WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('circle-tab-bar')), findsOneWidget);
      for (final id in ['directory', 'birthdays', 'overview', 'add']) {
        expect(find.byKey(Key('tab-$id')), findsOneWidget);
      }

      // Only the active tab (Directory) shows its label, on a tinted pill.
      final bar = find.byKey(const Key('circle-tab-bar'));
      Finder label(String text) =>
          find.descendant(of: bar, matching: find.text(text));
      expect(label('Directory'), findsOneWidget);
      expect(label('Birthdays'), findsNothing);
      expect(label('Overview'), findsNothing);
      expect(tabDecoration(tester, 'directory').color, accentBg);
      expect(tabDecoration(tester, 'birthdays').color, Colors.transparent);
      expect(tabDecoration(tester, 'overview').color, Colors.transparent);

      // Every tab keeps its name for assistive tech, icon-only or not.
      for (final name in ['Directory', 'Birthdays', 'Overview', 'Add']) {
        expect(find.bySemanticsLabel(name), findsOneWidget);
      }

      // The tab bar's Add is the only add button: the Directory header has
      // none of its own.
      expect(find.bySemanticsLabel('Add person'), findsNothing);

      // Add is a round accent button.
      final add = tester.widget<Container>(
        find.descendant(
          of: find.byKey(const Key('tab-add')),
          matching: find.byType(Container),
        ),
      );
      final addDecoration = add.decoration! as BoxDecoration;
      expect(addDecoration.color, accent);
      expect(addDecoration.shape, BoxShape.circle);
    },
  );

  testWidgets('tapping a tab switches the screen', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tab-birthdays')));
    await tester.pumpAndSettle();

    expect(tabDecoration(tester, 'birthdays').color, accentBg);
    expect(tabDecoration(tester, 'directory').color, Colors.transparent);
    final bar = find.byKey(const Key('circle-tab-bar'));
    expect(
      find.descendant(of: bar, matching: find.text('Birthdays')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: bar, matching: find.text('Directory')),
      findsNothing,
    );
    expect(find.text('Next up in your circle'), findsOneWidget);
  });

  testWidgets('tapping Add opens the form and does not change the tab', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();

    // Move to a non-default tab first.
    await tester.tap(find.byKey(const Key('tab-overview')));
    await tester.pumpAndSettle();
    expect(tabDecoration(tester, 'overview').color, accentBg);

    await tester.tap(find.byKey(const Key('tab-add')));
    await tester.pumpAndSettle();

    expect(find.byType(FormScreen), findsOneWidget);
    expect(find.text('Add person'), findsOneWidget);

    // Closing the form returns to Overview: the tab selection did not change.
    await tester.tap(find.byKey(const Key('form-cancel')));
    await tester.pumpAndSettle();
    expect(tabDecoration(tester, 'overview').color, accentBg);
    expect(find.text('A quick look at everyone'), findsOneWidget);
  });

  testWidgets('tab bar is hidden on Profile and on the form', (
    WidgetTester tester,
  ) async {
    final people = [
      person(id: 1, name: 'Maya Chen', stage: LifeStage.college, bMonth: 3),
    ];
    final prefs = await prefsWith(people);

    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();

    // On a tab screen the bar is visible.
    expect(find.byKey(const Key('circle-tab-bar')), findsOneWidget);

    // Open a Profile.
    await tester.tap(find.text('Maya Chen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('circle-tab-bar')), findsNothing);

    // Go back and open the Add form.
    await tester.tap(find.byKey(const Key('profile-back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('tab-add')));
    await tester.pumpAndSettle();
    expect(find.byType(FormScreen), findsOneWidget);
    expect(find.byKey(const Key('circle-tab-bar')), findsNothing);
  });

  testWidgets('theme follows the system with no manual toggle', (
    WidgetTester tester,
  ) async {
    final people = [
      person(id: 1, name: 'Maya Chen', stage: LifeStage.college, bMonth: 3),
    ];
    final prefs = await prefsWith(people);

    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.system);
    expect(find.byKey(const Key('theme-toggle')), findsNothing);

    await tester.tap(find.text('Maya Chen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('theme-toggle')), findsNothing);
  });

  testWidgets('shell wires a tab-switch mechanism to the Directory screen', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();

    final directory = tester.widget<DirectoryScreen>(
      find.byType(DirectoryScreen),
    );
    expect(directory.onSwitchTab, isNotNull);
  });
}
