import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Connection to the shop's server.
///
/// The address comes from the build: `--dart-define=API_URL=https://...`.
/// Without it the app runs as a demo with sample data and nothing is sent.
class Api {
  static const String baseUrl = String.fromEnvironment('API_URL');

  /// Apple Pay merchant ID from the shop's Apple developer account, for example
  /// `merchant.ae.baqala`. Without it the payment sheet offers no Apple Pay.
  static const String appleMerchantId = String.fromEnvironment('APPLE_MERCHANT_ID');

  /// Shows the test-card hint at checkout. Set to false for the live app.
  static const bool testPayments = bool.fromEnvironment('TEST_PAYMENTS', defaultValue: true);

  static bool get enabled => baseUrl.isNotEmpty;

  static Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body, {String? trackingToken}) {
    return _send('POST', path, body: body, trackingToken: trackingToken);
  }

  static Future<Map<String, dynamic>> get(String path, {String? trackingToken}) {
    return _send('GET', path, trackingToken: trackingToken);
  }

  static Future<Map<String, dynamic>> _send(String method, String path, {Map<String, dynamic>? body, String? trackingToken}) async {
    final base = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.openUrl(method, Uri.parse('$base$path'));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (trackingToken != null) {
        request.headers.set('x-tracking-token', trackingToken);
      }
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
        throw ApiException(message ?? 'The shop could not handle the request (${response.statusCode}).', code: code);
      }
      return data;
    } on SocketException {
      throw const ApiException('No connection to the shop. Check your internet and try again.');
    } on TimeoutException {
      throw const ApiException('The shop did not answer in time. Please try again.');
    } on FormatException {
      throw const ApiException('The shop sent an answer the app could not read.');
    } finally {
      client.close();
    }
  }
}

class ApiException implements Exception {
  const ApiException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}
