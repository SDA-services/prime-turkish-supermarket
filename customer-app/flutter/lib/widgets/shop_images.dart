import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../server.dart';
import '../theme.dart';

/// A product photo: from the web when the store set one in the dashboard,
/// the bundled sample photo otherwise, or a plain tile with the first letter.
class ProductImage extends StatelessWidget {
  const ProductImage(this.product, {super.key, this.width, this.height, this.semanticLabel});

  final Product product;
  final double? width;
  final double? height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final url = product.imageUrl;
    if (url != null && url.isNotEmpty) {
      return Image.network(
        // Pictures uploaded in the dashboard live on the shop's server (/v1/images/...).
        url.startsWith('/') ? '${Server.url}$url' : url,
        width: width,
        height: height,
        fit: BoxFit.contain,
        semanticLabel: semanticLabel,
        excludeFromSemantics: semanticLabel == null,
        errorBuilder: (_, __, ___) => _Letter(product.name, width: width, height: height),
      );
    }
    if (product.hasBundledImage) {
      return Image.asset(product.image, width: width, height: height, fit: BoxFit.contain, semanticLabel: semanticLabel, excludeFromSemantics: semanticLabel == null);
    }
    return _Letter(product.name, width: width, height: height);
  }
}

/// Category picture: bundled for the sample categories, a letter otherwise.
class CategoryImage extends StatelessWidget {
  const CategoryImage(this.category, {super.key, this.width, this.height});

  final Category category;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    if (category.hasBundledImage) {
      return Image.asset(category.image, width: width, height: height, fit: BoxFit.contain, excludeFromSemantics: true);
    }
    return _Letter(category.name, width: width, height: height, tint: AppColors.white.withValues(alpha: 0.55));
  }
}

class _Letter extends StatelessWidget {
  const _Letter(this.name, {this.width, this.height, this.tint});

  final String name;
  final double? width;
  final double? height;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final letter = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final side = [box.maxWidth, box.maxHeight, 120.0].where((v) => v.isFinite).reduce((a, b) => a < b ? a : b);
          return Center(
            child: Container(
              width: side * 0.8,
              height: side * 0.8,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tint ?? AppColors.fill, borderRadius: BorderRadius.circular(side * 0.2)),
              child: Text(letter, style: display(side * 0.36, color: AppColors.brand)),
            ),
          );
        },
      ),
    );
  }
}
