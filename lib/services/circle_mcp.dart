import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/person.dart';
import 'circle_crypto.dart';

/// The MCP server URL to prefill, injected at build time with
/// `--dart-define=CIRCLE_MCP_URL=https://...` so it stays out of this public
/// repo. Empty when not defined: the app then publishes nowhere until a URL is
/// entered in Settings.
const String defaultCircleMcpUrl = String.fromEnvironment('CIRCLE_MCP_URL');

/// Placeholder shown in the empty URL field when no default is built in.
const String circleMcpUrlHint = defaultCircleMcpUrl == ''
    ? 'https://circle-mcp.<subdomain>.workers.dev'
    : defaultCircleMcpUrl;

class CircleMcpSettings {
  const CircleMcpSettings({
    required this.url,
    required this.token,
    this.tokenUnreadable = false,
  });

  final String url;
  final String token;

  /// A token is saved but no key on this device opens it (for example after
  /// Start fresh made a new key). It has to be entered again.
  final bool tokenUnreadable;

  bool get isConfigured => url.trim().isNotEmpty && token.trim().isNotEmpty;
}

class CircleMcpStore {
  const CircleMcpStore._();

  static const _urlKey = 'circle_mcp_url';
  static const _tokenKey = 'circle_mcp_sync_token';
  static const _lastPublishedKey = 'circle_mcp_last_published';
  static const _appliedKey = 'circle_mcp_applied_changes';

  static Future<CircleMcpSettings> read({CircleKeyStore? keyStore}) async {
    final prefs = await SharedPreferences.getInstance();
    final url = prefs.getString(_urlKey) ?? defaultCircleMcpUrl;
    if (url.trim().isEmpty) {
      debugPrint(
        'Circle MCP: no server URL (no CIRCLE_MCP_URL build define and none '
        'saved); publishing is off until one is entered in Settings.',
      );
    }
    final stored = prefs.getString(_tokenKey) ?? '';
    final keys = keyStore ?? SecureCircleKeyStore.instance;
    var token = stored;
    var unreadable = false;
    if (CircleCrypto.isEncrypted(stored)) {
      try {
        token = await CircleCrypto.decrypt(stored, await keys.keyFor(stored));
      } on Object catch (error) {
        // Treated as not set; entering the token again replaces it.
        debugPrint('Circle MCP: could not read the saved sync token ($error)');
        token = '';
        unreadable = true;
      }
    } else if (stored.isNotEmpty) {
      // Legacy plaintext token: replace it with an encrypted copy once that
      // copy is known to decrypt. On failure the plaintext stays for a retry.
      try {
        final key = await keys.keyForWriting();
        final encrypted = await CircleCrypto.encrypt(stored, key);
        if (await CircleCrypto.decrypt(encrypted, key) != stored) {
          throw StateError('the encrypted token did not match');
        }
        await prefs.setString(_tokenKey, encrypted);
      } on Object catch (error) {
        debugPrint('Circle MCP: could not encrypt the sync token yet ($error)');
      }
    }
    return CircleMcpSettings(
      url: url,
      token: token,
      tokenUnreadable: unreadable,
    );
  }

  static Future<void> write({
    required String url,
    required String token,
    CircleKeyStore? keyStore,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlKey, url.trim());
    final trimmed = token.trim();
    if (trimmed.isEmpty) {
      await prefs.setString(_tokenKey, '');
      return;
    }
    final encrypted = await CircleCrypto.encrypt(
      trimmed,
      await (keyStore ?? SecureCircleKeyStore.instance).keyForWriting(),
    );
    await prefs.setString(_tokenKey, encrypted);
  }

  static Future<DateTime?> lastPublished() async {
    final raw = (await SharedPreferences.getInstance()).getString(
      _lastPublishedKey,
    );
    return raw == null ? null : DateTime.tryParse(raw);
  }

  static Future<void> markPublished(DateTime at) async {
    await (await SharedPreferences.getInstance()).setString(
      _lastPublishedKey,
      at.toUtc().toIso8601String(),
    );
  }

  /// Forget the local last-published timestamp, for example after the
  /// published cloud copy was deleted.
  static Future<void> clearLastPublished() async {
    await (await SharedPreferences.getInstance()).remove(_lastPublishedKey);
  }

