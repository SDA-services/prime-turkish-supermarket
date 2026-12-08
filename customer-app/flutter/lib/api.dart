import 'account.dart';
import 'models.dart';
import 'server.dart';

export 'server.dart' show ServerException;

/// Connection to the shop's server for the customer app.
///
/// The address comes from the build (`API_URL`) or from the server settings in
/// the app (long press on the logo of the welcome screen). Without an address
/// the app runs as a demo with sample data and nothing is sent.
class Api {
  /// Apple Pay merchant ID from the shop's Apple developer account, for example
  /// `merchant.ae.baqala`. Without it the payment sheet offers no Apple Pay.
  static const String appleMerchantId = String.fromEnvironment('APPLE_MERCHANT_ID');

  /// Shows the test-card hint at checkout. Set to false for the live app.
  static const bool testPayments = bool.fromEnvironment('TEST_PAYMENTS', defaultValue: true);

  static bool get enabled => Server.enabled;

  // The customer's login goes with every call (orders need it).
  static Future<Map<String, dynamic>> post(String path, Map<String, dynamic> body, {String? trackingToken}) {
    return Server.post(path, body, Account.instance.token, trackingToken == null ? null : {'x-tracking-token': trackingToken});
  }

  static Future<Map<String, dynamic>> get(String path, {String? trackingToken}) {
    return Server.get(path, token: Account.instance.token, headers: trackingToken == null ? null : {'x-tracking-token': trackingToken});
  }
}

/// Errors from the server, under the name the screens already use.
typedef ApiException = ServerException;

/// Loads the shop's products from the server. Keeps the sample catalogue when
/// there is no server or it cannot be reached.
Future<bool> loadCatalog() async {
  if (!Server.enabled) {
    return false;
  }
  try {
    Catalog.loadFrom(await Server.get('/v1/catalog'));
    return true;
  } on ServerException {
    return false;
  }
}
