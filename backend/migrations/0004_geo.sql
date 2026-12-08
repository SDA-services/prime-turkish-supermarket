-- Address searches per caller and minute, to keep the shop's Google bill small.
CREATE TABLE geo_calls (
  key TEXT PRIMARY KEY,
  n INTEGER NOT NULL DEFAULT 0
);
