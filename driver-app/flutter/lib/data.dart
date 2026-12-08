import 'catalog.dart';
import 'shop.dart';

/// Where an order stands, from the point of view of the rider or packer.
enum Stage { fresh, packing, ready, onWay, arrived, done, declined }

/// The three lists on the orders screen.
enum OrderGroup { fresh, active, done }

extension StageInfo on Stage {
  /// Word shown in the status chip. Status is never shown by colour alone.
  String get label => switch (this) {
        Stage.fresh => 'New',
        Stage.packing => 'Packing',
        Stage.ready => 'Ready to go',
        Stage.onWay => 'On the way',
        Stage.arrived => 'At the door',
        Stage.done => 'Delivered',
        Stage.declined => 'Passed on',
      };

  /// Position in the four progress steps: Confirm, Pack, Deliver, Done.
  int get step => switch (this) {
        Stage.fresh || Stage.declined => 0,
        Stage.packing || Stage.ready => 1,
        Stage.onWay || Stage.arrived => 2,
        Stage.done => 4,
      };

  OrderGroup get group => switch (this) {
        Stage.fresh => OrderGroup.fresh,
        Stage.done || Stage.declined => OrderGroup.done,
        Stage.packing || Stage.ready || Stage.onWay || Stage.arrived => OrderGroup.active,
      };
}

extension OrderGroupInfo on OrderGroup {
  String get label => switch (this) {
        OrderGroup.fresh => 'New',
        OrderGroup.active => 'Active',
        OrderGroup.done => 'Done',
      };
}

/// 1.3 instead of 1.300, 2 instead of 2.0.
String amountText(num value) {
  final rounded = (value * 1000).round() / 1000;
  return rounded == rounded.roundToDouble() ? rounded.toInt().toString() : rounded.toString();
}

class OrderItem {
  const OrderItem(this.productId, this.quantity, {this.name, this.unit, this.price});

  final String productId;
  final int quantity;

  /// Name, unit and price as stored in the order on the server. Sample orders
  /// leave them empty and take them from the catalogue.
  final String? name;
  final String? unit;
  final int? price;

  Product get product {
    final known = Catalog.find(productId);
    if (name == null) {
      return known ?? Catalog.product(productId);
    }
    return Product(
      id: productId,
      categoryId: known?.categoryId ?? '',
      name: name!,
      unit: unit ?? '',
      price: price ?? 0,
      imageUrl: known?.imageUrl,
    );
  }
}

class Order {
  Order({
    required this.id,
    required this.customer,
    required this.area,
    required this.address,
    required this.when,
    required this.distance,
    required this.stage,
    required this.items,
    this.note = '',
    this.handover,
    this.serverId,
    this.phone = '',
    this.lat,
    this.lng,
    this.serverTotal,
    Set<String>? packed,
  }) : packed = packed ?? <String>{};

