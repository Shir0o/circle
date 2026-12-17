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

  /// Remove the saved MCP endpoint, sync token, and publish timestamp.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_urlKey);
    await prefs.remove(_tokenKey);
    await prefs.remove(_lastPublishedKey);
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

/// Publishes one whole snapshot to the Worker's token-protected `/sync`
/// endpoint and fetches/acknowledges MCP write requests. The sync token never
/// gives an MCP client a way to change Circle; the app applies changes.
class CircleMcpPublisher {
  CircleMcpPublisher({http.Client? client}) : _client = client ?? http.Client();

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
      throw const FormatException('Add the MCP URL and sync token first.');
    }
    final base = normalizeBaseUrl(settings.url);
    final uri = Uri.tryParse('$base$path');
    if (uri == null || uri.scheme != 'https') {
      throw const FormatException('The MCP URL must start with https://');
    }
    return uri;
  }

  Map<String, String> _headers(CircleMcpSettings settings) => {
    'authorization': 'Bearer ${settings.token.trim()}',
    'content-type': 'application/json',
  };

  Future<CircleMcpPublishResult> publish({
    required CircleMcpSettings settings,
    required List<Person> people,
  }) async {
    final uri = _endpoint(settings, '/sync');
    final response = await _client.post(
      uri,
      headers: _headers(settings),
      body: jsonEncode({
        'people': [for (final person in people) person.toJson()],
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        _message(response) ?? 'The MCP server answered ${response.statusCode}.',
      );
    }
    final decoded = jsonDecode(response.body);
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

  Future<List<CircleMcpChange>> fetchChanges(CircleMcpSettings settings) async {
    final response = await _client.get(
      _endpoint(settings, '/changes'),
      headers: _headers(settings),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        _message(response) ?? 'The MCP server answered ${response.statusCode}.',
      );
    }
    final decoded = jsonDecode(response.body);
    final raw = decoded is Map ? decoded['requests'] : null;
    if (raw is! List) return const [];
    return [
      for (final item in raw)
        if (item is Map)
          CircleMcpChange.fromJson(Map<String, dynamic>.from(item)),
    ].where((change) => change.id.isNotEmpty && change.op.isNotEmpty).toList();
  }

  Future<int> ackChanges(
    CircleMcpSettings settings,
    Iterable<String> ids,
  ) async {
    final body = ids.where((id) => id.isNotEmpty).toList();
    if (body.isEmpty) return 0;
    final response = await _client.post(
      _endpoint(settings, '/changes/ack'),
      headers: _headers(settings),
      body: jsonEncode({'ids': body}),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        _message(response) ?? 'The MCP server answered ${response.statusCode}.',
      );
    }
    final decoded = jsonDecode(response.body);
    return decoded is Map && decoded['removed'] is int
        ? decoded['removed'] as int
        : 0;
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
