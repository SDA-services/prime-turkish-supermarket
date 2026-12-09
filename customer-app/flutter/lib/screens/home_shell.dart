import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../cart.dart';
import '../server.dart';
import '../shop.dart';
import '../theme.dart';
import '../widgets/shop_images.dart';
import 'address_screen.dart';
import 'invoice_screen.dart';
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

/// Account tab: who is signed in, phone, address, past orders, signing out
/// and deleting the account (with all personal data on the server).
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  List<Map<String, dynamic>>? _orders;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Account.instance.addListener(_changed);
    _loadOrders();
  }

  @override
  void dispose() {
    Account.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) {
      setState(() {});
      _loadOrders();
    }
  }

  Future<void> _loadOrders() async {
    if (!Account.instance.signedIn || _loading) {
      return;
    }
    _loading = true;
    try {
      final list = await Account.instance.orders();
      if (mounted) {
        setState(() => _orders = list);
      }
    } on ServerException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      _loading = false;
    }
  }

  void _toWelcome() {
    Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()), (route) => false);
  }

  Future<void> _editPhone() async {
    final controller = TextEditingController(text: Account.instance.phone);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Mobile number'),
        content: TextField(controller: controller, keyboardType: TextInputType.phone, autofocus: true, decoration: const InputDecoration(hintText: '+971 50 123 4567')),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (value == null) {
      return;
    }
    try {
      await Account.instance.updateProfile(phone: value);
    } on ServerException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    }
  }

  Future<void> _signOut() async {
    await Account.instance.signOut();
    if (mounted) {
      _toWelcome();
    }
  }

  Future<void> _delete() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Text(
          'Your account, your name, phone number, address and the chats of your orders are deleted from ${Shop.name} for good. '
          'This cannot be undone. Amounts of past orders stay for the shop\'s bookkeeping, without your name.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Keep Account')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete for Good'),
          ),
        ],
      ),
    );
    if (sure != true) {
      return;
    }
    try {
      await Account.instance.deleteAccount();
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Your account was deleted.')));
      _toWelcome();
    } on ServerException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = Account.instance;
    final separator = const ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity));
    final cart = AppScope.of(context);
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          Text('Account', style: display(34)),
          const SizedBox(height: 12),
          if (!account.signedIn)
            SectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('You are browsing as a guest', style: body(17, weight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text('Sign in with Apple or Google to order, save your address and follow your orders.', style: body(15, color: AppColors.secondary)),
                  const SizedBox(height: 14),
                  PrimaryButton(label: 'Sign In', onTap: _toWelcome),
                ],
              ),
            )
          else ...[
            SectionCard(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: AppColors.brandSoft, shape: BoxShape.circle),
                    child: Text(
                      account.name.isEmpty ? '?' : account.name.split(' ').where((w) => w.isNotEmpty).map((w) => w[0]).take(2).join().toUpperCase(),
                      style: display(18, color: AppColors.brand),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(account.name.isEmpty ? 'Your account' : account.name, style: body(18, weight: FontWeight.w600)),
                        Text(
                          '${account.provider == 'apple' ? 'Apple' : account.provider == 'google' ? 'Google' : 'Demo'} account${account.email.isEmpty ? '' : ' · ${account.email}'}',
                          style: body(14, color: AppColors.secondary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  OptionRow(icon: 'phone', caption: 'Mobile', value: account.phone.isEmpty ? 'Add your number' : account.phone, onTap: _editPhone),
                  separator,
                  OptionRow(icon: 'pin', caption: 'Address', value: '${cart.addressLabel} · ${cart.addressShort}', onTap: () => open<void>(context, const AddressScreen())),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Text('Your Orders', style: display(20)),
            const SizedBox(height: 8),
            if (_orders == null)
              Text('Loading …', style: body(15, color: AppColors.secondary))
            else if (_orders!.isEmpty)
              Text('No orders yet.', style: body(15, color: AppColors.secondary))
            else
              SectionCard(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    for (var i = 0; i < _orders!.length && i < 10; i++) ...[
                      if (i > 0) separator,
                      Pressable(
                        // A delivered order has its invoice.
                        onTap: _orders![i]['status'] == 'delivered'
                            ? () => open<void>(context, InvoiceScreen(orderId: _orders![i]['id'] as int, orderCode: '${_orders![i]['code']}'))
                            : null,
                        label: 'Order ${_orders![i]['code']}',
                        child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('#${_orders![i]['code']}', style: body(16, weight: FontWeight.w600)),
                                  Text(
                                    '${_statusLabel(_orders![i]['status'] as String? ?? '')} · ${_date(_orders![i])}'
                                    '${_orders![i]['status'] == 'delivered' ? ' · Invoice' : ''}',
                                    style: body(14, color: AppColors.secondary),
                                  ),
                                ],
                              ),
                            ),
                            Text(aed(_orders![i]['total'] as int? ?? 0), style: body(16, weight: FontWeight.w600)),
                            if (_orders![i]['status'] == 'delivered') ...[
                              const SizedBox(width: 6),
                              const AppIcon('chev_right', size: 16, color: Color(0xFF8E8E93)),
                            ],
                          ],
                        ),
                      ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 18),
            Text(
              'Privacy: ${Shop.privacyWeeks} weeks after an order, ${Shop.name} deletes it from your account with name, phone, address, '
              'chat and invoice. Save invoices you need as a PDF before then. Your account stays until you delete it.',
              style: body(13, color: AppColors.secondary),
            ),
            const SizedBox(height: 12),
            SectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(
                children: [
                  OptionRow(icon: 'arrow_right', caption: 'Sign Out', value: '', onTap: _signOut),
                  separator,
                  OptionRow(icon: 'x', caption: 'Delete Account', value: 'Removes all your data', onTap: _delete),
                ],
              ),
            ),
          ],
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: body(14, color: const Color(0xFF9B1C13)))),
        ],
      ),
    );
  }

  static String _statusLabel(String status) => switch (status) {
        'new' => 'Placed',
        'packing' || 'ready' => 'Being packed',
        'onway' || 'arrived' => 'On the way',
        'delivered' => 'Delivered',
        'returned' => 'Not delivered',
        'cancelled' => 'Cancelled',
        _ => status,
      };

  static String _date(Map<String, dynamic> order) {
    final created = DateTime.tryParse((order['times'] as Map<String, dynamic>?)?['created'] as String? ?? '')?.toLocal();
    if (created == null) {
      return '';
    }
    return '${created.day}.${created.month}.${created.year}';
  }
}
