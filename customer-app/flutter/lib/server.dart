import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Connection to the shop's server.
///
/// The address comes from the build (`API_URL` in shop.defines.json). For a
/// demonstration it can be changed in the app (server settings), e.g. to
/// http://192.168.1.20:8787 for a server on a PC in the same Wi-Fi.
/// Without any address the app runs with sample data and sends nothing.
class Server {
  static const String builtIn = String.fromEnvironment('API_URL');
  static const String _key = 'server_url';

  static String _url = builtIn;
  static SharedPreferences? _prefs;

  static String get url => _url;
  static bool get enabled => _url.isNotEmpty;
  static SharedPreferences? get prefs => _prefs;

  /// Reads a saved address. Call once before the app starts.
  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final saved = _prefs?.getString(_key);
      if (saved != null && saved.isNotEmpty) {
        _url = saved;
      }
    } on Object {
      // Without storage the built-in address is used.
    }
  }

  /// Saves a new address; an empty text goes back to the built-in one.
  /// Returns an error text, or null when the address is fine.
  static Future<String?> change(String value) async {
    var text = value.trim();
    if (text.isNotEmpty && !text.startsWith('http://') && !text.startsWith('https://')) {
      text = 'http://$text';
    }
    while (text.endsWith('/')) {
      text = text.substring(0, text.length - 1);
    }
    if (text.isNotEmpty) {
      final uri = Uri.tryParse(text);
      if (uri == null || uri.host.isEmpty) {
        return 'This is not a valid address.';
      }
      try {
        await send('GET', '/v1/health', base: text);
      } on ServerException catch (error) {
        return 'No answer from $text: ${error.message}';
      }
    }
    _url = text.isEmpty ? builtIn : text;
    if (text.isEmpty) {
      await _prefs?.remove(_key);
    } else {
      await _prefs?.setString(_key, text);
    }
    return null;
  }

  static Future<Map<String, dynamic>> get(String path, {String? token, Map<String, String>? headers}) =>
      send('GET', path, token: token, headers: headers);

  static Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body, String? token, Map<String, String>? headers]) =>
      send('POST', path, body: body ?? <String, dynamic>{}, token: token, headers: headers);

  static Future<Map<String, dynamic>> patch(String path, Map<String, dynamic> body, {String? token}) => send('PATCH', path, body: body, token: token);

  static Future<Map<String, dynamic>> send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    String? token,
    Map<String, String>? headers,
    String? base,
  }) async {
    final root = base ?? _url;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.openUrl(method, Uri.parse('$root$path'));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      headers?.forEach((name, value) => request.headers.set(name, value));
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(const Duration(seconds: 30));
      final text = await response.transform(utf8.decoder).join();
      final Object? decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
      final data = decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
      if (response.statusCode >= 400) {
        final error = data['error'];
        final message = error is Map<String, dynamic> ? error['message'] as String? : null;
        final code = error is Map<String, dynamic> ? error['code'] as String? : null;
        throw ServerException(message ?? 'The shop could not handle the request (${response.statusCode}).', code: code, status: response.statusCode);
      }
      return data;
    } on SocketException {
      throw const ServerException('No connection to the shop. Check your internet and try again.');
    } on HandshakeException {
      throw const ServerException('The secure connection to the shop failed.');
    } on TimeoutException {
      throw const ServerException('The shop did not answer in time. Please try again.');
    } on FormatException {
      throw const ServerException('The shop sent an answer the app could not read.');
    } finally {
      client.close();
    }
  }
}

class ServerException implements Exception {
  const ServerException(this.message, {this.code, this.status});

  final String message;
  final String? code;
  final int? status;

  @override
  String toString() => message;
}
