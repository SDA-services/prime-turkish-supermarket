import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../theme.dart';
import '../widgets/shop_images.dart';
import 'address_screen.dart';
import 'product_screen.dart';
import 'shop_screen.dart';
import 'tracking_screen.dart';
import 'welcome_screen.dart';

/// The four tabs of the app: Shop, Saved, Orders, Account.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: DarkStatusIcons(
        child: IndexedStack(
          index: _tab,
          children: const [
            ShopScreen(),
            SavedScreen(),
            TrackingScreen(showBack: false),
            AccountScreen(),
          ],
        ),
      ),
      bottomNavigationBar: _TabBar(index: _tab, onChanged: (index) => setState(() => _tab = index)),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const List<String> _labels = ['Shop', 'Saved', 'Orders', 'Account'];
  static const List<String> _icons = ['shop', 'heart', 'box', 'user'];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.white,
        border: Border(top: BorderSide(color: AppColors.separator)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (var i = 0; i < _labels.length; i++)
                Expanded(
                  child: Pressable(
                    onTap: () => onChanged(i),
                    label: _labels[i],
                    selected: i == index,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 56,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: i == index ? AppColors.brandSoft : const Color(0x00FFFFFF),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: AppIcon(_icons[i], size: 24, color: i == index ? AppColors.brand : AppColors.secondary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _labels[i],
                          style: body(11, color: i == index ? AppColors.brand : AppColors.secondary, weight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Products the customer marked with the heart.
class SavedScreen extends StatelessWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final saved = AppScope.of(context).savedProducts;
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Text('Saved', style: display(34)),
          const SizedBox(height: 12),
          if (saved.isEmpty)
            SectionCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  const AppIcon('heart', size: 32, color: AppColors.brand),
                  const SizedBox(height: 10),
                  Text('Nothing saved yet', style: body(17, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    'Tap the heart on a product to find it here next time.',
                    textAlign: TextAlign.center,
                    style: body(15, color: AppColors.secondary),
                  ),
                ],
              ),
            ),
          for (final product in saved)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SectionCard(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Row(
                  children: [
                    Pressable(
                      onTap: () => open<String>(context, ProductScreen(product: product)),
                      label: 'View ${product.name}',
                      child: ProductImage(product, width: 64, height: 64),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(product.name, style: body(16, weight: FontWeight.w600)),
                          Text(product.unit, style: body(13, color: AppColors.secondary)),
                          Text(aed(product.price), style: body(16, weight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    SaveButton(product: product),
                    AddControl(product: product),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Account tab. Only a starting point: sign-in and three placeholder rows.
class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Text('Account', style: display(34)),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('You are browsing as a guest', style: body(17, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('Sign in to save your address and follow your orders.', style: body(15, color: AppColors.secondary)),
                const SizedBox(height: 14),
                PrimaryButton(
                  label: 'Sign In or Create Account',
                  onTap: () {
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
                      (route) => false,
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              children: [
                OptionRow(icon: 'pin', caption: 'Addresses', value: '${AppScope.of(context).addressLabel} · ${AppScope.of(context).addressShort}', onTap: () => open<void>(context, const AddressScreen())),
                const ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity)),
                OptionRow(icon: 'card', caption: 'Payment', value: 'Add a card', onTap: () {}),
                const ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity)),
                OptionRow(icon: 'headset', caption: 'Help', value: 'Contact Support', onTap: () {}),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
