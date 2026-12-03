import 'package:flutter/widgets.dart';

import '../models.dart';
import '../theme.dart';

/// Row of category pills. Lets the customer switch category from anywhere
/// in the catalogue, including the product page.
class CategoryRail extends StatelessWidget {
  const CategoryRail({super.key, required this.selectedId, required this.onSelect});

  final String selectedId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Row(
        children: [
          for (final category in Catalog.categories)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Pressable(
                onTap: () => onSelect(category.id),
                label: category.name,
                selected: category.id == selectedId,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.only(left: 6, right: 16),
                  decoration: BoxDecoration(
                    color: category.id == selectedId ? AppColors.brand : const Color(0xB8FFFFFF),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(color: category.tint, shape: BoxShape.circle),
                        child: Image.asset(category.image, fit: BoxFit.contain, excludeFromSemantics: true),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        category.shortName,
                        style: body(15, color: category.id == selectedId ? AppColors.white : AppColors.ink, weight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Product tile of the two-column grid.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product, required this.onOpen});

  final Product product;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final percent = product.discountPercent;
    final old = product.oldPrice;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
      decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 124,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Pressable(
                    onTap: onOpen,
                    label: 'View ${product.name}',
                    child: Image.asset(product.image, fit: BoxFit.contain, excludeFromSemantics: true),
                  ),
                ),
                if (percent != null) Positioned(left: 0, top: 0, child: DealBadge(percent: percent)),
                Positioned(right: -8, top: -8, child: SaveButton(product: product)),
                Positioned(right: 0, bottom: 0, child: AddControl(product: product)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(product.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: body(16, weight: FontWeight.w600)),
          Text(product.unit, style: body(13, color: AppColors.secondary)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(aed(product.price), style: body(17, weight: FontWeight.w700)),
              if (old != null)
                Text(
                  aed(old),
                  style: body(13, color: AppColors.secondary).copyWith(decoration: TextDecoration.lineThrough),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lays products out in two columns whose cards can differ in height.
class ProductGrid extends StatelessWidget {
  const ProductGrid({super.key, required this.products, required this.onOpen});

  final List<Product> products;
  final ValueChanged<Product> onOpen;

  @override
  Widget build(BuildContext context) {
    final left = <Widget>[];
    final right = <Widget>[];
    for (var i = 0; i < products.length; i++) {
      final product = products[i];
      final card = Padding(
        key: ValueKey<String>(product.id),
        padding: const EdgeInsets.only(bottom: 12),
        child: ProductCard(product: product, onOpen: () => onOpen(product)),
      );
      if (i.isEven) {
        left.add(card);
      } else {
        right.add(card);
      }
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right)),
      ],
    );
  }
}
