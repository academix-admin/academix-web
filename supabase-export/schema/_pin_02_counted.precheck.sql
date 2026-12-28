-- One row, all true.
SELECT to_regprocedure('public.pin_take_try(uuid)') IS NULL AS name_free,
  (SELECT count(*) = 3 FROM information_schema.columns WHERE table_schema = 'personal' AND table_name = 'users_login_pin_table' AND column_name IN ('pin_hash', 'failed_attempts', 'locked_until')) AS columns_known;
