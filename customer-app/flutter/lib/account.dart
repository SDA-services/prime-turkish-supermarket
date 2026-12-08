import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'push.dart';
import 'server.dart';
import 'shop.dart';

/// The customer's account: sign-in with Apple or Google, profile, sign-out and
/// deleting the account. The login is kept in the phone's secure storage
/// (Keychain on iPhone, Keystore on Android).
class Account extends ChangeNotifier {
  Account._();

  static final Account instance = Account._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _key = 'customer_session';
  static Future<void>? _googleReady;

  String? _token;
  Map<String, dynamic>? profile;

  String? get token => _token;
  bool get signedIn => _token != null && profile != null;
  String get name => profile?['name'] as String? ?? '';
  String get phone => profile?['phone'] as String? ?? '';
  String get email => profile?['email'] as String? ?? '';
  String get provider => profile?['provider'] as String? ?? '';
  Map<String, dynamic>? get address => profile?['address'] as Map<String, dynamic>?;

  /// Which sign-in options this build offers.
  static bool get appleAvailable => Shop.loginApple && (Platform.isIOS || Shop.appleServicesId.isNotEmpty);
  static bool get googleAvailable => Shop.loginGoogle && Shop.googleServerClientId.isNotEmpty;

  /// Signs in again with the saved login, if there is one. Call at app start.
  Future<void> restore() async {
    if (!Server.enabled) {
      return;
    }
    try {
      final saved = await _storage.read(key: _key);
      if (saved == null) {
        return;
      }
      _token = saved;
      final me = await Server.get('/v1/me', token: saved);
      profile = me['customer'] as Map<String, dynamic>;
      notifyListeners();
      _enablePush();
    } on ServerException catch (error) {
      if (error.status == 401) {
        await _forget();
      }
    } on Object {
      // Storage not available: the customer signs in again.
    }
  }

  Future<void> _accept(Map<String, dynamic> result) async {
    _token = result['token'] as String;
    profile = result['customer'] as Map<String, dynamic>;
    try {
      await _storage.write(key: _key, value: _token);
    } on Object {
      // Stays signed in until the app closes.
    }
    notifyListeners();
    _enablePush();
  }

  /// Push messages about the customer's orders go to this phone.
  void _enablePush() {
    final token = _token;
    if (token == null) {
      return;
    }
    unawaited(Push.enable((push) async {
      await Server.post('/v1/me/push', {'token': push, 'platform': Push.platform}, token);
    }));
  }

  Future<void> _forget() async {
    _token = null;
    profile = null;
    try {
      await _storage.delete(key: _key);
    } on Object {
      // Nothing stored.
    }
    notifyListeners();
  }

  /// Sign in with Apple. Returns false when the customer cancelled.
  Future<bool> signInWithApple() async {
    final rawNonce = _nonce();
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.email, AppleIDAuthorizationScopes.fullName],
        nonce: sha256.convert(utf8.encode(rawNonce)).toString(),
        // On Android Apple's login runs in the browser and returns through the shop's server.
        webAuthenticationOptions: Platform.isIOS
            ? null
            : WebAuthenticationOptions(clientId: Shop.appleServicesId, redirectUri: Uri.parse('${Server.url}/v1/auth/apple/callback')),
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) {
        return false;
      }
      throw ServerException('Sign in with Apple did not work: ${error.message}');
    }
    final identityToken = credential.identityToken;
    if (identityToken == null) {
      throw const ServerException('Apple did not confirm the sign-in. Please try again.');
    }
    await _accept(await Server.post('/v1/auth/apple', {
      'identityToken': identityToken,
      'nonce': rawNonce,
      'authorizationCode': credential.authorizationCode,
      if (credential.givenName != null) 'givenName': credential.givenName,
      if (credential.familyName != null) 'familyName': credential.familyName,
    }));
    return true;
  }

  /// Sign in with Google. Returns false when the customer cancelled.
  Future<bool> signInWithGoogle() async {
    final google = GoogleSignIn.instance;
    _googleReady ??= google.initialize(
      clientId: Platform.isIOS && Shop.googleIosClientId.isNotEmpty ? Shop.googleIosClientId : null,
      serverClientId: Shop.googleServerClientId,
    );
    await _googleReady;
    final GoogleSignInAccount user;
    try {
      user = await google.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        return false;
      }
      throw ServerException('Sign in with Google did not work (${error.code.name}).');
    }
    final idToken = user.authentication.idToken;
    if (idToken == null) {
      throw const ServerException('Google did not confirm the sign-in. Please try again.');
    }
    await _accept(await Server.post('/v1/auth/google', {'idToken': idToken}));
    return true;
  }

  /// Demo sign-in, only on a demo server (npm run demo).
  Future<void> signInDemo(String name) async {
    await _accept(await Server.post('/v1/auth/demo', {'name': name, 'device': _nonce().substring(0, 24)}));
  }

  Future<void> updateProfile({String? name, String? phone}) async {
    final result = await Server.patch('/v1/me', {if (name != null) 'name': name, if (phone != null) 'phone': phone}, token: _token);
    profile = result['customer'] as Map<String, dynamic>;
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>> orders() async {
    final result = await Server.get('/v1/me/orders', token: _token);
    return (result['orders'] as List<dynamic>).cast<Map<String, dynamic>>();
  }

  Future<void> signOut() async {
    final token = _token;
    if (token != null) {
      try {
        await Server.post('/v1/me/logout', {if (Push.token != null) 'pushToken': Push.token}, token);
      } on ServerException {
        // Signed out on this phone anyway.
      }
    }
    if (provider == 'google') {
      try {
        await GoogleSignIn.instance.signOut();
      } on Object {
        // Not signed in with Google on this phone.
      }
    }
    await Push.disable();
    await _forget();
  }

  /// Deletes the account and all personal data on the server for good.
  Future<void> deleteAccount() async {
    await Server.send('DELETE', '/v1/me', token: _token);
    await Push.disable();
    if (provider == 'google') {
      try {
        await GoogleSignIn.instance.disconnect();
      } on Object {
        // Already gone.
      }
    }
    await _forget();
  }

  static String _nonce([int length = 32]) {
    const chars = '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';
    final random = Random.secure();
    return List.generate(length, (_) => chars[random.nextInt(chars.length)]).join();
  }
}
