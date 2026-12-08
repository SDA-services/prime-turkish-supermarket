-- Payments through Stripe. Amounts in fils, like everywhere else.
ALTER TABLE orders ADD COLUMN payment_intent_id TEXT;
ALTER TABLE orders ADD COLUMN payment_method TEXT;
ALTER TABLE orders ADD COLUMN amount_authorized INTEGER NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN amount_captured INTEGER NOT NULL DEFAULT 0;
ALTER TABLE orders ADD COLUMN amount_refunded INTEGER NOT NULL DEFAULT 0;
CREATE UNIQUE INDEX orders_payment_intent ON orders (payment_intent_id);
CREATE INDEX orders_payment_status ON orders (payment_status, created_at);

-- Every refund the store owner made, with the reason.
CREATE TABLE refunds (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  order_id INTEGER NOT NULL REFERENCES orders (id),
  stripe_refund_id TEXT NOT NULL,
  amount INTEGER NOT NULL CHECK (amount > 0),
  reason TEXT NOT NULL,
  status TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX refunds_order ON refunds (order_id);
