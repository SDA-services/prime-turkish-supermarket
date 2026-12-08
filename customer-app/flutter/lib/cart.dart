import 'package:flutter/widgets.dart';

import 'models.dart';
import 'shop.dart';

class CartLine {
  const CartLine(this.product, this.quantity);

  final Product product;
  final int quantity;

  int get total => product.price * quantity;
}

/// Everything the screens share: cart, saved products and the delivery time.
/// Kept in memory only. A real app would load and store this through a backend.
class CartModel extends ChangeNotifier {
  /// Delivery rules of the store (from the server; AED 30 and AED 5 in the demo).
  static int get freeDeliveryFrom => Catalog.freeDeliveryFrom;
  static int get deliveryFee => Catalog.deliveryFee;

  static const List<String> days = ['Today', 'Tomorrow', 'Sat 5 Dec'];
  static const List<String> slots = ['6:00 – 7:00 pm', '7:00 – 8:00 pm', '8:00 – 9:00 pm', '9:00 – 10:00 pm'];

  final Map<String, int> _quantities = <String, int>{'banana': 1, 'apple': 1, 'avocado': 1};
  final Set<String> _saved = <String>{'strawberry'};

  bool deliverNow = true;
  int dayIndex = 0;
  int slotIndex = 0;

  // Contact and address details from the address screen.
  String customerName = '';
  String customerPhone = '';
  String building = '';
  String apartment = '';
  String riderNote = '';
  String addressLabel = 'Home';

  /// Street and area of the delivery address, and the pin on the map.
  String street = Shop.id == 'demo' ? 'Marina Walk' : '';
  String area = Shop.id == 'demo' ? 'Dubai Marina' : '';
  double? lat;
  double? lng;

  bool get hasAddress => street.isNotEmpty || area.isNotEmpty;

  /// "Marina Walk, Dubai Marina", or a hint while no address is set.
  String get addressShort => hasAddress ? [street, area].where((t) => t.isNotEmpty).join(', ') : 'Set delivery address';

  /// The order on the tracking screen: its number, and for orders placed on
  /// the server its id and the secret token that opens it.
  String orderCode = 'BQ-2048';
  int? orderId;
  String? trackingToken;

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

  /// Turns the cart into the current order and empties the cart. The server
  /// values are given for orders placed online; the demo leaves them out.
  void placeOrder({String? code, int? id, String? token, int? total}) {
    if (lines.isEmpty) {
      return;
    }
    orderLines = lines;
    orderTotal = total ?? this.total;
    orderCode = code ?? orderCode;
    orderId = id;
    trackingToken = token;
    _quantities.clear();
    notifyListeners();
  }

  void setContact({
    required String name,
    required String phone,
    required String building,
    required String apartment,
    required String note,
    required String label,
  }) {
    customerName = name;
    customerPhone = phone;
    this.building = building;
    this.apartment = apartment;
    riderNote = note;
    addressLabel = label;
    notifyListeners();
  }

  void setLocation({required String street, required String area, double? lat, double? lng}) {
    this.street = street;
    this.area = area;
    this.lat = lat;
    this.lng = lng;
    notifyListeners();
  }

  /// Street line sent to the shop, for example "Marina Walk, Tower 4, Apt 1204".
  String get addressLine {
    return [if (street.isNotEmpty) street, if (building.isNotEmpty) building, if (apartment.isNotEmpty) 'Apt $apartment'].join(', ');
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
    return deliverNow ? 'Now · ${Shop.deliveryMinutes}–${Shop.deliveryMinutes + 15} min' : '${days[dayIndex]}, ${slots[slotIndex]}';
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
