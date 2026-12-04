-- Sample catalogue: the same 6 categories and 30 products the apps show.
-- Replace with the shop's real products (dashboard or SQL) before going live.

INSERT INTO categories (id, name, short_name, tint, sort) VALUES
  ('fruitveg', 'Fruits & Vegetables', 'Fruits & Veg', '#D9F7DD', 0),
  ('bakery', 'Bakery', 'Bakery', '#FDEFB8', 1),
  ('meatfish', 'Meat & Fish', 'Meat & Fish', '#FDD9C7', 2),
  ('dairy', 'Dairy & Eggs', 'Dairy & Eggs', '#D5ECFA', 3),
  ('dates', 'Dates & Nuts', 'Dates & Nuts', '#E6F5B5', 4),
  ('drinks', 'Juices & Water', 'Drinks', '#FBD3D6', 5);

INSERT INTO products (id, category_id, name, unit, price, old_price, stock, reorder_level, sort, updated_at) VALUES
  ('banana', 'fruitveg', 'Bananas', '1 kg', 525, 650, 40, 8, 0, '2026-01-01T00:00:00.000Z'),
  ('apple', 'fruitveg', 'Red Apples', '1 kg', 750, NULL, 24, 8, 1, '2026-01-01T00:00:00.000Z'),
  ('strawberry', 'fruitveg', 'Strawberries', '250 g', 1150, 1400, 18, 8, 2, '2026-01-01T00:00:00.000Z'),
  ('orange', 'fruitveg', 'Oranges', '1 kg', 600, NULL, 30, 8, 3, '2026-01-01T00:00:00.000Z'),
  ('avocado', 'fruitveg', 'Avocados', '2 pieces', 900, NULL, 12, 8, 4, '2026-01-01T00:00:00.000Z'),
  ('pear', 'fruitveg', 'Pears', '1 kg', 825, NULL, 20, 8, 5, '2026-01-01T00:00:00.000Z'),
  ('tomato', 'fruitveg', 'Tomatoes', '1 kg', 450, NULL, 35, 8, 6, '2026-01-01T00:00:00.000Z'),
  ('carrot', 'fruitveg', 'Carrots', '1 kg', 395, NULL, 28, 8, 7, '2026-01-01T00:00:00.000Z'),
  ('cucumber', 'fruitveg', 'Cucumbers', '500 g', 425, NULL, 22, 8, 8, '2026-01-01T00:00:00.000Z'),
  ('pepper', 'fruitveg', 'Bell Peppers', '500 g', 725, 875, 16, 8, 9, '2026-01-01T00:00:00.000Z'),
  ('loaf', 'bakery', 'Farmhouse Loaf', '400 g', 950, NULL, 40, 8, 10, '2026-01-01T00:00:00.000Z'),
  ('baguette', 'bakery', 'Baguette', '250 g', 450, NULL, 24, 8, 11, '2026-01-01T00:00:00.000Z'),
  ('bun', 'bakery', 'Sesame Buns', '4 pieces', 600, 750, 18, 8, 12, '2026-01-01T00:00:00.000Z'),
  ('donut', 'bakery', 'Glazed Donuts', '2 pieces', 700, NULL, 30, 8, 13, '2026-01-01T00:00:00.000Z'),
  ('steak', 'meatfish', 'Beef Steak', '300 g', 3400, NULL, 12, 8, 14, '2026-01-01T00:00:00.000Z'),
  ('fish', 'meatfish', 'Sea Bream', '1 piece', 2600, NULL, 20, 8, 15, '2026-01-01T00:00:00.000Z'),
  ('drumstick', 'meatfish', 'Chicken Drumsticks', '500 g', 1800, 2200, 35, 8, 16, '2026-01-01T00:00:00.000Z'),
  ('salmon', 'meatfish', 'Salmon Fillet', '200 g', 2900, NULL, 28, 8, 17, '2026-01-01T00:00:00.000Z'),
  ('milk', 'dairy', 'Fresh Milk', '1 L', 575, NULL, 22, 8, 18, '2026-01-01T00:00:00.000Z'),
  ('eggs', 'dairy', 'Free-Range Eggs', '12 pieces', 1325, NULL, 16, 8, 19, '2026-01-01T00:00:00.000Z'),
  ('cheese', 'dairy', 'Cheddar Cheese', '200 g', 1450, 1700, 40, 8, 20, '2026-01-01T00:00:00.000Z'),
  ('yogurt', 'dairy', 'Strawberry Yogurt', '150 g', 625, NULL, 24, 8, 21, '2026-01-01T00:00:00.000Z'),
  ('dates', 'dates', 'Medjool Dates', '500 g', 2450, NULL, 18, 8, 22, '2026-01-01T00:00:00.000Z'),
  ('almonds', 'dates', 'Almonds', '250 g', 1850, 2200, 30, 8, 23, '2026-01-01T00:00:00.000Z'),
  ('walnuts', 'dates', 'Walnuts', '250 g', 2100, NULL, 12, 8, 24, '2026-01-01T00:00:00.000Z'),
  ('pistachios', 'dates', 'Pistachios', '250 g', 2600, NULL, 20, 8, 25, '2026-01-01T00:00:00.000Z'),
  ('juice', 'drinks', 'Orange Juice', '1 L', 1100, NULL, 35, 8, 26, '2026-01-01T00:00:00.000Z'),
  ('applejuice', 'drinks', 'Apple Juice', '1 L', 950, 1150, 28, 8, 27, '2026-01-01T00:00:00.000Z'),
  ('water', 'drinks', 'Still Water', '1.5 L', 150, NULL, 22, 8, 28, '2026-01-01T00:00:00.000Z'),
  ('can', 'drinks', 'Sparkling Water', '330 ml', 300, NULL, 16, 8, 29, '2026-01-01T00:00:00.000Z');
