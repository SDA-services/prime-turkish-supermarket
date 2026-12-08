-- Customer accounts (Sign in with Apple / Google), protected personal data,
-- deletion after a set time, two-step login for the owner, audit log.

-- Customers. `identity` is a keyed hash of "provider:account id", so the
-- database holds no readable Apple or Google id. `profile` (name, phone,
-- e-mail) and the saved address are encrypted (see src/vault.js).
CREATE TABLE customers (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  identity TEXT NOT NULL UNIQUE,
  provider TEXT NOT NULL CHECK (provider IN ('apple', 'google', 'demo')),
  profile TEXT,
  address TEXT,
  -- Apple refresh token (encrypted), only to revoke the Apple login when the
  -- customer deletes the account, as Apple requires.
  provider_token TEXT,
  created_at TEXT NOT NULL,
  last_login_at TEXT NOT NULL
);

-- Sessions now also for customers. SQLite cannot change a CHECK, so the table is rebuilt.
CREATE TABLE sessions_new (
  token_hash TEXT PRIMARY KEY,
  role TEXT NOT NULL CHECK (role IN ('owner', 'staff', 'customer')),
  subject_id INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL
);
INSERT INTO sessions_new SELECT token_hash, role, subject_id, created_at, expires_at FROM sessions;
DROP TABLE sessions;
ALTER TABLE sessions_new RENAME TO sessions;
CREATE INDEX sessions_subject ON sessions (role, subject_id);

-- Orders: personal data moves into one encrypted field. The old plain
-- columns stay empty for new orders. `pii_removed_at` marks orders whose
-- personal data was deleted (time limit or account deletion).
ALTER TABLE orders ADD COLUMN customer_id INTEGER REFERENCES customers (id);
ALTER TABLE orders ADD COLUMN pii TEXT;
ALTER TABLE orders ADD COLUMN pii_removed_at TEXT;
CREATE INDEX orders_customer ON orders (customer_id);
CREATE INDEX orders_finished ON orders (finished_at);

-- Two-step login (TOTP) for the owner. The secret is encrypted.
ALTER TABLE owners ADD COLUMN totp TEXT;
ALTER TABLE owners ADD COLUMN totp_on INTEGER NOT NULL DEFAULT 0;

-- Who did what in the dashboard (refunds, cancellations, team accounts, settings).
CREATE TABLE audit_log (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  at TEXT NOT NULL,
  actor TEXT NOT NULL,
  action TEXT NOT NULL,
  target TEXT NOT NULL DEFAULT '',
  detail TEXT NOT NULL DEFAULT ''
);
CREATE INDEX audit_at ON audit_log (at);

