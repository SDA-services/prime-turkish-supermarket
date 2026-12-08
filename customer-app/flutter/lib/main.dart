import 'package:material_ui/material_ui.dart';

import 'account.dart';
import 'api.dart';
import 'cart.dart';
import 'screens/home_shell.dart';
import 'screens/welcome_screen.dart';
import 'server.dart';
import 'shop.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Server.init();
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

  @override
  void dispose() {
    _cart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      cart: _cart,
      child: MaterialApp(
        title: Shop.appName,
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
