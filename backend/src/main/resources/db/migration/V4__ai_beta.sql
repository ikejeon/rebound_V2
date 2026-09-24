CREATE TABLE beta_tokens (
  id uuid PRIMARY KEY,
  token_hash char(64) NOT NULL UNIQUE,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE beta_usage (
  token_id uuid NOT NULL REFERENCES beta_tokens(id),
  kind text NOT NULL CHECK (kind IN ('identify', 'explanation')),
  day date NOT NULL,
  calls integer NOT NULL DEFAULT 0,
  PRIMARY KEY (token_id, kind, day)
);
CREATE TABLE beta_minute_usage (
  token_id uuid NOT NULL REFERENCES beta_tokens(id),
  minute timestamptz NOT NULL,
  calls integer NOT NULL DEFAULT 0,
  PRIMARY KEY (token_id, minute)
);
CREATE TABLE ai_budget (
  month date PRIMARY KEY,
  reserved_micro_usd bigint NOT NULL DEFAULT 0,
  spent_micro_usd bigint NOT NULL DEFAULT 0
);
CREATE TABLE ai_budget_reservations (
  id uuid PRIMARY KEY,
  month date NOT NULL REFERENCES ai_budget(month),
  reserved_micro_usd bigint NOT NULL,
  actual_micro_usd bigint,
  provider text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE ai_sources (
  id char(64) PRIMARY KEY,
  content jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE ingredient_knowledge (
  cache_key char(64) PRIMARY KEY,
  content jsonb NOT NULL,
  expires_at timestamptz NOT NULL
);
CREATE TABLE formula_knowledge (
  revision char(64) PRIMARY KEY,
  cache_key char(64) NOT NULL,
  content jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);
CREATE INDEX formula_knowledge_lookup ON formula_knowledge(cache_key, created_at DESC);
CREATE TABLE research_leases (
  cache_key char(64) PRIMARY KEY,
  owner uuid NOT NULL,
  lease_until timestamptz NOT NULL
);
