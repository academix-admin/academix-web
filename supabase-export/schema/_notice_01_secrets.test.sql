DO $t$
DECLARE told int; h text := '$2a$10$one'; 
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO auth.users (id, encrypted_password, created_at) VALUES (pg_temp.u(1), 'a', now() - interval '9 days'), (pg_temp.u(2), '', now()), (pg_temp.u(3), '', now() - interval '9 days')
    ON CONFLICT (id) DO UPDATE SET encrypted_password = excluded.encrypted_password, created_at = excluded.created_at;
  INSERT INTO personal.users_login_pin_table (users_id, pin_hash) VALUES (pg_temp.u(1), h), (pg_temp.u(2), NULL) ON CONFLICT (users_id) DO UPDATE SET pin_hash = excluded.pin_hash, withdraw_hold_until = NULL;
  DELETE FROM public.notification_table WHERE kind IN ('password_changed', 'pin_changed');
  SET LOCAL session_replication_role = origin;

  -- The same password, or anything else about the account: nobody is told.
  UPDATE auth.users SET encrypted_password = 'a' WHERE id = pg_temp.u(1); UPDATE auth.users SET updated_at = now() WHERE id = pg_temp.u(1);
  UPDATE personal.users_login_pin_table SET failed_attempts = 3 WHERE users_id = pg_temp.u(1);
  ASSERT NOT EXISTS (SELECT 1 FROM public.notification_table WHERE kind IN ('password_changed', 'pin_changed')), 'nothing changed, nobody told';

  UPDATE auth.users SET encrypted_password = 'b' WHERE id IN (pg_temp.u(1), pg_temp.u(2), pg_temp.u(3));
  ASSERT (SELECT array_agg(users_id ORDER BY users_id) FROM public.notification_table WHERE kind = 'password_changed') = (SELECT array_agg(x ORDER BY x) FROM unnest(ARRAY[pg_temp.u(1), pg_temp.u(3)]) x),
    'a changed password and a late first one are told; an account being made is not';

  -- A changed PIN is told; a first one is not; a forgotten one keeps its own notice.
  UPDATE personal.users_login_pin_table SET pin_hash = '$2a$10$two' WHERE users_id IN (pg_temp.u(1), pg_temp.u(2));
  ASSERT (SELECT count(*) = 1 AND bool_and(users_id = pg_temp.u(1)) FROM public.notification_table WHERE kind = 'pin_changed'), 'a changed PIN, once';
  DELETE FROM public.notification_table WHERE kind = 'pin_changed';
  UPDATE personal.users_login_pin_table SET pin_hash = '$2a$10$three', withdraw_hold_until = now() + interval '1 day' WHERE users_id = pg_temp.u(1);
  ASSERT NOT EXISTS (SELECT 1 FROM public.notification_table WHERE kind = 'pin_changed'), 'a reset is told by pin_reset only';

  -- A notice that cannot be written never stops the change.
  ALTER TABLE public.notification_table RENAME TO notification_table_away;
  UPDATE auth.users SET encrypted_password = 'c' WHERE id = pg_temp.u(1);
  ALTER TABLE public.notification_table_away RENAME TO notification_table;
  ASSERT (SELECT encrypted_password = 'c' FROM auth.users WHERE id = pg_temp.u(1)), 'the change itself stands';
  ASSERT NOT has_function_privilege('authenticated', 'public._notify_on_secret()', 'EXECUTE'), 'nobody calls it by hand';
END $t$;
