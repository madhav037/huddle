import 'dart:convert';

import 'package:http/http.dart' as http;

const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:3000');

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override
  String toString() => message;
}

/// Thin JSON client for docs/api.md. Feature code calls get/post/patch/delete
/// with a path like '/events?from=...'. Throws [ApiException] on non-2xx.
class Api {
  Api._();
  static final instance = Api._();

  String? token;

  /// Called on 401 so the session can log out.
  void Function()? onUnauthorized;

  // Render free tier can take ~50 s to wake up.
  static const _timeout = Duration(seconds: 90);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Uri _uri(String path) => Uri.parse('$apiUrl$path');

  Future<dynamic> get(String path) => _send(http.get(_uri(path), headers: _headers));

  Future<dynamic> post(String path, [Object? body]) =>
      _send(http.post(_uri(path), headers: _headers, body: jsonEncode(body ?? {})));

  Future<dynamic> patch(String path, [Object? body]) =>
      _send(http.patch(_uri(path), headers: _headers, body: jsonEncode(body ?? {})));

  Future<dynamic> delete(String path, [Object? body]) =>
      _send(http.delete(_uri(path), headers: _headers, body: body == null ? null : jsonEncode(body)));

  Future<dynamic> _send(Future<http.Response> req) async {
    final sentWith = token;
    final http.Response res;
    try {
      res = await req.timeout(_timeout);
    } on Exception {
      throw ApiException(0, "Can't reach the server. Check your connection and try again.");
    }
    dynamic decoded;
    try {
      decoded = res.body.isEmpty ? null : jsonDecode(res.body);
    } on FormatException {
      decoded = null; // e.g. Render's HTML page while the server wakes up
      if (res.statusCode < 300) throw ApiException(res.statusCode, 'The server sent a bad response. Try again.');
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return decoded;
    // A late reply to a request sent with an older token must not end the current session.
    if (res.statusCode == 401 && token != null && token == sentWith) onUnauthorized?.call();
    final msg = decoded is Map && decoded['error'] is String ? decoded['error'] as String : 'Something went wrong (${res.statusCode})';
    throw ApiException(res.statusCode, msg);
  }
}
