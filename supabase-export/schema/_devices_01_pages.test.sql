-- The mirror's export leaves out this table's automatic number; the live one has it.
ALTER TABLE public.security_audit_log ALTER COLUMN audit_id SET DEFAULT nextval('public.security_audit_log_audit_id_seq');
CREATE TEMP TABLE who ON COMMIT DROP AS SELECT 1 AS n; GRANT ALL ON who TO PUBLIC;
DO $$
DECLARE me uuid; other uuid; here uuid := gen_random_uuid(); a jsonb; b jsonb; c jsonb; e jsonb; seen int;
BEGIN
  PERFORM pg_temp.as_user(5); other := auth.uid();
  PERFORM pg_temp.as_user(4); me := auth.uid();
  RESET ROLE;
  -- This phone, 44 others an hour apart, 6 of them older than a month; and somebody else's.
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at, ip, user_agent, refreshed_at) VALUES (here, me, now() - interval '90 days', now() - interval '80 days', '102.89.1.1', 'Chrome/1 Windows', NULL);
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at, ip, user_agent, refreshed_at)
    SELECT gen_random_uuid(), me, now() - interval '200 days', now() - interval '200 days', '102.89.1.2', 'Chrome/1 Android', (now() AT TIME ZONE 'UTC') - make_interval(hours => i) FROM generate_series(1, 38) i;
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at, ip, user_agent) SELECT gen_random_uuid(), me, now() - make_interval(days => 40), now() - interval '40 days', NULL, NULL FROM generate_series(1, 6);
  INSERT INTO auth.sessions (id, user_id, created_at, updated_at) VALUES (gen_random_uuid(), other, now() - interval '99 days', now() - interval '99 days');
  INSERT INTO public.session_devices (session_id, user_id, device_name, platform) VALUES (here, me, 'Pixel 8', 'android');

  PERFORM pg_temp.as_user(4);
  PERFORM set_config('request.jwt.claims', (current_setting('request.jwt.claims')::jsonb || jsonb_build_object('session_id', here))::text, true);
  a := my_devices();
  ASSERT a ->> 'status' = 'Devices.ok' AND (a -> 'here' ->> 'id')::uuid = here AND a -> 'here' ->> 'device_name' = 'Pixel 8', 'this device: ' || (a -> 'here');
  ASSERT (a ->> 'total')::int = 45 AND (a ->> 'unused')::int = 6, 'counts: ' || (a ->> 'total') || ' ' || (a ->> 'unused');
  ASSERT jsonb_array_length(a -> 'devices') = 20 AND (a ->> 'more')::boolean, 'first page';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(a -> 'devices') x WHERE (x ->> 'id')::uuid = here), 'this device is not among the others';
  b := my_devices(jsonb_build_object('at', a -> 'devices' -> 19 ->> 'used_at', 'id', a -> 'devices' -> 19 ->> 'id'));
  c := my_devices(jsonb_build_object('at', b -> 'devices' -> 19 ->> 'used_at', 'id', b -> 'devices' -> 19 ->> 'id'));
  ASSERT jsonb_array_length(b -> 'devices') = 20 AND jsonb_array_length(c -> 'devices') = 4 AND NOT (c ->> 'more')::boolean, 'the last page: ' || jsonb_array_length(c -> 'devices');
  SELECT count(DISTINCT x ->> 'id') INTO seen FROM jsonb_array_elements((a -> 'devices') || (b -> 'devices') || (c -> 'devices')) x;
  ASSERT seen = 44, 'each once: ' || seen;
  ASSERT jsonb_array_length(my_devices(NULL, 500) -> 'devices') = 44 AND jsonb_array_length(my_devices(NULL, 0) -> 'devices') = 1, 'the page size has bounds';

  e := end_unused_devices();
  ASSERT (e ->> 'ended')::int = 6, 'ended: ' || e; ASSERT (end_unused_devices() ->> 'ended')::int = 0, 'again: none left';
  a := my_devices(); ASSERT (a ->> 'total')::int = 39 AND (a -> 'here' ->> 'id')::uuid = here, 'this device stays, though it is old';
  RESET ROLE;
  ASSERT (SELECT count(*) FROM auth.sessions WHERE user_id = other) = 1, 'nobody else is touched';
  ASSERT (SELECT count(*) FROM public.security_audit_log WHERE event_type = 'session.revoked_unused' AND users_id = me) = 1, 'written down once';

  -- A sign-in that does not say which device it is may end nothing.
  PERFORM pg_temp.as_user(4); PERFORM set_config('request.jwt.claims', (current_setting('request.jwt.claims')::jsonb - 'session_id')::text, true);
  BEGIN PERFORM end_unused_devices(); ASSERT false, 'must refuse'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  RESET ROLE;
  ASSERT NOT has_function_privilege('anon', 'public.my_devices(jsonb, integer)', 'execute') AND NOT has_function_privilege('anon', 'public.end_unused_devices()', 'execute'), 'visitors may call neither';
END $$;
