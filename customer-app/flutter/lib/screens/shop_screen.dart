import 'package:material_ui/material_ui.dart';

import '../cart.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/delivery_time_sheet.dart';
import '../widgets/shop_images.dart';
import 'address_screen.dart';
import 'cart_screen.dart';
import 'category_screen.dart';
import 'product_screen.dart';

/// Shop entrance: green header with search and delivery time, the offer
/// banner, the staggered category cards and a row of popular products.
class ShopScreen extends StatelessWidget {
  const ShopScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = AppScope.of(context);
    final categories = Catalog.categories;
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        HeroHeader(
          radius: 32,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Pressable(
                      onTap: () => open<void>(context, const AddressScreen()),
                      label: 'Deliver to ${cart.hasAddress ? cart.area : 'an address you choose'}. Change address',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Deliver to', style: body(13, color: AppColors.mint)),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(cart.hasAddress ? (cart.area.isNotEmpty ? cart.area : cart.street) : 'Choose address', style: body(17, color: AppColors.white, weight: FontWeight.w600)),
                              const SizedBox(width: 4),
                              const AppIcon('chev_down', size: 16, color: AppColors.white),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  CartButton(
                    background: AppColors.lime,
                    badgeColor: AppColors.white,
                    badgeText: AppColors.brand,
                    onTap: () => open<void>(context, const CartScreen()),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text('What’s on your list today?', style: display(30, color: AppColors.white)),
              const SizedBox(height: 14),
              const _SearchField(),
              const SizedBox(height: 10),
              Pressable(
                onTap: () => showDeliveryTimeSheet(context),
                label: 'Delivery time: ${cart.deliveryLabel}. Change',
                child: Container(
                  constraints: const BoxConstraints(minHeight: 46),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: const Color(0x24FFFFFF), borderRadius: BorderRadius.circular(14)),
                  child: Row(
                    children: [
                      const AppIcon('clock', size: 20, color: AppColors.lime),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(cart.deliveryLabel, style: body(15, color: AppColors.white, weight: FontWeight.w600)),
                      ),
                      Text('Change', style: body(15, color: AppColors.lime, weight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: _PromoBanner(onTap: () => open<void>(context, const CategoryScreen(categoryId: 'fruitveg'))),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The heading sits in the left column. The right column starts
                    // beside it, which gives the staggered look.
                    SizedBox(
                      height: 44,
                      child: Align(alignment: Alignment.centerLeft, child: Text('Categories', style: display(22))),
                    ),
                    const SizedBox(height: 14),
                    _CategoryCard(category: categories[0]),
                    const SizedBox(height: 14),
                    _CategoryCard(category: categories[2]),
                    const SizedBox(height: 14),
                    _CategoryCard(category: categories[4]),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  children: [
                    _CategoryCard(category: categories[1]),
                    const SizedBox(height: 14),
                    _CategoryCard(category: categories[3]),
                    const SizedBox(height: 14),
                    _CategoryCard(category: categories[5]),
                  ],
                ),
              ),
            ],
          ),
        ),
        const _SectionTitle('Popular'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final product in Catalog.popular)
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: _PopularCard(product: product),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField();

  @override
  Widget build(BuildContext context) {
    return TextField(
      textInputAction: TextInputAction.search,
      style: body(17),
      cursorColor: AppColors.brand,
      decoration: InputDecoration(
        hintText: 'Search groceries',
        hintStyle: body(17, color: AppColors.secondary),
        filled: true,
        fillColor: AppColors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 13),
        prefixIcon: const Padding(
          padding: EdgeInsets.only(left: 14, right: 8),
          child: AppIcon('search', size: 18, color: AppColors.secondary),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 48),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.lime, width: 2),
        ),
      ),
    );
  }
}

class _PromoBanner extends StatelessWidget {
  const _PromoBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      label: 'Free delivery on your first order. Shop deals',
      child: Container(
        constraints: const BoxConstraints(minHeight: 132),
        padding: const EdgeInsets.fromLTRB(18, 18, 8, 12),
        decoration: BoxDecoration(color: AppColors.lime, borderRadius: BorderRadius.circular(24)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Free delivery on your first order', style: display(22)),
                  const SizedBox(height: 12),
                  Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(color: AppColors.ink, borderRadius: BorderRadius.circular(18)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Shop Deals',
                            style: body(15, color: AppColors.white, weight: FontWeight.w600),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const AppIcon('arrow_right', size: 16, color: AppColors.white),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
            Image.asset('assets/images/hero-bag.png', width: 132, height: 122, fit: BoxFit.contain, excludeFromSemantics: true),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
      child: Text(title, style: display(22)),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category});

  final Category category;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => open<void>(context, CategoryScreen(categoryId: category.id)),
      label: '${category.name}, from ${aed(category.fromPrice)}',
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: category.tint, borderRadius: BorderRadius.circular(26)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(category.name, style: display(18)),
            const SizedBox(height: 8),
            CategoryImage(category, height: 105),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              decoration: BoxDecoration(color: const Color(0xA6FFFFFF), borderRadius: BorderRadius.circular(26)),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('from', style: body(12, color: const Color(0xFF3A3A3C))),
                        Text(aed(category.fromPrice), style: body(15, weight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: AppColors.ink, shape: BoxShape.circle),
                    child: const AppIcon('arrow_ur', size: 20, color: AppColors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PopularCard extends StatelessWidget {
  const _PopularCard({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => open<String>(context, ProductScreen(product: product)),
      label: '${product.name}, ${product.unit}, ${aed(product.price)}',
      child: Container(
        width: 132,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductImage(product, width: 112, height: 100),
            const SizedBox(height: 2),
            Text(product.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: body(15, weight: FontWeight.w600)),
            Text(product.unit, style: body(12, color: AppColors.secondary)),
            const SizedBox(height: 2),
            Text(aed(product.price), style: body(15, weight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}
