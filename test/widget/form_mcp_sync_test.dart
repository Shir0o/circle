import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/clock.dart';
import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/providers/people_provider.dart';
import 'package:circle/screens/form_screen.dart';
import 'package:circle/services/circle_mcp.dart';

import '../test_helpers.dart';

class _FakePublisher extends CircleMcpPublisher {
  _FakePublisher({this.error});

  final Object? error;
  final published = <List<Person>>[];
  CircleMcpSettings? lastSettings;
  bool closed = false;

  @override
  Future<CircleMcpPublishResult> publish({
    required CircleMcpSettings settings,
    required List<Person> people,
  }) async {
    lastSettings = settings;
    published.add(List<Person>.from(people));
    if (error != null) throw error!;
    return CircleMcpPublishResult(
      people: people.length,
      publishedAt: DateTime.utc(2026, 7, 4, 12),
    );
  }

  @override
  void close() => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final clock = Clock(() => DateTime(2026, 7, 4));
  final maya = Person(id: 1, name: 'Maya Chen', stage: LifeStage.college);

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(ready(), isTrue);
  }

  Future<PeopleProvider> pumpForm(
    WidgetTester tester, {
    required _FakePublisher publisher,
    bool configured = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      'circle_people_v1': jsonEncode([maya.toJson()]),
      if (configured) 'circle_mcp_url': 'https://circle-mcp.example',
      if (configured) 'circle_mcp_sync_token': 'mcp-secret',
      if (configured) 'circle_mcp_last_published': '2026-07-04T00:00:00.000Z',
    });
    final prefs = await SharedPreferences.getInstance();
    final provider = PeopleProvider(prefs: prefs, clock: clock);
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<PeopleProvider>.value(
        value: provider,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FormScreen(
                      person: maya,
                      createPublisher: () => publisher,
                    ),
                  ),
                ),
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await settleFonts(tester);
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await settleFonts(tester);
    return provider;
  }

  testWidgets('editing a person republishes the updated snapshot', (
    tester,
  ) async {
    final publisher = _FakePublisher();
    final provider = await pumpForm(tester, publisher: publisher);

    await tester.enterText(find.byKey(const Key('field-name')), 'Maya Changed');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('form-save')));
    await waitFor(tester, () => publisher.published.isNotEmpty);
    await tester.pumpAndSettle();

    expect(provider.people.single.name, 'Maya Changed');
    expect(publisher.published.single.single.name, 'Maya Changed');
    expect(publisher.lastSettings?.token, 'mcp-secret');
    expect(publisher.closed, isTrue);
    await settleFonts(tester);
  });

  testWidgets('deleting a person republishes without them and says so', (
    tester,
  ) async {
    final publisher = _FakePublisher();
    final provider = await pumpForm(tester, publisher: publisher);

    await tester.ensureVisible(find.byKey(const Key('delete-person')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-person')));
    await tester.pumpAndSettle();
    expect(find.textContaining('published cloud copy'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await waitFor(tester, () => publisher.published.isNotEmpty);
    await tester.pumpAndSettle();

    expect(provider.people, isEmpty);
    expect(publisher.published.single, isEmpty);
    expect(publisher.closed, isTrue);
    await settleFonts(tester);
  });

  testWidgets('a failed republish keeps the local edit and shows a retry', (
    tester,
  ) async {
    final publisher = _FakePublisher(
      error: const CircleMcpException(
        'Could not reach the MCP server. Check your internet connection and '
        'try again.',
      ),
    );
    final provider = await pumpForm(tester, publisher: publisher);

    await tester.enterText(find.byKey(const Key('field-name')), 'Maya Changed');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('form-save')));
    final message = find.textContaining(
      'could not update your published MCP copy',
    );
    await waitFor(tester, () => message.evaluate().isNotEmpty);
    await tester.pumpAndSettle();

    expect(provider.people.single.name, 'Maya Changed');
    expect(message, findsOneWidget);
    expect(find.textContaining('Publish now'), findsOneWidget);
    expect(find.textContaining('Could not reach'), findsNothing);
    await settleFonts(tester);
  });

  testWidgets('with MCP off no publish happens and no MCP message shows', (
    tester,
  ) async {
    final publisher = _FakePublisher();
    final provider = await pumpForm(
      tester,
      publisher: publisher,
      configured: false,
    );

    await tester.enterText(find.byKey(const Key('field-name')), 'Maya Changed');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('form-save')));
    await tester.pumpAndSettle();

    expect(provider.people.single.name, 'Maya Changed');
    expect(publisher.published, isEmpty);
    expect(
      find.textContaining('could not update your published MCP copy'),
      findsNothing,
    );
    await settleFonts(tester);
  });
}
