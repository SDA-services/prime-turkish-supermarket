import 'package:flutter/widgets.dart';

class Category {
  const Category({required this.id, required this.name, required this.shortName, required this.tint, required this.fromPrice});

  final String id;
  final String name;
  final String shortName;

  /// Pastel colour of the category card and of the category header.
  final Color tint;

  /// Lowest price in the category, in fils.
  final int fromPrice;

  String get image => 'assets/images/cat-$id.png';

  bool get hasBundledImage => Catalog.bundledCategories.contains(id);
}

class Product {
  const Product({required this.id, required this.categoryId, required this.name, required this.unit, required this.price, this.oldPrice, this.imageUrl, this.inStock = true});

  final String id;
  final String categoryId;
  final String name;
  final String unit;

  /// Price in fils (1/100 AED).
  final int price;

  /// Previous price in fils while the product is on offer.
  final int? oldPrice;

  /// Photo on the web, set by the store in the dashboard.
  final String? imageUrl;

  final bool inStock;

  /// Bundled sample photo; only exists for the sample products.
  String get image => 'assets/images/prod-$id.jpg';

  bool get hasBundledImage => Catalog.bundledProducts.contains(id);

  int? get discountPercent {
    final old = oldPrice;
    if (old == null || old <= price) {
      return null;
    }
    return ((old - price) / old * 100).round();
  }
}

/// The shop's products. Starts with sample data; with a server the real
/// catalogue replaces it (see [load]).
class Catalog {
  /// Products and categories with a photo in assets/images.
  static const Set<String> bundledProducts = {
    'banana', 'apple', 'strawberry', 'orange', 'avocado', 'pear', 'tomato', 'carrot', 'cucumber', 'pepper', 'loaf', 'baguette',
    'bun', 'donut', 'steak', 'fish', 'drumstick', 'salmon', 'milk', 'eggs', 'cheese', 'yogurt', 'dates', 'almonds', 'walnuts',
    'pistachios', 'juice', 'applejuice', 'water', 'can',
  };
  static const Set<String> bundledCategories = {'fruitveg', 'bakery', 'meatfish', 'dairy', 'dates', 'drinks'};

  static List<Category> categories = _sampleCategories;
  static List<Product> products = _sampleProducts;

  /// Delivery rules of the store as the server sends them.
  static int freeDeliveryFrom = 3000;
  static int deliveryFee = 500;
  static bool open = true;
  static String storeName = '';

  /// Replaces the sample data with the catalogue from the server's /v1/catalog.
  static void loadFrom(Map<String, dynamic> json) {
    final store = json['store'] as Map<String, dynamic>?;
    if (store != null) {
      freeDeliveryFrom = store['freeDeliveryFrom'] as int? ?? freeDeliveryFrom;
      deliveryFee = store['deliveryFee'] as int? ?? deliveryFee;
      open = store['open'] as bool? ?? true;
      storeName = store['name'] as String? ?? '';
    }
    final prods = <Product>[];
    for (final raw in (json['products'] as List<dynamic>? ?? const <dynamic>[])) {
      final p = raw as Map<String, dynamic>;
      prods.add(Product(
        id: p['id'] as String,
        categoryId: p['categoryId'] as String,
        name: p['name'] as String,
        unit: p['unit'] as String? ?? '',
        price: p['price'] as int? ?? 0,
        oldPrice: p['oldPrice'] as int?,
        imageUrl: p['imageUrl'] as String?,
        inStock: p['inStock'] as bool? ?? true,
      ));
    }
    final cats = <Category>[];
    for (final raw in (json['categories'] as List<dynamic>? ?? const <dynamic>[])) {
      final c = raw as Map<String, dynamic>;
      final id = c['id'] as String;
      final tint = int.tryParse((c['tint'] as String? ?? '#E8EBE0').replaceFirst('#', 'FF'), radix: 16) ?? 0xFFE8EBE0;
      final prices = prods.where((p) => p.categoryId == id).map((p) => p.price);
      cats.add(Category(
        id: id,
        name: c['name'] as String,
        shortName: c['shortName'] as String? ?? c['name'] as String,
        tint: Color(tint),
        fromPrice: prices.isEmpty ? 0 : prices.reduce((a, b) => a < b ? a : b),
      ));
    }
    // Only categories that have something to show.
    final used = cats.where((c) => prods.any((p) => p.categoryId == c.id)).toList();
    if (used.isNotEmpty && prods.isNotEmpty) {
      categories = used;
      products = prods;
    }
  }

  static Product? find(String id) {
    for (final p in products) {
      if (p.id == id) {
        return p;
      }
    }
    return null;
  }

  static const List<Category> _sampleCategories = [
    Category(id: 'fruitveg', name: 'Fruits & Vegetables', shortName: 'Fruits & Veg', tint: Color(0xFFD9F7DD), fromPrice: 395),
    Category(id: 'bakery', name: 'Bakery', shortName: 'Bakery', tint: Color(0xFFFDEFB8), fromPrice: 450),
    Category(id: 'meatfish', name: 'Meat & Fish', shortName: 'Meat & Fish', tint: Color(0xFFFDD9C7), fromPrice: 1800),
    Category(id: 'dairy', name: 'Dairy & Eggs', shortName: 'Dairy & Eggs', tint: Color(0xFFD5ECFA), fromPrice: 575),
    Category(id: 'dates', name: 'Dates & Nuts', shortName: 'Dates & Nuts', tint: Color(0xFFE6F5B5), fromPrice: 1850),
    Category(id: 'drinks', name: 'Juices & Water', shortName: 'Drinks', tint: Color(0xFFFBD3D6), fromPrice: 150),
  ];