  /// Ids of the queued changes last applied on this device. The Worker may
  /// still list them when it never got the acknowledgement.
  static Future<Set<String>> appliedChangeIds() async {
    final prefs = await SharedPreferences.getInstance();
    return {...?prefs.getStringList(_appliedKey)};
  }

  static Future<void> setAppliedChangeIds(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_appliedKey, ids.toList());
  }

  /// Remove the saved MCP endpoint, sync token, publish timestamp, and
  /// applied change ids.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_urlKey);
    await prefs.remove(_tokenKey);
    await prefs.remove(_lastPublishedKey);
    await prefs.remove(_appliedKey);
  }
}

class CircleMcpChange {
  const CircleMcpChange({
    required this.id,
    required this.op,
    this.personId,
    this.person,
    this.changes,
  });

  final String id;
  final String op;
  final int? personId;
  final Map<String, dynamic>? person;
  final Map<String, dynamic>? changes;

  factory CircleMcpChange.fromJson(Map<String, dynamic> json) {
    final person = json['person'];
    final changes = json['changes'];
    return CircleMcpChange(
      id: json['id'] is String ? json['id'] as String : '',
      op: json['op'] is String ? json['op'] as String : '',
      personId: json['personId'] is int ? json['personId'] as int : null,
      person: person is Map ? Map<String, dynamic>.from(person) : null,
      changes: changes is Map ? Map<String, dynamic>.from(changes) : null,
    );
  }
}

class CircleMcpPublishResult {
  const CircleMcpPublishResult({
    required this.people,
    required this.publishedAt,
  });

  final int people;
  final DateTime publishedAt;
}

/// A sync problem whose [message] is written for the person using the app.
/// Any other error may hold a web address or the token: never show those.
class CircleMcpException implements Exception {
  const CircleMcpException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Publishes one whole snapshot to the Worker's token-protected `/sync`
/// endpoint and fetches/acknowledges MCP write requests. The sync token never
/// gives an MCP client a way to change Circle; the app applies changes.
class CircleMcpPublisher {
  CircleMcpPublisher({
    http.Client? client,
    this.retryDelays = const [Duration(seconds: 2), Duration(seconds: 4)],
  }) : _client = client ?? http.Client();

  /// How long to wait before each new try when the connection drops. Kept
  /// few, and over a second apart: every /sync is a KV write, and KV takes
  /// one write per second to a key and 1,000 a day on the free plan.
  final List<Duration> retryDelays;

  /// Accept the base URL and the connection URL (with `/mcp`) alike, so a
  /// person can paste whichever the MCP client shows them.
  static String normalizeBaseUrl(String raw) {
    var value = raw.trim().replaceFirst(RegExp(r'/+$'), '');
    if (value.endsWith('/mcp')) value = value.substring(0, value.length - 4);
    return value;
  }

  final http.Client _client;

  Uri _endpoint(CircleMcpSettings settings, String path) {
    if (!settings.isConfigured) {
      throw const CircleMcpException('Add the MCP URL and sync token first.');
    }
    final base = normalizeBaseUrl(settings.url);
    final uri = Uri.tryParse('$base$path');
    if (uri == null || uri.scheme != 'https') {
      throw const CircleMcpException('The MCP URL must start with https://');
    }
    return uri;
  }

  Map<String, String> _headers(CircleMcpSettings settings) => {
    'authorization': 'Bearer ${settings.token.trim()}',
    'content-type': 'application/json',
  };

  /// Runs [send], and again if the connection drops before an answer. The
  /// Worker may have handled a try whose answer was lost, so [send] must be
  /// safe to repeat; `again` is true from the second try on.
  Future<T> _retrying<T>(Future<T> Function(bool again) send) async {
    for (var tries = 0; ; tries++) {
      try {
        return await send(tries > 0);
      } on CircleMcpException {
        rethrow;
      } on FormatException {
        // A token that cannot be sent as a header; trying again won't help.
        rethrow;
      } on Exception catch (error) {
        debugPrint('Circle MCP: no answer (${error.runtimeType})');
        if (tries == retryDelays.length) {
          throw const CircleMcpException(
            'Could not reach the MCP server. Check your internet connection '
            'and try again.',
          );
        }
        await Future<void>.delayed(retryDelays[tries]);
      }
    }
  }

