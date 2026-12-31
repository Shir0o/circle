import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/main.dart';
import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/screens/form_screen.dart';
import 'package:circle/screens/main_screen.dart';
import 'package:circle/screens/profile_screen.dart';
import 'package:circle/screens/quick_add_sheet.dart';
import 'package:circle/screens/settings_screen.dart';

import 'test_helpers.dart';

/// UI/UX audit harness for the Circle app.
///
/// Runs the real `CircleApp` (with seeded storage, a fixed clock and no network
/// dependencies) at three representative device profiles and asserts the
/// Flutter accessibility guidelines plus a zero-overflow budget on each one.
/// A click-through then exercises the primary navigation and captures the
/// resulting screen.
///
/// Goldens are only written when the suite runs with `--update-goldens`
/// (i.e. when [autoUpdateGoldenFiles] is true), so a plain `flutter test` run
/// never fails on a missing baseline image.
class _Variant {
  const _Variant({
    required this.name,
    required this.size,
    required this.textScale,
    required this.brightness,
  });

  final String name;
  final Size size;
  final double textScale;
  final Brightness brightness;
}

const _variants = <_Variant>[
  _Variant(
    name: 'phone_light',
    size: Size(390, 844),
    textScale: 1.0,
    brightness: Brightness.light,
  ),
  _Variant(
    name: 'phone_dark',
    size: Size(390, 844),
    textScale: 1.0,
    brightness: Brightness.dark,
  ),
  _Variant(
    name: 'small_large_font',
    size: Size(320, 568),
    textScale: 1.6,
    brightness: Brightness.light,
  ),
];

final _clock = Clock(() => DateTime(2026, 7, 4));

/// Enough data that the home screen renders headers, chips, search and a
/// populated list rather than an empty state.
final _people = <Person>[
  Person(
    id: 1,
    name: 'Maya Chen',
    stage: LifeStage.college,
    bMonth: 5,
    bDay: 20,
    bYear: 2003,
    year: 'Junior',
    major: 'Psychology',
    school: 'UCLA',
    location: 'Los Angeles',
  ),
  Person(
    id: 2,
    name: 'Diego Morales',
    stage: LifeStage.adult,
    bMonth: 7,
    bDay: 18,
    bYear: 1991,
    occupation: 'Product designer',
    location: 'San Francisco',
  ),
  Person(
    id: 3,
    name: 'Sofia Reyes',
    stage: LifeStage.kids,
    bMonth: 11,
    bDay: 2,
    bYear: 2016,
    grade: '4th grade',
    location: 'Austin',
  ),
  Person(
    id: 4,
    name: 'Elliot Park',
    stage: LifeStage.teens,
    bMonth: 2,
    bDay: 9,
    bYear: 2009,
    grade: 'Sophomore',
    school: 'Lincoln High',
    location: 'Seattle',
  ),
];

/// Pumps [CircleApp] for [variant] with a deterministic provider.
///
/// The provider is backed by mock `SharedPreferences`, so no platform channel
/// or real disk access is touched, and a fixed clock keeps birthday copy and
/// countdowns stable across runs.
Future<void> _pumpCircle(WidgetTester tester, _Variant variant) async {
  tester.view.physicalSize = variant.size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  tester.platformDispatcher.textScaleFactorTestValue = variant.textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  tester.platformDispatcher.platformBrightnessTestValue = variant.brightness;
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

  SharedPreferences.setMockInitialValues({
    'circle_people_v1': jsonEncode(_people.map((p) => p.toJson()).toList()),
  });
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(CircleApp(clock: _clock, prefs: prefs));
  await tester.pumpAndSettle();
  await settleFonts(tester);

  // Prove the harness (not the app default) drives the profile under test.
  final context = tester.element(find.byType(MainScreen));
  final media = MediaQuery.of(context);
  expect(media.size, variant.size, reason: 'surface size was not applied');
  expect(
    media.platformBrightness,
    variant.brightness,
    reason: 'platform brightness was not applied',
  );
  expect(
    media.textScaler.scale(100),
    closeTo(100 * variant.textScale, 0.01),
    reason: 'text scale was not applied',
  );
  expect(Theme.of(context).brightness, variant.brightness);
}

/// Fails with the offending message instead of a bare non-null exception, so
/// an overflow points straight at the screen that produced it.
void _expectNoOverflow(WidgetTester tester, String variantName) {
  final exception = tester.takeException();
  expect(
    exception,
    isNull,
    reason:
        '[$variantName] layout threw instead of rendering cleanly: '
        '$exception',
  );
}

