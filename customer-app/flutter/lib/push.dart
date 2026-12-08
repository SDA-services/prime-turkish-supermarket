import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'shop.dart';

/// Push messages through Firebase Cloud Messaging.
///
/// Switched on per shop with "push" in shops/<id>/shop.json (Firebase project
/// ids). Without it nothing happens here and the app keeps asking the server
/// every few seconds, as before.
class Push {
  Push._();

  static bool _ready = false;
  static StreamSubscription<String>? _refresh;
  static final StreamController<RemoteMessage> _opened = StreamController<RemoteMessage>.broadcast();
  static final StreamController<RemoteMessage> _received = StreamController<RemoteMessage>.broadcast();

  /// The phone's push address, once known.
  static String? token;

  /// A message the user tapped while the app was closed (read once at start).
  static RemoteMessage? initial;

  /// Messages the user tapped while the app was in the background.
  static Stream<RemoteMessage> get opened => _opened.stream;

  /// Messages that arrive while the app is open.
  static Stream<RemoteMessage> get received => _received.stream;

  static String get platform => Platform.isIOS ? 'ios' : 'android';

  static String get _appId => Platform.isIOS ? Shop.fcmIosAppId : Shop.fcmAndroidAppId;

  static bool get configured => Shop.fcmProjectId.isNotEmpty && Shop.fcmApiKey.isNotEmpty && Shop.fcmSenderId.isNotEmpty && _appId.isNotEmpty;

  /// Call once at app start. Never throws.
  static Future<void> init() async {
    if (_ready || !configured) {
      return;
    }
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(apiKey: Shop.fcmApiKey, appId: _appId, messagingSenderId: Shop.fcmSenderId, projectId: Shop.fcmProjectId),
      );
      final messaging = FirebaseMessaging.instance;
      // iPhone: show the banner even while the app is open.
      await messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
      FirebaseMessaging.onMessage.listen(_received.add);
      FirebaseMessaging.onMessageOpenedApp.listen(_opened.add);
      initial = await messaging.getInitialMessage();
      _ready = true;
    } on Object catch (error) {
      debugPrint('Push messages are off: $error');
    }
  }

  /// Asks for permission and hands the push address to [register] (now and
  /// whenever it changes). Returns false when push is off or not allowed.
  static Future<bool> enable(Future<void> Function(String token) register) async {
    if (!_ready) {
      return false;
    }
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return false;
      }
      if (Platform.isIOS) {
        // On iPhone the Firebase address exists only after Apple's.
        for (var i = 0; i < 10 && await messaging.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      final current = await messaging.getToken();
      if (current == null) {
        return false;
      }
      token = current;
      await register(current);
      await _refresh?.cancel();
      _refresh = messaging.onTokenRefresh.listen((next) {
        token = next;
        unawaited(register(next).catchError((Object _) {}));
      });
      return true;
    } on Object catch (error) {
      debugPrint('Push messages could not be switched on: $error');
      return false;
    }
  }

  /// After signing out: no more registering on this phone.
  static Future<void> disable() async {
    await _refresh?.cancel();
    _refresh = null;
  }
}
