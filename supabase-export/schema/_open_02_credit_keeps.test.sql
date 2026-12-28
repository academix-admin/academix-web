-- The switches as _open_01's test has them: on in Nigeria.
DELETE FROM public.features_table;
INSERT INTO public.features_table (features_active, features_checker, features_identity, country_control, language_control, age_control, gender_control)
SELECT true, n, '{"en": "x"}', jsonb_build_object('default', jsonb_build_object('ng', '{"value": true}'::jsonb, 'rw', jsonb_build_object('value', n = 'Features.withdraw'))), '{"en": {"en": {"value": true}}}',
  (SELECT jsonb_build_object('en', jsonb_object_agg(a::text, jsonb_build_object('value', a >= 18))) FROM generate_series(5, 99) a), '{"en": {"m": {"value": true}, "f": {"value": true}}}'
  FROM unnest(ARRAY['Features.quiz_taking', 'Features.top_up', 'Features.withdraw']) n;
UPDATE public.users_table SET users_dob = '1990-01-01' WHERE users_id IN (pg_temp.u(1), pg_temp.u(3));
UPDATE public.users_table SET users_dob = (current_date - interval '15 years')::date::text WHERE users_id = pg_temp.u(2);
INSERT INTO public.credit_pot_table (pot, balance) SELECT p, 1000 FROM unnest(ARRAY['promo', 'streak', 'mission', 'invite']) p ON CONFLICT (pot) DO UPDATE SET balance = 1000;
DO $t$
DECLARE a uuid; b uuid; r record; j jsonb;
BEGIN
  IF NOT _games_open_for(pg_temp.u(1)) THEN RAISE EXCEPTION 'games should be open in Nigeria'; END IF;
  INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, users_id, redeem_code_expires) VALUES ('OPEN1', 50, pg_temp.u(1), now() + interval '7 days') RETURNING redeem_code_id INTO a;
  IF (SELECT redeem_code_expires FROM redeem_code_table WHERE redeem_code_id = a) IS NULL THEN RAISE EXCEPTION 'open: it should run out'; END IF;
  UPDATE features_table SET features_active = false WHERE features_checker = 'Features.quiz_taking';
END $t$;
DO $t$
DECLARE a uuid; b uuid; r record; j jsonb;
BEGIN
  INSERT INTO redeem_code_table (redeem_code_value, redeem_code_amount, users_id, redeem_code_expires) VALUES ('SHUT1', 50, pg_temp.u(1), now() + interval '7 days') RETURNING redeem_code_id INTO b;
  SELECT * INTO r FROM redeem_code_table WHERE redeem_code_id = b; IF r.redeem_code_expires IS NOT NULL OR r.redeem_code_kept <> interval '7 days' THEN RAISE EXCEPTION 'shut: it should wait: %', r; END IF;
  j := _credit_turn(); IF (j->>'kept')::int < 1 OR (j->>'going')::int <> 0 THEN RAISE EXCEPTION 'shutting: %', j; END IF;
  j := _credit_turn(); IF (j->>'kept')::int <> 0 THEN RAISE EXCEPTION 'shut twice: %', j; END IF;
  UPDATE features_table SET features_active = true WHERE features_checker = 'Features.quiz_taking';
END $t$;
DO $t$
DECLARE j jsonb;
BEGIN
  j := _credit_turn(); IF (j->>'going')::int < 2 THEN RAISE EXCEPTION 'opening: %', j; END IF;
  IF EXISTS (SELECT 1 FROM redeem_code_table WHERE redeem_code_value IN ('OPEN1', 'SHUT1') AND (redeem_code_expires <> now() + interval '7 days' OR redeem_code_kept IS NOT NULL)) THEN RAISE EXCEPTION 'not seven days from opening'; END IF;
  j := _credit_turn(); IF (j->>'going')::int <> 0 THEN RAISE EXCEPTION 'opened twice: %', j; END IF;
END $t$;
