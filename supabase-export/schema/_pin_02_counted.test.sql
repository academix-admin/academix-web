DO $t$
DECLARE a uuid := pg_temp.u(1); r jsonb; i int;
BEGIN
  SET LOCAL session_replication_role = replica;
  ASSERT public.pin_take_try(pg_temp.u(2)) ->> 'state' = 'none', 'no PIN row';
  INSERT INTO personal.users_login_pin_table (users_id, pin_hash, failed_attempts) VALUES (a, '$2a$10$x', 0);
  FOR i IN 1..4 LOOP r := public.pin_take_try(a); ASSERT r ->> 'state' = 'go' AND (r ->> 'left')::int = 5 - i AND r ->> 'locked_until' IS NULL, r::text; END LOOP;
  r := public.pin_take_try(a); ASSERT r ->> 'state' = 'go' AND (r ->> 'left')::int = 0 AND r ->> 'locked_until' IS NOT NULL, 'the fifth may still be right: ' || r;
  r := public.pin_take_try(a); ASSERT r ->> 'state' = 'locked' AND r ->> 'pin_hash' IS NULL, 'the sixth is not looked at: ' || r;
  PERFORM public.pin_try_right(a); r := public.pin_take_try(a); ASSERT (r ->> 'left')::int = 4, 'a right PIN clears the count: ' || r;
  UPDATE personal.users_login_pin_table SET failed_attempts = 5, locked_until = now() - interval '1 second' WHERE users_id = a;
  r := public.pin_take_try(a); ASSERT r ->> 'state' = 'go' AND r ->> 'locked_until' IS NOT NULL, 'after the wait, one try at a time, as before: ' || r;
  UPDATE personal.users_login_pin_table SET pin_hash = '', locked_until = NULL WHERE users_id = a;
  ASSERT public.pin_take_try(a) ->> 'state' = 'unset', 'no PIN set';
  ASSERT NOT has_function_privilege('authenticated', 'public.pin_take_try(uuid)', 'EXECUTE') AND has_function_privilege('service_role', 'public.pin_take_try(uuid)', 'EXECUTE'), 'who may ask';
END $t$;
