import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'cart.dart';
import 'screens/welcome_screen.dart';
import 'theme.dart';

void main() {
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
        title: 'baqala',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: AppColors.brand),
          scaffoldBackgroundColor: AppColors.background,
        ),
        home: const WelcomeScreen(),
      ),
    );
  }
}
