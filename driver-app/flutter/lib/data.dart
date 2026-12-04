import 'catalog.dart';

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

class OrderItem {
  const OrderItem(this.productId, this.quantity);

  final String productId;
  final int quantity;

  Product get product => Catalog.product(productId);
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
    Set<String>? packed,
  }) : packed = packed ?? <String>{};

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

  /// Products that were not on the shelf: product id to the id of the
  /// replacement, or [removed] when it was taken off the order.
  final Map<String, String> unavailable = <String, String>{};

  /// A problem the rider reported to the store, e.g. "Running late".
  String? problem;

  /// How the order was handed over.
  String? handover;

  /// Feedback the rider sent to the store after the delivery.
  String? feedback;

  bool isRemoved(String productId) => unavailable[productId] == removed;

  Product? replacementFor(String productId) {
    final replacement = unavailable[productId];
    if (replacement == null || replacement == removed) {
      return null;
    }
    return Catalog.product(replacement);
  }

  Iterable<OrderItem> get kept => items.where((item) => !isRemoved(item.productId));

  /// Number of single pieces in the bag.
  int get pieces => kept.fold<int>(0, (sum, item) => sum + item.quantity);

  /// What the customer paid, in fils, including the delivery fee.
  int get total {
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

  String get initials => customer.split(' ').where((word) => word.isNotEmpty).map((word) => word[0]).join();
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
