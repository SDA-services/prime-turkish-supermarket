import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../account.dart';
import '../api.dart';
import '../cart.dart';
import '../checkout.dart';
import '../theme.dart';
import 'home_shell.dart';
import 'welcome_screen.dart';

/// Payment.
///
/// Connected to the shop's server (build with API_URL): the order goes to
/// the server and Stripe's own payment sheet opens, with card, Apple Pay and
/// Google Pay. See checkout.dart.
///
/// Demo (no API_URL): the wallet that is offered depends on the phone, and
/// nothing is charged.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  String _method = 'card';
  bool _busy = false;
  String? _error;

  InputDecoration _field(String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: body(16, color: AppColors.secondary),
      filled: true,
      fillColor: AppColors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF8E8E93))),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF8E8E93))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.brand, width: 2)),
    );
  }

  Widget _labelled(String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: body(14, weight: FontWeight.w600)),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  Widget _option(String id, String icon, String title, {String? subtitle}) {
    final selected = _method == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => setState(() => _method = id),
        label: subtitle == null ? title : '$title, $subtitle',
        selected: selected,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? AppColors.brand : const Color(0xFFC7C7CC), width: selected ? 2 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(12)),
                child: AppIcon(icon, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: body(16, weight: FontWeight.w600)),
                    if (subtitle != null) Text(subtitle, style: body(14, color: AppColors.secondary)),
                  ],
                ),
              ),
              // Radio mark, drawn by hand so it looks the same on both platforms.
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: selected ? AppColors.brand : const Color(0xFF8E8E93), width: 2),
                ),
                child: selected
                    ? Container(width: 12, height: 12, decoration: const BoxDecoration(color: AppColors.brand, shape: BoxShape.circle))
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pay(CartModel cart) async {
    if (_busy) {
      return;
    }
    // Orders need an account (Sign in with Apple or Google).
    if (Api.enabled && !Account.instance.signedIn) {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.nightSheet,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        builder: (_) => SignInSheet(signUp: false, onDone: () {}),
      );
      if (!mounted || !Account.instance.signedIn) {
        return;
      }
    }
    if (Api.enabled) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        await placeOrderAndPay(cart);
      } on PaymentCancelled {
        if (mounted) {
          setState(() => _error = 'Payment cancelled. Nothing was charged.');
        }
        return;
      } on ApiException catch (error) {
        if (mounted) {
          setState(() => _error = error.message);
        }
        return;
      } finally {
        if (mounted) {
          setState(() => _busy = false);
        }
      }
      if (!mounted) {
        return;
      }
    } else {
      cart.placeOrder();
    }
    // Back to the tabs with "Orders" open, so the tracking screen is shown.
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const HomeShell(initialTab: 2)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final isIPhone = defaultTargetPlatform == TargetPlatform.iOS;
    final String payLabel;
    if (Api.enabled) {
      payLabel = _busy ? 'Please wait…' : 'Pay ${aed(cart.total)}';
    } else if (_method == 'apple') {
      payLabel = 'Pay with Apple Pay';
    } else if (_method == 'google') {
      payLabel = 'Pay with Google Pay';
    } else if (_method == 'samsung') {
      payLabel = 'Pay with Samsung Pay';
    } else {
      payLabel = 'Pay ${aed(cart.total)}';
    }
    return DarkStatusIcons(
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: Row(
                  children: [
                    CircleButton(icon: 'chev_left', label: 'Back', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 12),
                    Text('Payment', style: display(22)),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                  children: [
                    SectionCard(
                      child: Row(
                        children: [
                          const AppIcon('pin', size: 24),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${cart.addressLabel} · ${cart.deliveryLabel}', style: body(14, color: AppColors.secondary)),
                                Text(cart.addressShort, style: body(16, weight: FontWeight.w600)),
                              ],
                            ),
                          ),
                          Pressable(
                            onTap: () => Navigator.of(context).pop(),
                            label: 'Change address',
                            child: SizedBox(
                              height: 44,
                              child: Center(
                                widthFactor: 1,
                                child: Text('Change', style: body(15, color: AppColors.brand, weight: FontWeight.w600)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Pay With', style: display(20)),
                    const SizedBox(height: 12),
                    if (Api.enabled) ...[
                      SectionCard(
                        child: Row(
                          children: [
                            const AppIcon('card', size: 24),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isIPhone ? 'Card or Apple Pay' : 'Card or Google Pay',
                                    style: body(16, weight: FontWeight.w600),
                                  ),
                                  Text(
                                    'You choose in the next step. The amount is only reserved; '
                                    'you pay for what is actually packed.',
                                    style: body(14, color: AppColors.secondary),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (Api.testPayments)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(color: const Color(0xFFFFF4C2), borderRadius: BorderRadius.circular(16)),
                            child: Text(
                              'Test mode: no real money. Use the card 4242 4242 4242 4242, any future date and any CVC.',
                              style: body(14, color: const Color(0xFF4A3800), weight: FontWeight.w600),
                            ),
                          ),
                        ),
                    ] else if (isIPhone)
                      _option('apple', 'phonepay', 'Apple Pay')
                    else ...[
                      _option('google', 'phonepay', 'Google Pay'),
                      _option('samsung', 'phonepay', 'Samsung Pay'),
                    ],
                    if (!Api.enabled) _option('card', 'card', 'Credit or Debit Card', subtitle: 'Visa, Mastercard'),
                    if (!Api.enabled && _method == 'card') ...[
                      const SizedBox(height: 4),
                      _labelled(
                        'Card Number',
                        TextField(keyboardType: TextInputType.number, style: body(16), decoration: _field('1234 1234 1234 1234')),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _labelled(
                              'Expiry Date',
                              TextField(keyboardType: TextInputType.datetime, style: body(16), decoration: _field('MM / YY')),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: _labelled(
                              'Security Code',
                              TextField(keyboardType: TextInputType.number, obscureText: true, style: body(16), decoration: _field('CVC')),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  border: Border(top: BorderSide(color: AppColors.separator)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text('Total incl. delivery', style: body(15, color: AppColors.secondary))),
                            Text(aed(cart.total), style: display(22)),
                          ],
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: body(15, color: const Color(0xFF9B1C13), weight: FontWeight.w600),
                              ),
                            ),
                          ),
                        const SizedBox(height: 10),
                        PrimaryButton(label: payLabel, onTap: _busy ? null : () => _pay(cart)),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const AppIcon('lock', size: 14, color: AppColors.secondary),
                            const SizedBox(width: 6),
                            Text('Secure payment, processed by Stripe', style: body(13, color: AppColors.secondary)),
                          ],
                        ),
                      ],
                    ),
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
