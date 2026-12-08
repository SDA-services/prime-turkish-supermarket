import 'package:material_ui/material_ui.dart';

import '../catalog.dart';
import '../server.dart';
import '../theme.dart';

/// A product photo: from the web when the store set one in the dashboard,
/// the bundled sample photo otherwise, or a plain tile.
class ProductImage extends StatelessWidget {
  const ProductImage(this.product, {super.key, this.size = 52});

  final Product product;
  final double size;

  @override
  Widget build(BuildContext context) {
    final url = product.imageUrl;
    final empty = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: AppColors.fill, borderRadius: BorderRadius.circular(10)),
      alignment: Alignment.center,
      child: AppIcon('basket', size: size * 0.42, color: AppColors.secondary),
    );
    if (url != null && url.isNotEmpty) {
      // Pictures uploaded in the dashboard live on the shop's server (/v1/images/...).
      return Image.network(url.startsWith('/') ? '${Server.url}$url' : url, width: size, height: size, fit: BoxFit.contain, excludeFromSemantics: true, errorBuilder: (_, __, ___) => empty);
    }
    if (product.hasBundledImage) {
      return Image.asset(product.image, width: size, height: size, fit: BoxFit.contain, excludeFromSemantics: true);
    }
    return empty;
  }
}
