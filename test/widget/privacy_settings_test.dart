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
import 'package:circle/services/circle_mcp.dart';

import '../test_helpers.dart';

class _FakePublisher extends CircleMcpPublisher {
  _FakePublisher({this.onErase, this.error});

  final Future<void> Function()? onErase;
  final Object? error;
  int eraseCalls = 0;
  bool closed = false;
  CircleMcpSettings? erasedSettings;

  @override
  Future<int> eraseRemote(CircleMcpSettings settings) async {
    eraseCalls++;
    erasedSettings = settings;
    await onErase?.call();
    if (error != null) throw error!;
    return 0;
  }

  @override
  void close() => closed = true;
}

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

  testWidgets('delete all local data erases the cloud copy then clears local '
      'data', (tester) async {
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
    late _FakePublisher publisher;
    publisher = _FakePublisher(
      onErase: () async {
        // The saved token and local circle are still there while the cloud
        // copy is being erased.
        expect(prefs.getString('circle_mcp_sync_token'), isNotNull);
        expect(provider.people, isNotEmpty);
      },
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: SettingsScreen(createPublisher: () => publisher),
        ),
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

    expect(publisher.eraseCalls, 1);
    expect(publisher.erasedSettings?.token, 'mcp-secret');
    expect(publisher.closed, isTrue);
    expect(provider.people, isEmpty);
    expect(prefs.getString('circle_people_v1'), isNull);
    expect(prefs.getString('circle_mcp_url'), isNull);
    expect(prefs.getString('circle_mcp_sync_token'), isNull);
    expect(prefs.getString('circle_mcp_last_published'), isNull);
    expect(
      find.text(
        'Deleted all local Circle data, your published cloud copy, and AI '
        'app access.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('delete all local data keeps local data when the cloud erase '
      'fails', (tester) async {
    SharedPreferences.setMockInitialValues({
      'circle_mcp_url': 'https://circle-mcp.example',
      'circle_mcp_sync_token': 'mcp-secret',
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
    final publisher = _FakePublisher(
      error: const CircleMcpException(
        'Could not reach the MCP server. Check your internet connection and '
        'try again.',
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: SettingsScreen(createPublisher: () => publisher),
        ),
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
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(publisher.eraseCalls, 1);
    expect(publisher.closed, isTrue);
    expect(provider.people, hasLength(1));
    expect(prefs.getString('circle_people_v1'), isNotNull);
    expect(prefs.getString('circle_mcp_sync_token'), isNotNull);
    expect(find.textContaining('No local data was deleted.'), findsOneWidget);
    expect(
      find.textContaining('Could not reach the MCP server'),
      findsOneWidget,
    );
    expect(
      find.textContaining('clear the Sync token under AI apps (MCP)'),
      findsOneWidget,
    );
  });

  testWidgets('delete all local data without an MCP server is local only', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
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
    final publisher = _FakePublisher();

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: SettingsScreen(createPublisher: () => publisher),
        ),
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
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    for (var i = 0; i < 50 && provider.people.isNotEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(publisher.eraseCalls, 0);
    expect(provider.people, isEmpty);
    expect(find.text('Deleted all local Circle data.'), findsOneWidget);
  });

  testWidgets('delete all local data stops when a saved sync token is '
      'unreadable', (tester) async {
    SharedPreferences.setMockInitialValues({
      'circle_mcp_url': 'https://circle-mcp.example',
      'circle_mcp_sync_token': 'enc:v1:AAAA:BBBB:CCCC',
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
    final publisher = _FakePublisher();

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: SettingsScreen(createPublisher: () => publisher),
        ),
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
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(publisher.eraseCalls, 0);
    expect(provider.people, hasLength(1));
    expect(prefs.getString('circle_people_v1'), isNotNull);
    expect(prefs.getString('circle_mcp_sync_token'), isNotNull);
    expect(find.textContaining('No local data was deleted.'), findsOneWidget);
    expect(
      find.textContaining('The saved sync token could not be read.'),
      findsOneWidget,
    );
  });

  testWidgets('delete published cloud copy erases the cloud copy and keeps '
      'local data', (tester) async {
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
    final publisher = _FakePublisher();

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: SettingsScreen(createPublisher: () => publisher),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(TextButton, 'Erase'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Erase'));
    await tester.pumpAndSettle();
    expect(find.text('Delete published cloud copy?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(publisher.eraseCalls, 1);
    expect(publisher.erasedSettings?.token, 'mcp-secret');
    expect(publisher.closed, isTrue);
    expect(provider.people, hasLength(1));
    expect(prefs.getString('circle_people_v1'), isNotNull);
    expect(prefs.getString('circle_mcp_url'), 'https://circle-mcp.example');
    expect(prefs.getString('circle_mcp_sync_token'), isNotNull);
    expect(prefs.getString('circle_mcp_last_published'), isNull);
    expect(
      find.text('Deleted your published cloud copy and revoked AI app access.'),
      findsOneWidget,
    );
  });

  testWidgets('delete published cloud copy keeps local data when the erase '
      'fails', (tester) async {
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
    final publisher = _FakePublisher(
      error: const CircleMcpException(
        'Could not reach the MCP server. Check your internet connection and '
        'try again.',
      ),
    );

    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: SettingsScreen(createPublisher: () => publisher),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(GoogleFonts.pendingFonts);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.widgetWithText(TextButton, 'Erase'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Erase'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(publisher.eraseCalls, 1);
    expect(publisher.closed, isTrue);
    expect(provider.people, hasLength(1));
    expect(prefs.getString('circle_people_v1'), isNotNull);
    expect(prefs.getString('circle_mcp_last_published'), isNotNull);
    expect(
      find.textContaining('Could not delete your published cloud copy.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Could not reach the MCP server'),
      findsOneWidget,
    );
  });
}