/// Fails when tabs overlap or shrink below a touch target. At the compact
/// 320x568 / 1.6x profile the pill is narrow, so the active tab's label must
/// stay inside its own tab rather than spill onto its neighbours.
void _expectTabLabelSeparation(WidgetTester tester, String variantName) {
  const ids = ['directory', 'overview', 'add'];
  final rects = [
    for (final id in ids) tester.getRect(find.byKey(Key('tab-$id'))),
  ];

  for (var i = 0; i < rects.length; i++) {
    expect(
      rects[i].width,
      greaterThanOrEqualTo(44.0),
      reason: '[$variantName] tab "${ids[i]}" is narrower than a touch target',
    );
    if (i > 0) {
      expect(
        rects[i].left,
        greaterThanOrEqualTo(rects[i - 1].right),
        reason: '[$variantName] tabs "${ids[i - 1]}" and "${ids[i]}" overlap',
      );
    }
  }

  final label = tester.getRect(
    find.descendant(
      of: find.byKey(const Key('tab-directory')),
      matching: find.text('Directory'),
    ),
  );
  expect(
    rects[0].contains(label.topLeft) && rects[0].contains(label.bottomRight),
    isTrue,
    reason: '[$variantName] active tab label spills outside its tab',
  );
}

/// Captures the whole app surface to `test/goldens/<file>` when the suite is
/// run with `--update-goldens`; skipped otherwise.
Future<void> _maybeGolden(
  WidgetTester tester,
  String file, {
  required bool enabled,
}) async {
  if (!enabled) return;
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('goldens/$file'),
  );
}

/// Captures a step screenshot of a secondary screen.
///
/// The canonical file name is reserved for the `phone_light` profile; every
/// other profile gets its name appended (for example
/// `circle_step2_recent_phone_dark.png`) so the dark and large-font captures
/// do not overwrite the baseline. A plain `flutter test` run writes nothing.
Future<void> _maybeStepGolden(
  WidgetTester tester,
  String file, {
  required _Variant variant,
}) async {
  if (!autoUpdateGoldenFiles) return;
  final suffix = variant.name == 'phone_light' ? '' : '_${variant.name}';
  final name = file.replaceFirst('.png', '$suffix.png');
  await _maybeGolden(tester, name, enabled: true);
}

