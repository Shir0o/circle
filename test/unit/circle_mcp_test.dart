import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:circle/models/life_stage.dart';
import 'package:circle/models/person.dart';
import 'package:circle/services/circle_crypto.dart';
import 'package:circle/services/circle_mcp.dart';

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
      publishedAt: DateTime.utc(2026, 12, 11, 12),
    );
  }

  @override
  void close() => closed = true;
}

class _FixedKeyStore implements CircleKeyStore {
  const _FixedKeyStore();

  static final List<int> _key = List<int>.generate(32, (i) => i);

  @override
  Future<List<int>> keyFor(String envelope, {bool fresh = false}) async => _key;

  @override
  Future<List<int>> keyForWriting() async => _key;

  @override
  Future<void> deleteAllKeys() async {}
}

void main() {
  const testUrl = 'https://circle-mcp.example.workers.dev';
  final maya = Person(
    id: 1,
    name: 'Maya Chen',
    stage: LifeStage.college,
    bMonth: 7,
    bDay: 4,
  );

  test('without a built-in URL, nothing is configured to publish', () async {
    SharedPreferences.setMockInitialValues({});

    final settings = await CircleMcpStore.read();

    expect(defaultCircleMcpUrl, isEmpty);
    expect(settings.url, isEmpty);
    expect(settings.isConfigured, isFalse);
  });

  test(
    'publish posts the whole snapshot to /sync with the sync token',
    () async {
      late http.Request captured;
      final publisher = CircleMcpPublisher(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'ok': true,
              'people': 1,
              'updatedAt': '2026-12-11T12:00:00.000Z',
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final result = await publisher.publish(
        settings: const CircleMcpSettings(
          url: 'https://circle-mcp.example/mcp/',
          token: 'sync-secret',
        ),
        people: [maya],
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), 'https://circle-mcp.example/sync');
      expect(captured.headers['authorization'], 'Bearer sync-secret');
      expect(jsonDecode(captured.body)['people'], hasLength(1));
      expect(result.people, 1);
      expect(result.publishedAt, DateTime.utc(2026, 12, 11, 12));
    },
  );

  test('a missing token is rejected before any request', () async {
    final publisher = CircleMcpPublisher(
      client: MockClient((_) async => fail('should not call the network')),
    );

    await expectLater(
      publisher.publish(
        settings: const CircleMcpSettings(url: testUrl, token: ' '),
        people: [maya],
      ),
      throwsA(isA<CircleMcpException>()),
    );
  });

  test('plain http MCP URLs are rejected before any request', () async {
    final publisher = CircleMcpPublisher(
      client: MockClient((_) async => fail('should not call the network')),
    );

    await expectLater(
      publisher.publish(
        settings: const CircleMcpSettings(
          url: 'http://circle-mcp.example',
          token: 'secret',
        ),
        people: [maya],
      ),
      throwsA(isA<CircleMcpException>()),
    );
  });

  test('a Worker error keeps its message', () async {
    final publisher = CircleMcpPublisher(
      client: MockClient(
        (_) async => http.Response(jsonEncode({'error': 'Unauthorized'}), 401),
      ),
    );

    await expectLater(
      publisher.publish(
        settings: const CircleMcpSettings(url: testUrl, token: 'bad'),
        people: [maya],
      ),
      throwsA(predicate((error) => error.toString().contains('Unauthorized'))),
    );
  });

  test(
    'eraseRemote posts to /erase with the sync token and returns revoked',
    () async {
      late http.Request captured;
      final publisher = CircleMcpPublisher(
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({'ok': true, 'revoked': 3}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      final revoked = await publisher.eraseRemote(
        const CircleMcpSettings(url: testUrl, token: 'sync-secret'),
      );

      expect(captured.method, 'POST');
      expect(captured.url.toString(), '$testUrl/erase');
      expect(captured.headers['authorization'], 'Bearer sync-secret');
      expect(revoked, 3);
    },
  );

  test('eraseRemote tries again when the connection drops', () async {
    var tries = 0;
    final publisher = CircleMcpPublisher(
      retryDelays: const [Duration.zero, Duration.zero],
      client: MockClient((request) async {
        tries++;
        if (tries == 1) {
          throw http.ClientException('Connection closed', request.url);
        }
        return http.Response(jsonEncode({'ok': true, 'revoked': 1}), 200);
      }),
    );

    expect(
      await publisher.eraseRemote(
        const CircleMcpSettings(url: testUrl, token: 'sync-secret'),
      ),
      1,
    );
    expect(tries, 2);
  });

  test('eraseRemote keeps a Worker error message', () async {
    final publisher = CircleMcpPublisher(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'error': 'OAuth provider unavailable'}),
          503,
        ),
      ),
    );

    await expectLater(
      publisher.eraseRemote(
        const CircleMcpSettings(url: testUrl, token: 'sync-secret'),
      ),
      throwsA(
        isA<CircleMcpException>().having(
          (error) => error.message,
          'message',
          contains('OAuth provider unavailable'),
        ),
      ),
    );
  });

  test('fetchChanges reads the queue and ack posts the applied ids', () async {
    final requests = <http.Request>[];
    final publisher = CircleMcpPublisher(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'requests': [
                {
                  'id': 'r1',
                  'op': 'update',
                  'personId': 1,
                  'changes': {'notes': 'New'},
                },
              ],
            }),
            200,
          );
        }
        return http.Response(jsonEncode({'ok': true, 'removed': 1}), 200);
      }),
    );
    const settings = CircleMcpSettings(url: testUrl, token: 'secret');

    final changes = await publisher.fetchChanges(settings);
    expect(changes.single.id, 'r1');
    expect(changes.single.personId, 1);
    expect(changes.single.changes!['notes'], 'New');

    expect(await publisher.ackChanges(settings, ['r1']), 1);
    expect(requests[1].url.path, '/changes/ack');
    expect(jsonDecode(requests[1].body)['ids'], ['r1']);
  });

  group('when the connection drops', () {
    const settings = CircleMcpSettings(url: testUrl, token: 'secret');
    const noWait = [Duration.zero, Duration.zero];

    Never drop(http.Request request) => throw http.ClientException(
      'Connection closed before full header was received',
      request.url,
    );

    test('publish tries again and succeeds', () async {
      final bodies = <String>[];
      final publisher = CircleMcpPublisher(
        retryDelays: noWait,
        client: MockClient((request) async {
          bodies.add(request.body);
          if (bodies.length < 3) drop(request);
          return http.Response(jsonEncode({'ok': true, 'people': 1}), 200);
        }),
      );

      final result = await publisher.publish(
        settings: settings,
        people: [maya],
      );

      expect(result.people, 1);
      expect(bodies, hasLength(3));
      expect(bodies.toSet(), hasLength(1));
    });

    test('it gives up after three tries with a plain message', () async {
      var tries = 0;
      final publisher = CircleMcpPublisher(
        retryDelays: noWait,
        client: MockClient((request) async {
          tries++;
          drop(request);
        }),
      );

      await expectLater(
        publisher.fetchChanges(settings),
        throwsA(
          isA<CircleMcpException>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('Could not reach the MCP server'),
              isNot(contains('https')),
              isNot(contains('Exception')),
            ),
          ),
        ),
      );
      expect(tries, 3);
    });

    test('an answer from the Worker is not tried again', () async {
      var tries = 0;
      final publisher = CircleMcpPublisher(
        retryDelays: noWait,
        client: MockClient((_) async {
          tries++;
          return http.Response('down', 500);
        }),
      );

      await expectLater(
        publisher.publish(settings: settings, people: [maya]),
        throwsA(isA<CircleMcpException>()),
      );
      expect(tries, 1);
    });

    test('an acknowledgement sends again only what is still queued', () async {
      final acked = <List<dynamic>>[];
      final publisher = CircleMcpPublisher(
        retryDelays: noWait,
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'requests': [
                  {'id': 'r2', 'op': 'delete', 'personId': 2},
                  {'id': 'r3', 'op': 'delete', 'personId': 3},
                ],
              }),
              200,
            );
          }
          acked.add((jsonDecode(request.body) as Map)['ids'] as List);
          if (acked.length == 1) drop(request);
          return http.Response(jsonEncode({'ok': true, 'removed': 1}), 200);
        }),
      );

      await publisher.ackChanges(settings, ['r1', 'r2']);

      expect(acked, [
        ['r1', 'r2'],
        ['r2'],
      ]);
    });

    test('an acknowledgement that got through is not sent again', () async {
      var acks = 0;
      final publisher = CircleMcpPublisher(
        retryDelays: noWait,
        client: MockClient((request) async {
          if (request.method == 'GET') {
            return http.Response(jsonEncode({'requests': <Object>[]}), 200);
          }
          acks++;
          drop(request);
        }),
      );

      await publisher.ackChanges(settings, ['r1']);

      expect(acks, 1);
    });
  });

  test('an answer that is not JSON gets a plain message', () async {
    final publisher = CircleMcpPublisher(
      client: MockClient((_) async => http.Response('<html></html>', 200)),
    );

    await expectLater(
      publisher.publish(
        settings: const CircleMcpSettings(url: testUrl, token: 'secret'),
        people: [maya],
      ),
      throwsA(isA<CircleMcpException>()),
    );
  });

  group('republishPublishedSnapshot', () {
    test(
      'republishes when MCP is configured and a snapshot was published',
      () async {
        SharedPreferences.setMockInitialValues({
          'circle_mcp_url': testUrl,
          'circle_mcp_sync_token': 'sync-secret',
          'circle_mcp_last_published': '2026-12-10T00:00:00.000Z',
        });
        final publisher = _FakePublisher();

        final result = await republishPublishedSnapshot([
          maya,
        ], createPublisher: () => publisher);

        expect(result?.people, 1);
        expect(publisher.published, hasLength(1));
        expect(publisher.published.single.single.name, 'Maya Chen');
        expect(publisher.lastSettings?.token, 'sync-secret');
        expect(publisher.closed, isTrue);
        expect(
          await CircleMcpStore.lastPublished(),
          DateTime.utc(2026, 12, 11, 12),
        );
      },
    );

    test('does nothing when MCP is configured but never published', () async {
      SharedPreferences.setMockInitialValues({
        'circle_mcp_url': testUrl,
        'circle_mcp_sync_token': 'sync-secret',
      });
      var created = 0;

      final result = await republishPublishedSnapshot(
        [maya],
        createPublisher: () {
          created++;
          return _FakePublisher();
        },
      );

      expect(result, isNull);
      expect(created, 0);
      expect(await CircleMcpStore.lastPublished(), isNull);
    });

    test('does nothing when MCP is not configured', () async {
      SharedPreferences.setMockInitialValues({});
      var created = 0;

      final result = await republishPublishedSnapshot(
        [maya],
        createPublisher: () {
          created++;
          return _FakePublisher();
        },
      );

      expect(result, isNull);
      expect(created, 0);
      expect(await CircleMcpStore.lastPublished(), isNull);
    });

    test('a failed publish still closes the connection and throws', () async {
      SharedPreferences.setMockInitialValues({
        'circle_mcp_url': testUrl,
        'circle_mcp_sync_token': 'sync-secret',
        'circle_mcp_last_published': '2026-12-10T00:00:00.000Z',
      });
      final publisher = _FakePublisher(
        error: const CircleMcpException('Could not reach the MCP server.'),
      );

      await expectLater(
        republishPublishedSnapshot([maya], createPublisher: () => publisher),
        throwsA(isA<CircleMcpException>()),
      );
      expect(publisher.closed, isTrue);
      expect(await CircleMcpStore.lastPublished(), DateTime.utc(2026, 12, 10));
    });
  });

  group('CircleMcpStore at-rest encryption', () {
    const keyStore = _FixedKeyStore();

    test(
      'the sync token is encrypted on write and decrypted on read',
      () async {
        SharedPreferences.setMockInitialValues({});
        await CircleMcpStore.write(
          url: ' https://circle-mcp.example ',
          token: ' sync-secret ',
          keyStore: keyStore,
        );
        final prefs = await SharedPreferences.getInstance();
        final stored = prefs.getString('circle_mcp_sync_token')!;

        expect(stored, startsWith('enc:v2:'));
        expect(stored, isNot(contains('sync-secret')));

        final settings = await CircleMcpStore.read(keyStore: keyStore);
        expect(settings.url, 'https://circle-mcp.example');
        expect(settings.token, 'sync-secret');
      },
    );

    test('legacy plaintext tokens still load', () async {
      SharedPreferences.setMockInitialValues({
        'circle_mcp_url': 'https://circle-mcp.example',
        'circle_mcp_sync_token': 'legacy-secret',
      });

      final settings = await CircleMcpStore.read(keyStore: keyStore);
      expect(settings.token, 'legacy-secret');
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('circle_mcp_sync_token')!;
      expect(stored, startsWith('enc:v2:'));
      expect(stored, isNot(contains('legacy-secret')));
    });

    test('an unreadable encrypted token is treated as missing', () async {
      SharedPreferences.setMockInitialValues({
        'circle_mcp_sync_token': 'enc:v1:bad:payload:here',
      });

      final settings = await CircleMcpStore.read(keyStore: keyStore);
      expect(settings.token, '');
      expect(settings.isConfigured, isFalse);
      expect(settings.tokenUnreadable, isTrue);
    });

    test('clearLastPublished removes only the publish marker', () async {
      SharedPreferences.setMockInitialValues({});
      await CircleMcpStore.write(
        url: 'https://circle-mcp.example',
        token: 'secret',
        keyStore: keyStore,
      );
      await CircleMcpStore.markPublished(DateTime.utc(2026, 12, 11));

      await CircleMcpStore.clearLastPublished();

      final settings = await CircleMcpStore.read(keyStore: keyStore);
      expect(settings.url, 'https://circle-mcp.example');
      expect(settings.token, 'secret');
      expect(await CircleMcpStore.lastPublished(), isNull);
    });

    test('clear removes the URL, token, and publish marker', () async {
      SharedPreferences.setMockInitialValues({});
      await CircleMcpStore.write(
        url: 'https://circle-mcp.example',
        token: 'secret',
        keyStore: keyStore,
      );
      await CircleMcpStore.markPublished(DateTime.utc(2026, 12, 11));
      await CircleMcpStore.setAppliedChangeIds({'r1'});

      await CircleMcpStore.clear();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('circle_mcp_url'), isNull);
      expect(prefs.getString('circle_mcp_sync_token'), isNull);
      expect(await CircleMcpStore.lastPublished(), isNull);
      expect(await CircleMcpStore.appliedChangeIds(), isEmpty);
    });
  });
}