  /// An order as the server sends it (GET /v1/staff/orders).
  factory Order.fromServer(Map<String, dynamic> json) {
    final status = json['status'] as String? ?? 'new';
    final customer = json['customer'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final location = json['location'] as Map<String, dynamic>?;
    final times = json['times'] as Map<String, dynamic>? ?? const <String, dynamic>{};
    final slot = json['slot'] as Map<String, dynamic>?;
    final lat = (location?['lat'] as num?)?.toDouble();
    final lng = (location?['lng'] as num?)?.toDouble();
    final items = <OrderItem>[];
    final packed = <String>{};
    final order = Order(
      id: json['code'] as String? ?? '${json['id']}',
      serverId: json['id'] as int?,
      customer: customer['name'] as String? ?? '',
      phone: customer['phone'] as String? ?? '',
      area: json['area'] as String? ?? '',
      address: json['address'] as String? ?? '',
      note: json['note'] as String? ?? '',
      lat: lat,
      lng: lng,
      distance: lat == null || lng == null ? '' : Shop.distanceFromStore(lat, lng),
      when: _whenText(status, times, slot),
      stage: switch (status) {
        'new' => Stage.fresh,
        'packing' => Stage.packing,
        'ready' => Stage.ready,
        'onway' => Stage.onWay,
        'arrived' => Stage.arrived,
        _ => Stage.done,
      },
      items: items,
      handover: json['handover'] as String?,
      serverTotal: json['total'] as int?,
      packed: packed,
    );
    order.problem = json['problem'] as String?;
    order.feedback = json['feedback'] as String?;
    for (final raw in (json['items'] as List<dynamic>? ?? const <dynamic>[])) {
      final item = raw as Map<String, dynamic>;
      final id = item['productId'] as String;
      items.add(OrderItem(id, item['quantity'] as int, name: item['name'] as String?, unit: item['unit'] as String?, price: item['price'] as int?));
      switch (item['state']) {
        case 'packed':
          packed.add(id);
          final amount = item['packedQuantity'];
          if (amount is num) {
            order.packedAmounts[id] = amount.toDouble();
          }
        case 'removed':
          order.unavailable[id] = removed;
        case 'replaced':
        {
          final r = item['replacement'] as Map<String, dynamic>;
          final replacementId = r['productId'] as String;
          order.unavailable[id] = replacementId;
          order.replacementProducts[replacementId] = Product(
            id: replacementId,
            categoryId: Catalog.find(replacementId)?.categoryId ?? '',
            name: r['name'] as String? ?? replacementId,
            unit: r['unit'] as String? ?? '',
            price: r['price'] as int? ?? 0,
            imageUrl: Catalog.find(replacementId)?.imageUrl,
          );
        }
      }
    }
    return order;
  }

  static String _clock(String? iso) {
    if (iso == null) {
      return '';
    }
    final time = DateTime.tryParse(iso)?.toLocal();
    if (time == null) {
      return '';
    }
    final hour = (time.hour + 11) % 12 + 1;
    return '$hour:${time.minute.toString().padLeft(2, '0')} ${time.hour < 12 ? 'am' : 'pm'}';
  }

  static String _whenText(String status, Map<String, dynamic> times, Map<String, dynamic>? slot) {
    if (status == 'delivered') {
      return 'Delivered ${_clock(times['finished'] as String?)}';
    }
    if (status == 'returned') {
      return 'Returned to store';
    }
    if (status == 'cancelled') {
      return 'Cancelled by the store';
    }
    if (slot != null) {
      return '${slot['start']} – ${slot['end']}';
    }
    final created = DateTime.tryParse(times['created'] as String? ?? '')?.toLocal();
    if (created == null) {
      return 'Now';
    }
    final by = created.add(const Duration(minutes: Shop.deliveryMinutes));
    return 'Now · by ${_clock(by.toUtc().toIso8601String())}';
  }

  /// Orders below this sum (in fils) pay the delivery fee.
  static const int freeDeliveryFrom = 3000;
  static const int deliveryFee = 500;

  /// Marks a product in [unavailable] that was removed without a replacement.
  static const String removed = '';

  final String id;
  final String customer;
  final String area;
  final String address;
  final String note;
  final String distance;
  final List<OrderItem> items;

  /// Delivery time as shown to the rider, e.g. "Now · by 7:05 pm".
  String when;
  Stage stage;

  /// Product ids that are already in the bag.
  final Set<String> packed;

  /// Products of which less was on the shelf than ordered: product id to the
  /// amount that was packed (1.3 of 2 kg). The customer pays only that.
  final Map<String, double> packedAmounts = <String, double>{};

  /// Products that were not on the shelf: product id to the id of the
  /// replacement, or [removed] when it was taken off the order.
  final Map<String, String> unavailable = <String, String>{};

  /// A problem the rider reported to the store, e.g. "Running late".
  String? problem;

  /// How the order was handed over.
  String? handover;

  /// Feedback the rider sent to the store after the delivery.
  String? feedback;

  /// Id of the order on the server; null for sample orders.
  final int? serverId;

  /// Customer's phone number, for calls (orders from the server only).
  final String phone;

  /// Delivery position, if the customer set it on the map.
  final double? lat;
  final double? lng;

  /// Total as the server calculated it.
  final int? serverTotal;

  /// Replacement products as the server stored them.
  final Map<String, Product> replacementProducts = <String, Product>{};

  bool isRemoved(String productId) => unavailable[productId] == removed;

  Product? replacementFor(String productId) {
    final replacement = unavailable[productId];
    if (replacement == null || replacement == removed) {
      return null;
    }
    return replacementProducts[replacement] ?? Catalog.product(replacement);
  }

  Iterable<OrderItem> get kept => items.where((item) => !isRemoved(item.productId));

  /// Number of single pieces in the bag.
  int get pieces => kept.fold<int>(0, (sum, item) => sum + item.quantity);

  /// What the customer pays, in fils, including the delivery fee.
  int get total {
    final fromServer = serverTotal;
    if (fromServer != null) {
      return fromServer;
    }
    final goods = kept.fold<int>(0, (sum, item) {
      final product = replacementFor(item.productId) ?? item.product;
      return sum + product.price * item.quantity;
    });
    return goods + (goods >= freeDeliveryFrom ? 0 : deliveryFee);
  }

  /// Products that are either packed or marked as not available.
  int get handled {
    return items.where((item) => packed.contains(item.productId) || unavailable.containsKey(item.productId)).length;
  }

  bool get allHandled => handled == items.length;

  String get firstName => customer.split(' ').first;

  String get initials => customer.split(' ').where((word) => word.isNotEmpty).map((word) => word[0]).take(2).join();
}

enum ChatFrom { me, them, system }

class ChatMessage {
  const ChatMessage(this.from, this.text);

