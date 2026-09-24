CREATE TABLE data_packs (
  version text PRIMARY KEY,
  content_hash text NOT NULL,
  imported_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE ingredients (
  version text NOT NULL,
  id text NOT NULL,
  canonical_name text NOT NULL,
  aliases jsonb NOT NULL,
  identity_source text NOT NULL,
  PRIMARY KEY (version, id)
);
CREATE TABLE evidence (
  id text PRIMARY KEY,
  content jsonb NOT NULL
);
CREATE TABLE formula_versions (
  id text PRIMARY KEY,
  barcode text,
  market text NOT NULL,
  status text NOT NULL CHECK (status IN ('candidate', 'source_checked')),
  content_hash text NOT NULL,
  content jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX formula_barcode_market ON formula_versions(barcode, market);
CREATE TABLE assessment_models (
  version text PRIMARY KEY,
  content_hash text NOT NULL,
  content jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
-- Candidate intake is separate from publishing; importing cannot approve a formula.
CREATE TABLE import_jobs (
  id uuid PRIMARY KEY,
  source text NOT NULL,
  content_hash text NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','running','complete','failed')),
  checkpoint integer NOT NULL DEFAULT 0,
  attempts integer NOT NULL DEFAULT 0,
  lease_until timestamptz,
  error text,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE source_observations (
  id bigserial PRIMARY KEY,
  job_id uuid NOT NULL REFERENCES import_jobs(id),
  source_key text NOT NULL,
  content_hash text NOT NULL,
  content jsonb NOT NULL,
  observed_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (source_key, content_hash)
);
-- Personal profiles, photographs, and assessment requests are intentionally not stored.
