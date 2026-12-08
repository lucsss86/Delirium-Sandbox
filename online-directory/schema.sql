CREATE TABLE IF NOT EXISTS rooms (
  id TEXT PRIMARY KEY, token TEXT NOT NULL, address TEXT NOT NULL, port INTEGER NOT NULL,
  name TEXT NOT NULL, players INTEGER NOT NULL, mode INTEGER NOT NULL, map TEXT NOT NULL,
  protocol INTEGER NOT NULL, country TEXT NOT NULL, region TEXT NOT NULL, expires INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS rooms_expiry ON rooms(expires);
CREATE INDEX IF NOT EXISTS rooms_protocol ON rooms(protocol,expires);
CREATE INDEX IF NOT EXISTS rooms_address ON rooms(address,expires);
