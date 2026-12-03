import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/widgets.dart';

import 'models.dart';

class CartLine {
  const CartLine(this.product, this.quantity);

  final Product product;
  final int quantity;

  int get total => product.price * quantity;
}

/// Everything the screens share: cart, saved products and the delivery time.
/// Kept in memory only. A real app would load and store this through a backend.
class CartModel extends ChangeNotifier {
  /// Orders from AED 30 are delivered free, below that delivery costs AED 5.
  static const int freeDeliveryFrom = 3000;
  static const int deliveryFee = 500;

  static const List<String> days = ['Today', 'Tomorrow', 'Sat 5 Dec'];
  static const List<String> slots = ['6:00 – 7:00 pm', '7:00 – 8:00 pm', '8:00 – 9:00 pm', '9:00 – 10:00 pm'];

  final Map<String, int> _quantities = <String, int>{'banana': 1, 'apple': 1, 'avocado': 1};
  final Set<String> _saved = <String>{'strawberry'};

  bool deliverNow = true;
  int dayIndex = 0;
  int slotIndex = 0;

  /// The order shown on the tracking screen. Starts with a sample order.
  List<CartLine> orderLines = <CartLine>[
    CartLine(Catalog.product('banana'), 1),
    CartLine(Catalog.product('apple'), 1),
    CartLine(Catalog.product('avocado'), 1),
  ];
  int orderTotal = 2675;

  int quantityOf(String productId) => _quantities[productId] ?? 0;

  bool isSaved(String productId) => _saved.contains(productId);

  void add(String productId, [int count = 1]) {
    _quantities[productId] = quantityOf(productId) + count;
    notifyListeners();
  }

  void removeOne(String productId) {
    final next = quantityOf(productId) - 1;
    if (next <= 0) {
      _quantities.remove(productId);
    } else {
      _quantities[productId] = next;
    }
    notifyListeners();
  }

  void toggleSaved(String productId) {
    if (!_saved.remove(productId)) {
      _saved.add(productId);
    }
    notifyListeners();
  }

  /// Turns the cart into the current order and empties the cart.
  void placeOrder() {
    if (lines.isEmpty) {
      return;
    }
    orderLines = lines;
    orderTotal = total;
    _quantities.clear();
    notifyListeners();
  }

  void setDelivery({required bool now, int? day, int? slot}) {
    deliverNow = now;
    dayIndex = day ?? dayIndex;
    slotIndex = slot ?? slotIndex;
    notifyListeners();
  }

  List<CartLine> get lines {
    final result = <CartLine>[];
    for (final product in Catalog.products) {
      final quantity = quantityOf(product.id);
      if (quantity > 0) {
        result.add(CartLine(product, quantity));
      }
    }
    return result;
  }

  List<Product> get savedProducts {
    return Catalog.products.where((p) => _saved.contains(p.id)).toList();
  }

  int get itemCount {
    var count = 0;
    for (final quantity in _quantities.values) {
      count += quantity;
    }
    return count;
  }

  int get subtotal {
    var sum = 0;
    for (final line in lines) {
      sum += line.total;
    }
    return sum;
  }

  int get missingForFreeDelivery {
    final missing = freeDeliveryFrom - subtotal;
    return missing > 0 ? missing : 0;
  }

  int get fee => (subtotal == 0 || missingForFreeDelivery == 0) ? 0 : deliveryFee;

  int get total => subtotal + fee;

  double get freeDeliveryProgress {
    final progress = subtotal / freeDeliveryFrom;
    if (progress < 0.0) {
      return 0.0;
    }
    return progress > 1.0 ? 1.0 : progress;
  }

  String get deliveryLabel {
    return deliverNow ? 'Now · 30–45 min' : '${days[dayIndex]}, ${slots[slotIndex]}';
  }
}

/// Makes the [CartModel] available to every screen. Widgets that call
/// `AppScope.of(context)` rebuild whenever the cart changes.
class AppScope extends InheritedNotifier<CartModel> {
  const AppScope({super.key, required CartModel cart, required super.child}) : super(notifier: cart);

  static CartModel of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }
}
