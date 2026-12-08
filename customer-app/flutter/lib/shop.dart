import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The shop this app is built for (white label). One code base, one build per
/// shop: the values come from shops/<id>/shop.json, which tools/shop.mjs
/// writes into shop.defines.json for `--dart-define-from-file`.
/// Without that file the app is the demo shop.
class Shop {
  static const String id = String.fromEnvironment('SHOP_ID', defaultValue: 'demo');
  static const String name = String.fromEnvironment('SHOP_NAME', defaultValue: 'baqala Marina');
  static const String shortName = String.fromEnvironment('SHOP_SHORT_NAME', defaultValue: 'baqala');
  static const String appName = String.fromEnvironment('APP_NAME', defaultValue: 'baqala');
  static const String country = String.fromEnvironment('COUNTRY', defaultValue: 'AE');
  static const String currency = String.fromEnvironment('CURRENCY', defaultValue: 'AED');
  static const int currencyDecimals = int.fromEnvironment('CURRENCY_DECIMALS', defaultValue: 2);
  static const String storePhone = String.fromEnvironment('STORE_PHONE');
  static const String _storeLat = String.fromEnvironment('STORE_LAT', defaultValue: '25.0805');
  static const String _storeLng = String.fromEnvironment('STORE_LNG', defaultValue: '55.1403');
  static const int deliveryRadiusKm = int.fromEnvironment('DELIVERY_RADIUS_KM', defaultValue: 8);
  static const int deliveryMinutes = int.fromEnvironment('DELIVERY_MINUTES', defaultValue: 30);

  /// Customer sign-in (shops/<id>/shop.json, "login").
  static const bool loginApple = bool.fromEnvironment('LOGIN_APPLE', defaultValue: true);
  static const bool loginGoogle = bool.fromEnvironment('LOGIN_GOOGLE', defaultValue: true);
  static const String appleServicesId = String.fromEnvironment('APPLE_SERVICES_ID');
  static const String googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');
  static const String googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

  /// Weeks after which the shop deletes personal data of finished orders.
  static const int privacyWeeks = int.fromEnvironment('PRIVACY_WEEKS', defaultValue: 8);

  /// Texts of the shop ("ui.texts" in shop.json). Empty: the app's own wording.
  // Texts come URL-encoded (tools/shop.mjs): line breaks and commas in a
  // build setting can break the Android build.
  static final String welcomeTitle = Uri.decodeComponent(const String.fromEnvironment('TEXT_WELCOME_TITLE'));
  static final String welcomeText = Uri.decodeComponent(const String.fromEnvironment('TEXT_WELCOME'));
  static final String tagline = Uri.decodeComponent(const String.fromEnvironment('TEXT_TAGLINE'));

  /// Firebase project for push messages ("push" in shop.json). Empty: no push;
  /// the app asks the server every few seconds instead.
  static const String fcmProjectId = String.fromEnvironment('FCM_PROJECT_ID');
  static const String fcmSenderId = String.fromEnvironment('FCM_SENDER_ID');
  static const String fcmApiKey = String.fromEnvironment('FCM_API_KEY');
  static const String fcmAndroidAppId = String.fromEnvironment('FCM_ANDROID_APP_ID');
  static const String fcmIosAppId = String.fromEnvironment('FCM_IOS_APP_ID');

  /// Google Maps key of this app. Without it the apps show a drawn map.
  static const String mapsKey = String.fromEnvironment('MAPS_API_KEY');
  static bool get hasMaps => mapsKey.isNotEmpty;

  static double get storeLat => double.tryParse(_storeLat) ?? 25.0805;
  static double get storeLng => double.tryParse(_storeLng) ?? 55.1403;

  /// Brand colours as ARGB numbers.
  static const int primary = int.fromEnvironment('BRAND_PRIMARY', defaultValue: 0xFF0B6B3A);
  static const int primarySoft = int.fromEnvironment('BRAND_PRIMARY_SOFT', defaultValue: 0xFFE3F3E8);
  static const int heroStart = int.fromEnvironment('BRAND_HERO_START', defaultValue: 0xFF0D7040);
  static const int heroEnd = int.fromEnvironment('BRAND_HERO_END', defaultValue: 0xFF095730);
  static const int accent = int.fromEnvironment('BRAND_ACCENT', defaultValue: 0xFFC8F169);
  static const int mint = int.fromEnvironment('BRAND_MINT', defaultValue: 0xFFE4F3E9);
  static const int background = int.fromEnvironment('BRAND_BACKGROUND', defaultValue: 0xFFF4F6EF);

  /// "AED 12.50" from an amount in the smallest unit (fils, cents).
  static String money(int minor) {
    var factor = 1;
    for (var i = 0; i < currencyDecimals; i++) {
      factor *= 10;
    }
    return '$currency ${(minor / factor).toStringAsFixed(currencyDecimals)}';
  }

  /// Initials for the logo badge, e.g. "PT".
  static String get initials {
    final words = shortName.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) {
      return '?';
    }
    return words.map((w) => w[0]).take(2).join().toUpperCase();
  }

  /// Straight-line distance in km from the store, as "2.4 km".
  static String distanceFromStore(double lat, double lng) => '${distanceKm(storeLat, storeLng, lat, lng).toStringAsFixed(1)} km';

  static double distanceKm(double lat1, double lng1, double lat2, double lng2) {
    const rad = math.pi / 180;
    final a = 0.5 - math.cos((lat2 - lat1) * rad) / 2 + math.cos(lat1 * rad) * math.cos(lat2 * rad) * (1 - math.cos((lng2 - lng1) * rad)) / 2;
    return 12742 * math.asin(math.sqrt(a));
  }
}

/// Brand colours as Flutter colours.
class ShopColors {
  static const Color primary = Color(Shop.primary);
  static const Color primarySoft = Color(Shop.primarySoft);
  static const Color heroStart = Color(Shop.heroStart);
  static const Color heroEnd = Color(Shop.heroEnd);
  static const Color accent = Color(Shop.accent);
  static const Color mint = Color(Shop.mint);
  static const Color background = Color(Shop.background);
}
