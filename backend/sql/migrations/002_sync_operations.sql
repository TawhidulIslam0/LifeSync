CREATE TABLE IF NOT EXISTS sync_operations (
  user_id TEXT NOT NULL,
  op_id TEXT NOT NULL,
  method TEXT NOT NULL,
  path TEXT NOT NULL,
  request_hash TEXT,
  status_code INTEGER NOT NULL DEFAULT 200,
  response_json JSONB NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, op_id)
);

CREATE INDEX IF NOT EXISTS idx_sync_operations_created_at
  ON sync_operations (created_at);