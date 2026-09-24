-- Generated identity candidates stay separate from reviewed ingredient aliases.
CREATE TABLE ingredient_alias_suggestions (
  id char(64) PRIMARY KEY,
  alias_key char(64) NOT NULL,
  research_version text NOT NULL,
  proposed_name text NOT NULL,
  source_ids jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ingredient_alias_lookup
  ON ingredient_alias_suggestions(alias_key, research_version);