  static const List<Product> _sampleProducts = [
    Product(id: 'banana', categoryId: 'fruitveg', name: 'Bananas', unit: '1 kg', price: 525, oldPrice: 650),
    Product(id: 'apple', categoryId: 'fruitveg', name: 'Red Apples', unit: '1 kg', price: 750),
    Product(id: 'strawberry', categoryId: 'fruitveg', name: 'Strawberries', unit: '250 g', price: 1150, oldPrice: 1400),
    Product(id: 'orange', categoryId: 'fruitveg', name: 'Oranges', unit: '1 kg', price: 600),
    Product(id: 'avocado', categoryId: 'fruitveg', name: 'Avocados', unit: '2 pieces', price: 900),
    Product(id: 'pear', categoryId: 'fruitveg', name: 'Pears', unit: '1 kg', price: 825),
    Product(id: 'tomato', categoryId: 'fruitveg', name: 'Tomatoes', unit: '1 kg', price: 450),
    Product(id: 'carrot', categoryId: 'fruitveg', name: 'Carrots', unit: '1 kg', price: 395),
    Product(id: 'cucumber', categoryId: 'fruitveg', name: 'Cucumbers', unit: '500 g', price: 425),
    Product(id: 'pepper', categoryId: 'fruitveg', name: 'Bell Peppers', unit: '500 g', price: 725, oldPrice: 875),
    Product(id: 'loaf', categoryId: 'bakery', name: 'Farmhouse Loaf', unit: '400 g', price: 950),
    Product(id: 'baguette', categoryId: 'bakery', name: 'Baguette', unit: '250 g', price: 450),
    Product(id: 'bun', categoryId: 'bakery', name: 'Sesame Buns', unit: '4 pieces', price: 600, oldPrice: 750),
    Product(id: 'donut', categoryId: 'bakery', name: 'Glazed Donuts', unit: '2 pieces', price: 700),
    Product(id: 'steak', categoryId: 'meatfish', name: 'Beef Steak', unit: '300 g', price: 3400),
    Product(id: 'fish', categoryId: 'meatfish', name: 'Sea Bream', unit: '1 piece', price: 2600),
    Product(id: 'drumstick', categoryId: 'meatfish', name: 'Chicken Drumsticks', unit: '500 g', price: 1800, oldPrice: 2200),
    Product(id: 'salmon', categoryId: 'meatfish', name: 'Salmon Fillet', unit: '200 g', price: 2900),
    Product(id: 'milk', categoryId: 'dairy', name: 'Fresh Milk', unit: '1 L', price: 575),
    Product(id: 'eggs', categoryId: 'dairy', name: 'Free-Range Eggs', unit: '12 pieces', price: 1325),
    Product(id: 'cheese', categoryId: 'dairy', name: 'Cheddar Cheese', unit: '200 g', price: 1450, oldPrice: 1700),
    Product(id: 'yogurt', categoryId: 'dairy', name: 'Strawberry Yogurt', unit: '150 g', price: 625),
    Product(id: 'dates', categoryId: 'dates', name: 'Medjool Dates', unit: '500 g', price: 2450),
    Product(id: 'almonds', categoryId: 'dates', name: 'Almonds', unit: '250 g', price: 1850, oldPrice: 2200),
    Product(id: 'walnuts', categoryId: 'dates', name: 'Walnuts', unit: '250 g', price: 2100),
    Product(id: 'pistachios', categoryId: 'dates', name: 'Pistachios', unit: '250 g', price: 2600),
    Product(id: 'juice', categoryId: 'drinks', name: 'Orange Juice', unit: '1 L', price: 1100),
    Product(id: 'applejuice', categoryId: 'drinks', name: 'Apple Juice', unit: '1 L', price: 950, oldPrice: 1150),
    Product(id: 'water', categoryId: 'drinks', name: 'Still Water', unit: '1.5 L', price: 150),
    Product(id: 'can', categoryId: 'drinks', name: 'Sparkling Water', unit: '330 ml', price: 300),
  ];

  static const List<String> _samplePopular = ['banana', 'strawberry', 'avocado', 'apple', 'orange'];

  static const Map<String, String> blurbs = {
    'fruitveg': 'Fresh produce, picked and packed to order.',
    'bakery': 'Baked this morning by our partner bakery.',
    'meatfish': 'Halal, kept chilled from the counter to your door.',
    'dairy': 'Delivered cold, straight from the fridge.',
    'dates': 'Sorted by hand and packed in resealable bags.',
    'drinks': 'Delivered chilled when you order for now.',
  };

  static Category category(String id) {
    return categories.firstWhere((c) => c.id == id, orElse: () => categories.first);
  }

  static Product product(String id) {
    return products.firstWhere((p) => p.id == id, orElse: () => products.first);
  }

  static List<Product> inCategory(String categoryId) {
    return products.where((p) => p.categoryId == categoryId).toList();
  }

  static List<Product> similarTo(Product product) {
    return products.where((p) => p.categoryId == product.categoryId && p.id != product.id).take(6).toList();
  }

  /// Offers first, then the sample favourites, at most eight.
  static List<Product> get popular {
    if (identical(products, _sampleProducts)) {
      return _samplePopular.map(product).toList();
    }
    final list = <Product>[
      ...products.where((p) => p.discountPercent != null && p.inStock),
      for (final id in _samplePopular)
        if (find(id) != null) find(id)!,
    ];
    final seen = <String>{};
    final unique = list.where((p) => seen.add(p.id)).toList();
    return (unique.isEmpty ? products : unique).take(8).toList();
  }
}
