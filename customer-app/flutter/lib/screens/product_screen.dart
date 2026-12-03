import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/delivery_time_sheet.dart';
import '../widgets/product_widgets.dart';
import 'cart_screen.dart';
import 'category_screen.dart';

/// One product: photo, quantity, price, delivery time and similar items.
/// Tapping a category pill closes the page and hands the category id back.
class ProductScreen extends StatefulWidget {
  const ProductScreen({super.key, required this.product, this.fromCategory = false});

  final Product product;

  /// True when the page was opened from a category list. Then a tap on a
  /// category pill goes back to that list instead of opening a new one.
  final bool fromCategory;

  @override
  State<ProductScreen> createState() => _ProductScreenState();
}

class _ProductScreenState extends State<ProductScreen> {
  late Product _product = widget.product;
  int _quantity = 1;

  void _switchCategory(String categoryId) {
    if (widget.fromCategory) {
      Navigator.of(context).pop(categoryId);
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => CategoryScreen(categoryId: categoryId)),
      );
    }
  }

  void _show(Product product) {
    setState(() {
      _product = product;
      _quantity = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final product = _product;
    final category = Catalog.category(product.categoryId);
    final percent = product.discountPercent;
    final old = product.oldPrice;
    final top = MediaQuery.of(context).padding.top;
    return DarkStatusIcons(
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: EdgeInsets.only(top: top + 12),
              decoration: BoxDecoration(
                color: category.tint,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        CircleButton(icon: 'chev_left', label: 'Back to all products', onTap: () => Navigator.of(context).pop()),
                        Expanded(
                          child: Text(
                            category.name,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: body(17, weight: FontWeight.w600),
                          ),
                        ),
                        CartButton(onTap: () => open<void>(context, const CartScreen())),
                      ],
                    ),
                  ),
                  CategoryRail(selectedId: category.id, onSelect: _switchCategory),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                children: [
                  SectionCard(
                    radius: 24,
                    child: SizedBox(
                      height: 176,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(
                            child: Image.asset(product.image, fit: BoxFit.contain, semanticLabel: product.name),
                          ),
                          if (percent != null) Positioned(left: 0, top: 0, child: DealBadge(percent: percent, large: true)),
                          Positioned(right: -6, top: -6, child: SaveButton(product: product, background: AppColors.background)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(product.name, style: display(24)),
                            Text(product.unit, style: body(15, color: AppColors.secondary)),
                          ],
                        ),
                      ),
                      QuantityStepper(
                        value: _quantity,
                        name: product.name,
                        canDecrease: _quantity > 1,
                        onMinus: () => setState(() => _quantity -= 1),
                        onPlus: () => setState(() => _quantity += 1),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      Text(aed(product.price), style: display(28, color: AppColors.brand)),
                      if (old != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            aed(old),
                            style: body(15, color: AppColors.secondary).copyWith(decoration: TextDecoration.lineThrough),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(Catalog.blurbs[product.categoryId] ?? '', style: body(15, color: AppColors.secondary)),
                  const SizedBox(height: 14),
                  SectionCard(
                    radius: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: OptionRow(
                      icon: 'clock',
                      caption: 'Delivery time',
                      value: cart.deliveryLabel,
                      trailing: Text('Change', style: body(15, color: AppColors.brand, weight: FontWeight.w600)),
                      onTap: () => showDeliveryTimeSheet(context),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Similar Items', style: display(20)),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final other in Catalog.similarTo(product))
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Pressable(
                              onTap: () => _show(other),
                              label: '${other.name}, ${aed(other.price)}',
                              child: Container(
                                width: 124,
                                padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                                decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Image.asset(other.image, width: 104, height: 84, fit: BoxFit.contain, excludeFromSemantics: true),
                                    const SizedBox(height: 4),
                                    Text(other.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(14, weight: FontWeight.w600)),
                                    Text(aed(other.price), style: body(14, weight: FontWeight.w700)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            BottomBar(
              child: PrimaryButton(
                label: 'Add to Cart',
                trailing: aed(product.price * _quantity),
                onTap: () {
                  HapticFeedback.selectionClick();
                  cart.add(product.id, _quantity);
                  setState(() => _quantity = 1);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
