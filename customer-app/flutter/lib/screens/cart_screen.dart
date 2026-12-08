import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../theme.dart';
import '../widgets/delivery_time_sheet.dart';
import '../widgets/shop_images.dart';
import 'address_screen.dart';

/// Cart: progress towards free delivery, the items, delivery options and
/// the summary. "Checkout" leads to the address.
class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final lines = cart.lines;
    final missing = cart.missingForFreeDelivery;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroHeader(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CircleButton(icon: 'chev_left', label: 'Back', onTap: () => Navigator.of(context).pop()),
                    Expanded(child: Text('Cart', textAlign: TextAlign.center, style: display(20, color: AppColors.white))),
                    SizedBox(
                      width: 60,
                      child: Text(
                        cart.itemCount == 1 ? '1 item' : '${cart.itemCount} items',
                        textAlign: TextAlign.right,
                        style: body(15, color: AppColors.mint),
                      ),
                    ),
                  ],
                ),
                if (lines.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    missing > 0 ? 'Add ${aed(missing)} more for free delivery' : 'Free delivery unlocked',
                    style: body(16, color: AppColors.white, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 8,
                      color: const Color(0x38FFFFFF),
                      alignment: Alignment.centerLeft,
                      child: AnimatedFractionallySizedBox(
                        duration: Duration(milliseconds: reduceMotion ? 0 : 300),
                        curve: Curves.easeOut,
                        widthFactor: cart.freeDeliveryProgress,
                        heightFactor: 1,
                        alignment: Alignment.centerLeft,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(color: AppColors.lime, borderRadius: BorderRadius.all(Radius.circular(4))),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: lines.isEmpty
                ? const _EmptyCart()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    children: [
                      SectionCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                        child: Column(
                          children: [
                            for (var i = 0; i < lines.length; i++)
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                decoration: BoxDecoration(
                                  border: i < lines.length - 1 ? const Border(bottom: BorderSide(color: AppColors.separator)) : null,
                                ),
                                child: Row(
                                  children: [
                                    ProductImage(lines[i].product, width: 60, height: 60),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(lines[i].product.name, style: body(16, weight: FontWeight.w600)),
                                          Text(lines[i].product.unit, style: body(13, color: AppColors.secondary)),
                                          Text(aed(lines[i].total), style: body(16, weight: FontWeight.w700)),
                                        ],
                                      ),
                                    ),
                                    QuantityStepper(
                                      value: lines[i].quantity,
                                      name: lines[i].product.name,
                                      onMinus: () => cart.removeOne(lines[i].product.id),
                                      onPlus: () => cart.add(lines[i].product.id),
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
                            OptionRow(
                              icon: 'clock',
                              caption: 'Delivery time',
                              value: cart.deliveryLabel,
                              onTap: () => showDeliveryTimeSheet(context),
                            ),
                            const ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity)),
                            OptionRow(
                              icon: 'pin',
                              caption: 'Deliver to',
                              value: '${cart.addressLabel} · ${cart.hasAddress ? (cart.street.isNotEmpty ? cart.street : cart.area) : 'Set address'}',
                              onTap: () => open<void>(context, const AddressScreen()),
                            ),
                            const ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity)),
                            OptionRow(icon: 'tag', caption: 'Promo code', value: 'Add a Code', onTap: () {}),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SectionCard(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SummaryRow(label: 'Subtotal', value: aed(cart.subtotal)),
                            const SizedBox(height: 8),
                            _SummaryRow(label: 'Delivery fee', value: cart.fee == 0 ? 'Free' : aed(cart.fee)),
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 10),
                              child: ColoredBox(color: AppColors.separator, child: SizedBox(height: 1, width: double.infinity)),
                            ),
                            _SummaryRow(label: 'Total', value: aed(cart.total), strong: true),
                            const SizedBox(height: 8),
                            Text('All prices include 5% VAT.', style: body(12, color: AppColors.secondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          if (lines.isNotEmpty)
            BottomBar(
              child: PrimaryButton(
                label: 'Checkout',
                trailing: aed(cart.total),
                onTap: () => open<void>(context, const AddressScreen(checkout: true)),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value, this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: strong ? body(17, weight: FontWeight.w700) : body(16, color: AppColors.secondary),
          ),
        ),
        Text(value, style: strong ? body(17, weight: FontWeight.w700) : body(16)),
      ],
    );
  }
}

class _EmptyCart extends StatelessWidget {
  const _EmptyCart();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AppIcon('basket', size: 40, color: AppColors.brand),
            const SizedBox(height: 12),
            Text('Your cart is empty', style: display(22)),
            const SizedBox(height: 6),
            Text(
              'Add a few things from the shop and they will show up here.',
              textAlign: TextAlign.center,
              style: body(15, color: AppColors.secondary),
            ),
            const SizedBox(height: 18),
            PrimaryButton(label: 'Back to the Shop', onTap: () => Navigator.of(context).pop()),
          ],
        ),
      ),
    );
  }
}
