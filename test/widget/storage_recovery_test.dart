import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/main.dart';
import 'package:circle/models/clock.dart';
import 'package:circle/screens/privacy_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 12, 15));

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a circle whose key cannot be read opens the recovery screen, and Start '
    'fresh keeps the locked data',
    (tester) async {
      // No secure store in tests and no key in app storage: the key cannot be
      // read, so this encrypted circle must not be replaced.
      const locked = 'enc:v1:AAAA:BBBB:CCCC';
      SharedPreferences.setMockInitialValues({'circle_people_v1': locked});
      final prefs = await SharedPreferences.getInstance();

      await tester.runAsync(() async {
        await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(tester);

      expect(find.text('Circle can’t open your data'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(prefs.getString('circle_people_v1'), locked);

      await tester.tap(find.text('Start fresh…'));
      await tester.pumpAndSettle();
      expect(find.text('Start fresh?'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.text('Start empty'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await settle(tester);

      expect(find.text('Circle can’t open your data'), findsNothing);
      expect(prefs.getString('circle_people_v1'), isNull);
      final aside = prefs.getKeys().where(
        (k) => k.startsWith('circle_people_v1_locked_'),
      );
      expect(aside.map(prefs.getString), [locked]);
    },
  );

  testWidgets('Delete all local data is reachable from the recovery screen', (
    tester,
  ) async {
    const locked = 'enc:v1:AAAA:BBBB:CCCC';
    SharedPreferences.setMockInitialValues({
      'circle_people_v1': locked,
      'circle_people_v1_locked_1': locked,
      'circle_mcp_sync_token': 'enc:v1:DDDD:EEEE:FFFF',
    });
    final prefs = await SharedPreferences.getInstance();

    await tester.runAsync(() async {
      await tester.pumpWidget(CircleApp(clock: clock, prefs: prefs));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await settle(tester);
    expect(find.textContaining('can’t be opened with any key'), findsOneWidget);

    await tester.tap(find.text('Delete all local data…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('locked or set-aside copies'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await settle(tester);

    expect(find.text('Circle can’t open your data'), findsNothing);
    expect(prefs.getString('circle_people_v1'), isNull);
    expect(prefs.getString('circle_people_v1_locked_1'), isNull);
    expect(prefs.getString('circle_mcp_sync_token'), isNull);
    // This device has no readable key store, so keys may remain: say so.
    expect(find.textContaining('key store could not be read'), findsOneWidget);
  });

  testWidgets('the Privacy screen says when the key is kept in app storage', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'circle_device_key_fallback':
          'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    });
    await tester.pumpWidget(const MaterialApp(home: PrivacyScreen()));
    await settle(tester);

    expect(find.text('Not fully protected on this device'), findsOneWidget);
  });

  testWidgets('the Privacy screen has no such note with a secure key', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: PrivacyScreen()));
    await settle(tester);

    expect(find.text('Not fully protected on this device'), findsNothing);
  });
}
