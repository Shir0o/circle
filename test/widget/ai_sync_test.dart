import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/clock.dart';
import 'package:circle/providers/people_provider.dart';
import 'package:circle/screens/settings_screen.dart';
import 'package:circle/services/circle_mcp.dart';

import '../test_helpers.dart';

/// What the Worker keeps between requests.
class _FakeWorker {
  final queue = <Map<String, Object?>>[];
  List<dynamic>? snapshot;

  /// Paths whose requests never arrive.
  final unreachable = <String>{};

  /// When set, answers wait for this.
  Completer<void>? hold;

  Object? handle(String path, String body) {
    switch (path) {
      case '/sync':
        snapshot = (jsonDecode(body) as Map)['people'] as List;
        return {
          'ok': true,
          'people': snapshot!.length,
          'updatedAt': '2026-12-23T12:00:00.000Z',
        };
      case '/changes':
        return {'requests': queue};
      default:
        final ids = (jsonDecode(body) as Map)['ids'] as List;
        final before = queue.length;
        queue.removeWhere((change) => ids.contains(change['id']));
        return {'ok': true, 'removed': before - queue.length};
    }
  }
}

/// A connection that fails like the real one when it is closed too early.
class _Connection extends http.BaseClient {
  _Connection(this.worker);

  final _FakeWorker worker;
  bool _closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final path = request.url.path;
    final body = await request.finalize().bytesToString();
    final reached = !worker.unreachable.contains(path);
    final answer = reached ? jsonEncode(worker.handle(path, body)) : '';
    await worker.hold?.future;
    if (!reached || _closed) {
      throw http.ClientException(
        'Connection closed before full header was received',
        request.url,
      );
    }
    return http.StreamedResponse(Stream.value(utf8.encode(answer)), 200);
  }

  @override
  void close() => _closed = true;
}

void main() {
  late _FakeWorker worker;
  late PeopleProvider provider;
  late SharedPreferences prefs;

  Future<void> openSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'circle_people_v1': jsonEncode([
        {'id': 1, 'name': 'Maya Chen', 'stage': 'college'},
      ]),
      'circle_mcp_url': 'https://circle-mcp.example',
      'circle_mcp_sync_token': 'mcp-secret',
    });
    prefs = await SharedPreferences.getInstance();
    worker = _FakeWorker();
    provider = PeopleProvider(
      prefs: prefs,
      clock: Clock(() => DateTime(2026, 12, 23)),
    );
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
                    builder: (_) => SettingsScreen(
                      createPublisher: () =>
                          CircleMcpPublisher(client: _Connection(worker)),
                    ),
                  ),
                ),
                child: const Text('Open settings'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    await settleFonts(tester);
  }

  /// Lets time pass, retries included, until [finder] shows.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(finder, findsOneWidget);
  }

  Future<void> applyChanges(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, 'Check'));
    await waitFor(tester, find.text('Apply AI changes?'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
  }

  testWidgets('leaving Settings does not cut off a running sync', (
    tester,
  ) async {
    await openSettings(tester);
    worker.hold = Completer<void>();
    await tester.tap(find.widgetWithText(TextButton, 'Publish'));
    for (var i = 0; i < 50 && worker.snapshot == null; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(worker.snapshot, hasLength(1));

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsNothing);
    worker.hold!.complete();

    await waitFor(tester, find.text('Published 1 people to MCP.'));
    expect(prefs.getString('circle_mcp_last_published'), isNotNull);
  });

  testWidgets('a sync that keeps failing shows a plain message', (
    tester,
  ) async {
    await openSettings(tester);
    worker.unreachable.add('/sync');
    await tester.tap(find.widgetWithText(TextButton, 'Publish'));

    await waitFor(
      tester,
      find.text(
        'Could not reach the MCP server. Check your internet connection and '
        'try again.',
      ),
    );
    expect(find.textContaining('ClientException'), findsNothing);
  });

  for (final path in ['/sync', '/changes/ack']) {
    testWidgets('a change is applied once when $path fails after it', (
      tester,
    ) async {
      await openSettings(tester);
      worker.queue.add({
        'id': 'r1',
        'op': 'add',
        'person': {'name': 'Leo Park', 'stage': 'college'},
      });
      worker.unreachable.add(path);
      await applyChanges(tester);

      final unfinished = find.text(
        'Applied 1 change on this device, but could not update the MCP '
        'server. Tap Check again to finish.',
      );
      await waitFor(tester, unfinished);
      expect(provider.people, hasLength(2));
      expect(worker.queue, hasLength(1));

      worker.unreachable.clear();
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Check'));
      await waitFor(
        tester,
        find.text('Finished the last sync. No new changes are waiting.'),
      );
      expect(find.text('Apply AI changes?'), findsNothing);
      expect(provider.people, hasLength(2));
      expect(worker.snapshot, hasLength(2));
      expect(worker.queue, isEmpty);
    });
  }
}
