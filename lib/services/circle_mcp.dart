import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/person.dart';

const String defaultCircleMcpUrl = 'https://circle-mcp.yilongwang05.workers.dev';

class CircleMcpSettings {
  const CircleMcpSettings({required this.url, required this.token});

  final String url;
  final String token;

  bool get isConfigured => url.trim().isNotEmpty && token.trim().isNotEmpty;
}

class CircleMcpStore {
  const CircleMcpStore._();

  static const _urlKey = 'circle_mcp_url';
  static const _tokenKey = 'circle_mcp_sync_token';
  static const _lastPublishedKey = 'circle_mcp_last_published';

  static Future<CircleMcpSettings> read() async {
    final prefs = await SharedPreferences.getInstance();
    return CircleMcpSettings(
      url: prefs.getString(_urlKey) ?? defaultCircleMcpUrl,
      token: prefs.getString(_tokenKey) ?? '',
    );
  }

  static Future<void> write({required String url, required String token}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlKey, url.trim());
    await prefs.setString(_tokenKey, token.trim());
  }

  static Future<DateTime?> lastPublished() async {
    final raw = (await SharedPreferences.getInstance()).getString(_lastPublishedKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  static Future<void> markPublished(DateTime at) async {
    await (await SharedPreferences.getInstance())
        .setString(_lastPublishedKey, at.toUtc().toIso8601String());
  }
}

class CircleMcpPublishResult {
  const CircleMcpPublishResult({required this.people, required this.publishedAt});

  final int people;
  final DateTime publishedAt;
}

/// Publishes one whole snapshot to the Worker's token-protected `/sync`
/// endpoint. Read-only MCP clients then read that snapshot; the token never
/// gives them a way to change Circle.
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

  Future<CircleMcpPublishResult> publish({
    required CircleMcpSettings settings,
    required List<Person> people,
  }) async {
    if (!settings.isConfigured) {
      throw const FormatException('Add the MCP URL and sync token first.');
    }
    final base = CircleMcpPublisher.normalizeBaseUrl(settings.url);
    final uri = Uri.tryParse('$base/sync');
    if (uri == null || !(uri.scheme == 'https' || uri.scheme == 'http')) {
      throw const FormatException('The MCP URL must start with https://');
    }
    final response = await _client.post(
      uri,
      headers: {
        'authorization': 'Bearer ${settings.token.trim()}',
        'content-type': 'application/json',
      },
      body: jsonEncode({
        'people': [for (final person in people) person.toJson()],
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? message;
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map && decoded['error'] is String) message = decoded['error'] as String;
      } catch (_) {
        // The status is enough when the Worker's body is not JSON.
      }
      throw Exception(message ?? 'The MCP server answered ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body);
    final count = decoded is Map && decoded['people'] is int ? decoded['people'] as int : people.length;
    final at = DateTime.tryParse(decoded is Map && decoded['updatedAt'] is String ? decoded['updatedAt'] as String : '') ?? DateTime.now().toUtc();
    return CircleMcpPublishResult(people: count, publishedAt: at);
  }

  void close() => _client.close();
}
