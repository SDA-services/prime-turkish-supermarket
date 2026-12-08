-- Invoices, push messages and product pictures.

-- Tax invoices and credit notes. A simplified tax invoice (sale to a
-- consumer) needs no name or address of the customer, so an invoice holds no
-- personal data and stays when personal data is deleted. `lines` is JSON:
-- [{ name, unit, quantity, unitPrice, amount }]. Amounts include VAT.
CREATE TABLE invoices (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  number TEXT NOT NULL UNIQUE,
  kind TEXT NOT NULL CHECK (kind IN ('invoice', 'credit')),
  order_id INTEGER NOT NULL REFERENCES orders (id),
  -- For a credit note: the invoice it corrects.
  invoice_id INTEGER REFERENCES invoices (id),
  issued_at TEXT NOT NULL,
  lines TEXT NOT NULL,
  subtotal INTEGER NOT NULL,
  delivery_fee INTEGER NOT NULL,
  total INTEGER NOT NULL,
  vat_rate REAL NOT NULL,
  vat INTEGER NOT NULL,
  -- Seller details at the time of issue (name, address, TRN), as JSON.
  seller TEXT NOT NULL,
  reason TEXT
);
CREATE UNIQUE INDEX invoices_one_per_order ON invoices (order_id) WHERE kind = 'invoice';
CREATE INDEX invoices_order ON invoices (order_id);
CREATE INDEX invoices_issued ON invoices (issued_at);

-- Phones that receive push messages (Firebase Cloud Messaging tokens).
CREATE TABLE push_devices (
  token TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('customer', 'staff')),
  subject_id INTEGER NOT NULL,
  platform TEXT NOT NULL DEFAULT '',
  updated_at TEXT NOT NULL
);
CREATE INDEX push_devices_subject ON push_devices (role, subject_id);

-- What was really packed, e.g. 1.3 when 2 kg bananas were ordered but only
-- 1.3 kg were there. NULL: the ordered quantity. The customer pays only this.
ALTER TABLE order_items ADD COLUMN packed_quantity REAL;

-- Picture of a product stored in this server's picture store (key of the file).
ALTER TABLE products ADD COLUMN image_key TEXT;
