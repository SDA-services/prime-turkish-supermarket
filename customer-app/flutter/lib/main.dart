import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'api.dart';
import 'cart.dart';
import 'push.dart';
import 'screens/home_shell.dart';
import 'screens/welcome_screen.dart';
import 'server.dart';
import 'shop.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Server.init();
  // Push messages, if the shop has a Firebase project (shop.json "push").
  await Push.init().timeout(const Duration(seconds: 6), onTimeout: () {});
  // The shop's real products; the sample catalogue stays when the server cannot be reached.
  await loadCatalog().timeout(const Duration(seconds: 6), onTimeout: () => false);
  // Signed in before: straight into the shop.
  await Account.instance.restore().timeout(const Duration(seconds: 6), onTimeout: () {});
  runApp(const BaqalaApp());
}

class BaqalaApp extends StatefulWidget {
  const BaqalaApp({super.key});

  @override
  State<BaqalaApp> createState() => _BaqalaAppState();
}

class _BaqalaAppState extends State<BaqalaApp> {
  final CartModel _cart = CartModel();
  final GlobalKey<ScaffoldMessengerState> _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<RemoteMessage>? _pushes;

  @override
  void initState() {
    super.initState();
    // While the app is open, a push message shows at the bottom of the screen.
    _pushes = Push.received.listen((message) {
      final text = message.notification?.body;
      if (text != null && text.isNotEmpty) {
        _messenger.currentState?.showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
      }
    });
  }

  @override
  void dispose() {
    _pushes?.cancel();
    _cart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      cart: _cart,
      child: MaterialApp(
        title: Shop.appName,
        scaffoldMessengerKey: _messenger,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brand),
          scaffoldBackgroundColor: AppColors.background,
        ),
        home: Account.instance.signedIn ? const HomeShell() : const WelcomeScreen(),
      ),
    );
  }
}
