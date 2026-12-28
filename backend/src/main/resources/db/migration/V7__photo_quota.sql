-- Reading a label photo with AI has its own daily limit.
ALTER TABLE beta_usage DROP CONSTRAINT beta_usage_kind_check;
ALTER TABLE beta_usage ADD CONSTRAINT beta_usage_kind_check
  CHECK (kind IN ('identify', 'explanation', 'photo'));
