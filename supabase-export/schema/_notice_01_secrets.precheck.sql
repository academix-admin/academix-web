-- One row, all true: the name is free, we may add a trigger to the sign-in table, and the list of kinds is the one this file extends.
SELECT to_regprocedure('public._notify_on_secret()') IS NULL AS name_free,
  has_table_privilege('auth.users', 'TRIGGER') AS may_add_trigger,
  (SELECT pg_get_constraintdef(oid) LIKE '%games_open%' AND pg_get_constraintdef(oid) NOT LIKE '%password_changed%'
          AND (length(pg_get_constraintdef(oid)) - length(replace(pg_get_constraintdef(oid), '::text', ''))) / 6 = 18
     FROM pg_constraint WHERE conname = 'notification_table_kind_check') AS kinds_as_expected;
