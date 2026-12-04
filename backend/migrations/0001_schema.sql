-- Tables of the shop. Money is stored in fils (1/100 AED), times as UTC text.

CREATE TABLE store (
  id INTEGER PRIMARY KEY CHECK (id = 1),
  name TEXT NOT NULL,
  is_open INTEGER NOT NULL DEFAULT 1,
  free_delivery_from INTEGER NOT NULL DEFAULT 3000,
  delivery_fee INTEGER NOT NULL DEFAULT 500,
  updated_at TEXT NOT NULL
);

-- The store owner and other people who may use the dashboard.
CREATE TABLE owners (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  email TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL DEFAULT '',
  password_hash TEXT NOT NULL,
  failed_logins INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT,
  created_at TEXT NOT NULL
);

-- Riders and packers. Accounts are created in the dashboard only.
CREATE TABLE staff (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  staff_code TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  phone TEXT NOT NULL DEFAULT '',
  role TEXT NOT NULL DEFAULT 'rider' CHECK (role IN ('rider', 'packer', 'both')),
  password_hash TEXT NOT NULL,
  active INTEGER NOT NULL DEFAULT 1,
  online INTEGER NOT NULL DEFAULT 0,
  share_location INTEGER NOT NULL DEFAULT 1,
  accept_calls INTEGER NOT NULL DEFAULT 1,
  lat REAL,
  lng REAL,
  located_at TEXT,
  failed_logins INTEGER NOT NULL DEFAULT 0,
  locked_until TEXT,
  created_at TEXT NOT NULL
);

-- Logins. Only a fingerprint of the token is stored, never the token itself.
CREATE TABLE sessions (
  token_hash TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('owner', 'staff')),
  subject_id INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);
CREATE INDEX sessions_subject ON sessions (role, subject_id);

CREATE TABLE categories (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  short_name TEXT NOT NULL,
  tint TEXT NOT NULL DEFAULT '#E8EBE0',
  sort INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE products (
  id TEXT PRIMARY KEY,
  category_id TEXT NOT NULL REFERENCES categories (id),
  name TEXT NOT NULL,
  unit TEXT NOT NULL,
  price INTEGER NOT NULL CHECK (price >= 0),
  old_price INTEGER,
  -- The CHECK makes an order fail as a whole when a product runs out.
  stock INTEGER NOT NULL DEFAULT 0 CHECK (stock >= 0),
  reorder_level INTEGER NOT NULL DEFAULT 5,
  visible INTEGER NOT NULL DEFAULT 1,
  image_url TEXT,
  sort INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);
CREATE INDEX products_category ON products (category_id, sort);

CREATE TABLE orders (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  code TEXT UNIQUE,
  tracking_token_hash TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'packing', 'ready', 'onway', 'arrived', 'delivered', 'returned', 'cancelled')),
  customer_name TEXT NOT NULL,
  customer_phone TEXT NOT NULL,
  area TEXT NOT NULL DEFAULT '',
  address TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  lat REAL,
  lng REAL,
  deliver_now INTEGER NOT NULL DEFAULT 1,
  slot_start TEXT,
  slot_end TEXT,
  subtotal INTEGER NOT NULL,
  delivery_fee INTEGER NOT NULL,
  total INTEGER NOT NULL,
  -- 'test' until a payment provider is connected, then 'pending' / 'paid' / 'refunded'.
  payment_status TEXT NOT NULL DEFAULT 'test',
  staff_id INTEGER REFERENCES staff (id),
  problem TEXT,
  handover TEXT,
  feedback TEXT,
  created_at TEXT NOT NULL,
  confirmed_at TEXT,
  packed_at TEXT,
  started_at TEXT,
  arrived_at TEXT,
  finished_at TEXT
);
CREATE INDEX orders_status ON orders (status, created_at);
CREATE INDEX orders_staff ON orders (staff_id, status);
CREATE INDEX orders_created ON orders (created_at);

-- Name and price are copied into the order, so later price changes do not
-- alter old orders.
CREATE TABLE order_items (
  order_id INTEGER NOT NULL REFERENCES orders (id),
  product_id TEXT NOT NULL,
  name TEXT NOT NULL,
  unit TEXT NOT NULL,
  price INTEGER NOT NULL,
  quantity INTEGER NOT NULL CHECK (quantity > 0),
  state TEXT NOT NULL DEFAULT 'open' CHECK (state IN ('open', 'packed', 'replaced', 'removed')),
  replacement_id TEXT,
  replacement_name TEXT,
  replacement_unit TEXT,
  replacement_price INTEGER,
  PRIMARY KEY (order_id, product_id)
);

-- A rider who passed on an order does not get it offered again.
CREATE TABLE order_declines (
  order_id INTEGER NOT NULL REFERENCES orders (id),
  staff_id INTEGER NOT NULL REFERENCES staff (id),
  reason TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (order_id, staff_id)
);

-- Chats. thread is 'order:<id>' (customer and rider) or 'staff:<id>' (store and rider).
CREATE TABLE messages (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  thread TEXT NOT NULL,
  sender TEXT NOT NULL CHECK (sender IN ('customer', 'staff', 'store', 'system')),
  body TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX messages_thread ON messages (thread, id);

INSERT INTO store (id, name, is_open, updated_at) VALUES (1, 'baqala Marina', 1, '2026-01-01T00:00:00.000Z');
