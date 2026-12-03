import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/product_widgets.dart';
import 'cart_screen.dart';
import 'product_screen.dart';

/// Products of one category. The header takes the colour of the category
/// and the pills below it switch to another category in one tap.
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, required this.categoryId});

  final String categoryId;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  late String _categoryId = widget.categoryId;

  Future<void> _openProduct(Product product) async {
    // The product page returns a category id when a pill was tapped there.
    final picked = await open<String>(context, ProductScreen(product: product, fromCategory: true));
    if (picked != null && mounted) {
      setState(() => _categoryId = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final category = Catalog.category(_categoryId);
    final products = Catalog.inCategory(_categoryId);
    final top = MediaQuery.of(context).padding.top;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return DarkStatusIcons(
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedContainer(
              duration: Duration(milliseconds: reduceMotion ? 0 : 250),
              curve: Curves.easeOut,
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
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        CircleButton(icon: 'chev_left', label: 'Back to shop', onTap: () => Navigator.of(context).pop()),
                        CartButton(onTap: () => open<void>(context, const CartScreen())),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(category.name, style: display(28)),
                              const SizedBox(height: 4),
                              Text('${products.length} products · here in 30–45 min', style: body(15, color: const Color(0xFF3A3A3C))),
                            ],
                          ),
                        ),
                        Image.asset(category.image, width: 104, height: 78, fit: BoxFit.contain, excludeFromSemantics: true),
                      ],
                    ),
                  ),
                  CategoryRail(selectedId: _categoryId, onSelect: (id) => setState(() => _categoryId = id)),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                children: [ProductGrid(products: products, onOpen: _openProduct)],
              ),
            ),
            BottomBar(
              child: PrimaryButton(
                label: cart.itemCount == 1 ? 'View Cart · 1 item' : 'View Cart · ${cart.itemCount} items',
                trailing: aed(cart.subtotal),
                onTap: () => open<void>(context, const CartScreen()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
