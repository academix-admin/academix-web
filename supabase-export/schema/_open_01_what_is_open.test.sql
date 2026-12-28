-- Players 1-4 (dryrun/seed.sql): 1 is grown up in Nigeria, 2 is 15.
DELETE FROM public.features_table;
INSERT INTO public.features_table (features_active, features_checker, features_identity, country_control, language_control, age_control, gender_control)
SELECT true, n, '{"en": "x"}', jsonb_build_object('default', jsonb_build_object('ng', '{"value": true}'::jsonb, 'rw', jsonb_build_object('value', n = 'Features.withdraw'))), '{"en": {"en": {"value": true}}}',
  (SELECT jsonb_build_object('en', jsonb_object_agg(a::text, jsonb_build_object('value', a >= 18))) FROM generate_series(5, 99) a), '{"en": {"m": {"value": true}, "f": {"value": true}}}'
  FROM unnest(ARRAY['Features.quiz_taking', 'Features.top_up', 'Features.withdraw']) n;
UPDATE public.users_table SET users_dob = '1990-01-01' WHERE users_id IN (pg_temp.u(1), pg_temp.u(3));
UPDATE public.users_table SET users_dob = (current_date - interval '15 years')::date::text WHERE users_id = pg_temp.u(2);
DO $t$ DECLARE r jsonb; n int;
BEGIN
  ASSERT NOT has_table_privilege('authenticated', 'public.open_wait_table', 'SELECT') AND NOT has_function_privilege('authenticated', '_open_tell()', 'EXECUTE') AND NOT has_function_privilege('anon', 'open_tell_me(boolean)', 'EXECUTE') AND NOT has_function_privilege('authenticated', '_open_here(text, uuid, text)', 'EXECUTE'), 'closed';
  PERFORM pg_temp.as_user(1);
  r := what_is_open('ng'); ASSERT r = '{"games": true, "add": true, "out": true, "tell": true, "told": false}', r::text;
  r := what_is_open('rw'); ASSERT r - 'tell' - 'told' = '{"games": false, "add": false, "out": true}', r::text;
  r := what_is_open('us'); ASSERT NOT (r ->> 'games')::boolean, 'a country nobody opened: ' || r;
  PERFORM set_config('request.headers', '{"cf-ipcountry": "RW"}', true); r := what_is_open(); ASSERT NOT (r ->> 'games')::boolean AND (r ->> 'out')::boolean, 'from the address: ' || r;
  PERFORM set_config('request.headers', '', true);
  -- The switch itself.
  UPDATE features_table SET features_active = false WHERE features_checker <> 'Features.withdraw';
  r := what_is_open('ng'); ASSERT r - 'tell' - 'told' = '{"games": false, "add": false, "out": true}', r::text;
  ASSERT open_tell_me() ->> 'status' = 'Open.ok' AND open_tell_me() ->> 'status' = 'Open.ok', 'asked, twice is once'; ASSERT (what_is_open('ng') ->> 'told')::boolean, 'it is remembered';
  ASSERT open_tell_me(false) ->> 'told' = 'false', 'taken back'; ASSERT NOT (what_is_open('ng') ->> 'told')::boolean, 'taken back'; PERFORM open_tell_me();
  PERFORM pg_temp.as_user(2);
  ASSERT NOT (what_is_open('ng') ->> 'tell')::boolean AND open_tell_me() ->> 'status' = 'Open.adults', 'not under 18';
  -- Nobody is told while it is shut; once when it opens; asked again, told again another day.
  ASSERT _open_tell() = 0, 'still shut';
  UPDATE features_table SET features_active = true;
  PERFORM set_config('request.jwt.claims', '{}', true);
  n := _open_tell(); ASSERT n = 1 AND _open_tell() = 0, 'told ' || n;
  ASSERT (SELECT count(*) FROM notification_table WHERE kind = 'games_open' AND users_id = pg_temp.u(1)) = 1, 'the notice';
  -- A visitor: no account, nothing to tell.
  r := what_is_open('ng'); ASSERT r = '{"games": true, "add": true, "out": true, "tell": false, "told": false}', r::text;
  ASSERT open_tell_me() ->> 'status' = 'Open.sign_in', 'a visitor signs in first';
END $t$;