/// Runs the two accessibility guidelines the audit treats as hard gates.
Future<void> _expectAccessibilityGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final variant in _variants) {
    testWidgets(
      '${variant.name}: meets tap target and text contrast guidelines',
      (tester) async {
        final semantics = tester.ensureSemantics();

        try {
          await _pumpCircle(tester, variant);

          // The shell renders on every profile: home content plus the tab bar.
          expect(find.text('Circle'), findsOneWidget);
          expect(find.byKey(const Key('circle-tab-bar')), findsOneWidget);

          _expectNoOverflow(tester, variant.name);

          // The stage badge wraps to its own run instead of starving the name:
          // the name must keep a measurable width on every profile.
          final personName = find.text('Diego Morales');
          expect(personName, findsOneWidget);
          expect(
            tester.getSize(personName).width,
            greaterThan(50),
            reason:
                '[$variant.name] person name collapsed or was starved of space',
          );

          // Every filter chip exposes at least a 48dp tap target.
          for (final key in const [
            'all',
            'child',
            'teen',
            'college',
            'working',
          ]) {
            final size = tester.getSize(find.byKey(Key('chip-$key')));
            expect(
              size.height,
              greaterThanOrEqualTo(48.0),
              reason:
                  '[$variant.name] chip "$key" is shorter than a touch target',
            );
            expect(
              size.width,
              greaterThanOrEqualTo(48.0),
              reason:
                  '[$variant.name] chip "$key" is narrower than a touch target',
            );
          }

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));

          await _maybeGolden(
            tester,
            'circle_${variant.name}.png',
            enabled: autoUpdateGoldenFiles,
          );
        } finally {
          // Must be disposed before the end-of-test verifications run.
          semantics.dispose();
        }
      },
    );

    testWidgets('${variant.name}: primary navigation click-through', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();

      try {
        await _pumpCircle(tester, variant);

        // Labels must never touch: the narrow cell at the compact profile
        // leaves only a small margin between adjacent tabs.
        _expectTabLabelSeparation(tester, variant.name);

        // Switching the Directory to Recent exercises the header's sort
        // toggle at every profile.
        await tester.tap(find.byKey(const Key('sort-recent')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step2_recent');
        expect(find.byKey(const Key('circle-tab-bar')), findsOneWidget);
        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step2_recent.png',
          variant: variant,
        );
        await tester.tap(find.byKey(const Key('sort-name')));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('tab-overview')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step3_overview');
        expect(find.text('Your circle'), findsOneWidget);

        // The stat tiles must respond to the profile: stacked full width when
        // enlarged text starves them, side by side at equal heights otherwise.
        final totalTileRect = tester.getRect(
          find.byKey(const Key('overview-total-tile')),
        );
        final birthdayTileRect = tester.getRect(
          find.byKey(const Key('overview-birthday-tile')),
        );
        if (variant.name == 'small_large_font') {
          expect(
            birthdayTileRect.top,
            greaterThanOrEqualTo(totalTileRect.bottom),
            reason: '[$variant.name] stat tiles should be stacked',
          );
          expect(totalTileRect.width, birthdayTileRect.width);
          expect(totalTileRect.width, greaterThan(200));
        } else {
          expect(
            birthdayTileRect.left,
            greaterThan(totalTileRect.right),
            reason: '[$variant.name] stat tiles should sit side by side',
          );
          expect(totalTileRect.height, birthdayTileRect.height);
        }

        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step3_overview.png',
          variant: variant,
        );

        // Settings is a pushed route from the Overview header.
        await tester.tap(find.byKey(const Key('circle-settings')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step7_settings');
        expect(find.byType(SettingsScreen), findsOneWidget);
        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step7_settings.png',
          variant: variant,
        );
        Navigator.of(tester.element(find.byType(SettingsScreen))).pop();
        await tester.pumpAndSettle();

        // Long-pressing Add opens the quick add bottom sheet.
        await tester.longPress(find.byKey(const Key('tab-add')));
        await tester.pumpAndSettle();

        expect(find.byType(QuickAddSheet), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('quick-add-field')),
          'Alex from Austin',
        );
        await tester.pumpAndSettle();
        _expectNoOverflow(tester, '${variant.name}_step8_quick_add');
        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step8_quick_add.png',
          variant: variant,
        );
        Navigator.of(tester.element(find.byType(QuickAddSheet))).pop();
        await tester.pumpAndSettle();

        // Add is a pushed route rather than a tab, so it takes over the shell.
        await tester.tap(find.byKey(const Key('tab-add')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step4_add');
        expect(find.byType(FormScreen), findsOneWidget);
        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step4_add.png',
          variant: variant,
        );

        // Cancelling the form returns to the tab that was active before.
        await tester.tap(find.byKey(const Key('form-cancel')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step4_back');
        expect(find.text('Your circle'), findsOneWidget);

        // A person row is the second navigation path into a pushed route:
        // directory -> profile. Scroll it into view first so the tap works at
        // the compact 320x568 profile too.
        await tester.tap(find.byKey(const Key('tab-directory')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step5_directory');
        final diego = find.text('Diego Morales');
        expect(diego, findsOneWidget);

        // An active life-stage chip keeps accessible contrast and a 48dp
        // target; restoring All returns the full list.
        await tester.tap(find.byKey(const Key('chip-child')));
        await tester.pumpAndSettle();
        _expectNoOverflow(tester, '${variant.name}_step5_directory_child');
        expect(find.text('Sofia Reyes'), findsOneWidget);
        await _expectAccessibilityGuidelines(tester);

        await tester.tap(find.byKey(const Key('chip-all')));
        await tester.pumpAndSettle();
        _expectNoOverflow(tester, '${variant.name}_step5_directory_all');

        await tester.ensureVisible(diego);
        await tester.pumpAndSettle();
        await tester.tap(diego);
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step5_profile');
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(find.text('Diego Morales'), findsOneWidget);
        expect(
          find.byKey(const Key('detail-value-Occupation')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('circle-tab-bar')), findsNothing);

        if (variant.name == 'small_large_font') {
          for (final label in ['Occupation', 'Birthday', 'Location']) {
            final valueRect = tester.getRect(
              find.byKey(Key('detail-value-$label')),
            );
            expect(
              valueRect.left,
              closeTo(39.0, 0.5),
              reason: '[$variant.name] $label value should be flush left',
            );
          }
        }

        final backRect = tester.getRect(find.byKey(const Key('profile-back')));
        final editRect = tester.getRect(find.byKey(const Key('profile-edit')));
        expect(backRect.left, closeTo(22.0, 0.5));
        expect(editRect.left, greaterThan(backRect.right + 8));
        expect(editRect.right, closeTo(variant.size.width - 22, 0.5));

        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step5_profile.png',
          variant: variant,
        );

        // Back goes to the directory, not to a stale tab.
        await tester.tap(find.byKey(const Key('profile-back')));
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step5_back');
        expect(find.text('Circle'), findsOneWidget);
        expect(find.byKey(const Key('circle-tab-bar')), findsOneWidget);

        // A search with no matches has to explain itself and offer a way out
        // rather than leaving a bare list area.
        await tester.enterText(
          find.byKey(const Key('directory-search-field')),
          'zzz',
        );
        await tester.pumpAndSettle();

        _expectNoOverflow(tester, '${variant.name}_step6_search_empty');
        expect(find.byKey(const Key('directory-clear-search')), findsOneWidget);
        expect(find.text('No one matches that yet.'), findsOneWidget);
        expect(
          find.byKey(const Key('directory-clear-filters')),
          findsOneWidget,
        );
        // At the compact large-font profile the empty state is taller than
        // the screen, so its recovery action starts under the floating tab
        // bar. Scroll it clear of the bar, as a person would, before checking.
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const Key('directory-clear-filters'))),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await _expectAccessibilityGuidelines(tester);
        await _maybeStepGolden(
          tester,
          'circle_step6_search_empty.png',
          variant: variant,
        );

        await tester.ensureVisible(
          find.byKey(const Key('directory-clear-filters')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('directory-clear-filters')));
        await tester.pumpAndSettle();

        expect(find.text('Diego Morales'), findsOneWidget);
        expect(find.byKey(const Key('directory-clear-search')), findsNothing);
      } finally {
        // Must be disposed before the end-of-test verifications run.
        semantics.dispose();
      }
    });
  }
}
