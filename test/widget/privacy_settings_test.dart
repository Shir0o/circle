import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/main.dart';
import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/providers/people_provider.dart';
import 'package:circle/screens/settings_screen.dart';

import '../test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 12, 15));

  testWidgets('privacy notice is reachable from Settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
    await tester.pumpAndSettle();
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('tab-overview')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('circle-settings')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Privacy policy & notice'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Export my data'), findsOneWidget);
    expect(find.text('Delete all local data'), findsOneWidget);

    await tester.tap(find.text('View'));
    await tester.pumpAndSettle();
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pumpAndSettle();

    expect(find.text('Notice at Collection'), findsOneWidget);
    final scrollable = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(
      find.textContaining('CCPA/CPRA'),
      300,
      scrollable: scrollable,
    );
    expect(find.textContaining('CCPA/CPRA'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('California privacy disclosures'),
      300,
      scrollable: scrollable,
    );
    expect(find.textContaining('Global Privacy Control'), findsOneWidget);
    expect(
      find.textContaining('sensitive personal information'),
      findsOneWidget,
    );
    expect(find.textContaining('does not sell'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('PRIVACY.md'),
      300,
      scrollable: scrollable,
    );
    expect(find.textContaining('PRIVACY.md'), findsOneWidget);
  });

  testWidgets('delete all local data clears the circle after confirmation', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'circle_mcp_url': 'https://circle-mcp.example',
      'circle_mcp_sync_token': 'mcp-secret',
      'circle_mcp_last_published': '2026-12-11T00:00:00.000Z',
    });
    final prefs = await SharedPreferences.getInstance();
    late PeopleProvider provider;
    useEmptySecureStore();
    await tester.runAsync(() async {
      provider = PeopleProvider(prefs: prefs, clock: clock);
      await provider.init();
      await provider.savePerson(
        Person(id: 1, name: 'Maya Chen', stage: LifeStage.college),
      );
    });

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Delete all local data'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all local data?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    // Deleting also removes the keys from the secure store, which answers
    // outside the test's fake time: let real time pass between frames.
    for (var i = 0; i < 50 && provider.people.isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(provider.people, isEmpty);
    expect(prefs.getString('circle_people_v1'), isNull);
    expect(prefs.getString('circle_mcp_url'), isNull);
    expect(prefs.getString('circle_mcp_sync_token'), isNull);
    expect(prefs.getString('circle_mcp_last_published'), isNull);
    expect(find.text('Deleted all local Circle data.'), findsOneWidget);
  });
}