  final ChatFrom from;
  final String text;
}

/// Sample data. In the real app the orders and chats come from the shop's server.
List<Order> sampleOrders() {
  return [
    Order(
      id: 'BQ-2051',
      customer: 'Omar H.',
      area: 'JBR',
      address: 'Sadaf 6, Apt 803',
      note: 'Leave it at the reception if I do not answer.',
      when: 'Now · by 7:05 pm',
      distance: '2.4 km',
      stage: Stage.fresh,
      items: const [OrderItem('milk', 2), OrderItem('eggs', 1), OrderItem('loaf', 1), OrderItem('juice', 1)],
    ),
    Order(
      id: 'BQ-2050',
      customer: 'Priya N.',
      area: 'Dubai Marina',
      address: 'Marina Gate 2, Apt 2710',
      when: 'Today, 7:00 – 8:00 pm',
      distance: '0.9 km',
      stage: Stage.fresh,
      items: const [
        OrderItem('tomato', 1),
        OrderItem('cucumber', 2),
        OrderItem('pepper', 1),
        OrderItem('cheese', 1),
        OrderItem('baguette', 2),
        OrderItem('water', 6),
      ],
    ),
    Order(
      id: 'BQ-2049',
      customer: 'Lina K.',
      area: 'Bluewaters',
      address: 'Residences 5, Apt 402',
      note: 'Gate code 4471.',
      when: 'Now · by 6:50 pm',
      distance: '3.1 km',
      stage: Stage.packing,
      items: const [OrderItem('strawberry', 2), OrderItem('yogurt', 4), OrderItem('donut', 1)],
      packed: {'strawberry'},
    ),
    Order(
      id: 'BQ-2048',
      customer: 'Sara A.',
      area: 'Dubai Marina',
      address: 'Marina Walk, Tower 4, Apt 1204',
      note: 'Call on arrival.',
      when: 'Now · by 6:10 pm',
      distance: '1.8 km',
      stage: Stage.onWay,
      items: const [OrderItem('banana', 1), OrderItem('apple', 1), OrderItem('avocado', 1)],
    ),
    Order(
      id: 'BQ-2046',
      customer: 'Daniel R.',
      area: 'JLT',
      address: 'Cluster D, Lake City Tower',
      when: 'Delivered 5:20 pm',
      distance: '4.0 km',
      stage: Stage.done,
      handover: 'Handed to customer',
      items: const [OrderItem('salmon', 1), OrderItem('steak', 1), OrderItem('orange', 1)],
    ),
    Order(
      id: 'BQ-2044',
      customer: 'Mona S.',
      area: 'Dubai Marina',
      address: 'Silverene Tower B, Apt 905',
      when: 'Delivered 4:05 pm',
      distance: '1.2 km',
      stage: Stage.done,
      handover: 'Left at the door',
      items: const [OrderItem('dates', 1), OrderItem('almonds', 1)],
    ),
  ];
}

Map<String, List<ChatMessage>> sampleChats() {
  return {
    'BQ-2048': [
      const ChatMessage(ChatFrom.them, 'Hi, can you ring the bell at the side entrance?'),
      const ChatMessage(ChatFrom.me, 'Sure, I’ll use the side entrance.'),
    ],
    'BQ-2049': [const ChatMessage(ChatFrom.them, 'Please pick ripe strawberries if you can.')],
    'store': [const ChatMessage(ChatFrom.them, 'Rashid, two new orders are waiting for you.')],
  };
}