  /// Sends the whole snapshot. Repeating it writes the same snapshot again.
  Future<CircleMcpPublishResult> publish({
    required CircleMcpSettings settings,
    required List<Person> people,
  }) async {
    final uri = _endpoint(settings, '/sync');
    final body = jsonEncode({
      'people': [for (final person in people) person.toJson()],
    });
    final response = await _retrying(
      (_) => _client.post(uri, headers: _headers(settings), body: body),
    );
    final decoded = _decode(response);
    final count = decoded is Map && decoded['people'] is int
        ? decoded['people'] as int
        : people.length;
    final at =
        DateTime.tryParse(
          decoded is Map && decoded['updatedAt'] is String
              ? decoded['updatedAt'] as String
              : '',
        ) ??
        DateTime.now().toUtc();
    return CircleMcpPublishResult(people: count, publishedAt: at);
  }

  Future<List<CircleMcpChange>> fetchChanges(CircleMcpSettings settings) =>
      _retrying((_) => _fetchChanges(settings));

  Future<List<CircleMcpChange>> _fetchChanges(
    CircleMcpSettings settings,
  ) async {
    final response = await _client.get(
      _endpoint(settings, '/changes'),
      headers: _headers(settings),
    );
    final decoded = _decode(response);
    final raw = decoded is Map ? decoded['requests'] : null;
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          CircleMcpChange.fromJson(Map<String, dynamic>.from(item)),
    ].where((change) => change.id.isNotEmpty && change.op.isNotEmpty).toList();
  }

  /// Removes applied changes from the queue. After a dropped connection the
  /// queue is read first, so ids the Worker already removed are not sent
  /// again: each acknowledgement rewrites the whole queue.
  Future<int> ackChanges(
    CircleMcpSettings settings,
    Iterable<String> ids,
  ) async {
    var left = ids.where((id) => id.isNotEmpty).toList();
    if (left.isEmpty) return 0;
    return _retrying((again) async {
      if (again) {
        final queued = {
          for (final change in await _fetchChanges(settings)) change.id,
        };
        left = left.where(queued.contains).toList();
        if (left.isEmpty) return 0;
      }
      final response = await _client.post(
        _endpoint(settings, '/changes/ack'),
        headers: _headers(settings),
        body: jsonEncode({'ids': left}),
      );
      final decoded = _decode(response);
      return decoded is Map && decoded['removed'] is int
          ? decoded['removed'] as int
          : 0;
    });
  }

  /// Deletes the published cloud copy and the queued changes on the Worker and
  /// revokes every AI app grant. Safe to repeat. Returns how many grants were
  /// revoked.
  Future<int> eraseRemote(CircleMcpSettings settings) =>
      _retrying((_) => _eraseRemote(settings));

  Future<int> _eraseRemote(CircleMcpSettings settings) async {
    final response = await _client.post(
      _endpoint(settings, '/erase'),
      headers: _headers(settings),
    );
    final decoded = _decode(response);
    return decoded is Map && decoded['revoked'] is int
        ? decoded['revoked'] as int
        : 0;
  }

  Object? _decode(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CircleMcpException(
        _message(response) ?? 'The MCP server answered ${response.statusCode}.',
      );
    }
    try {
      return jsonDecode(response.body);
    } on FormatException {
      // For example the sign-in page of a public Wi-Fi network.
      throw const CircleMcpException(
        'Got an unexpected answer from the MCP server. Check the URL and your '
        'internet connection, then try again.',
      );
    }
  }

  String? _message(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] is String) {
        return decoded['error'] as String;
      }
    } catch (_) {
      // The status is enough when the Worker's body is not JSON.
    }
    return null;
  }

  void close() => _client.close();
}

/// Republishes [people] to the saved MCP server when sync is set up and a
/// snapshot was already published from this device. Returns null when nothing
/// is configured or nothing was published. The connection is closed on return,
/// including when the publish fails.
Future<CircleMcpPublishResult?> republishPublishedSnapshot(
  List<Person> people, {
  CircleMcpPublisher Function()? createPublisher,
}) async {
  final settings = await CircleMcpStore.read();
  if (!settings.isConfigured) return null;
  if (await CircleMcpStore.lastPublished() == null) return null;
  final publisher = (createPublisher ?? CircleMcpPublisher.new)();
  try {
    final result = await publisher.publish(settings: settings, people: people);
    await CircleMcpStore.markPublished(result.publishedAt);
    return result;
  } finally {
    publisher.close();
  }
}
