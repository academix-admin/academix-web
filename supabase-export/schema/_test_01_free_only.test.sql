-- The runner has already run the change on an empty list: the rows go in here, and the same change runs again.
DELETE FROM public.features_table;
INSERT INTO public.features_table (features_active, features_checker, features_identity, country_control, language_control, age_control, gender_control)
SELECT true, n, '{"en": "x"}', '{"en": {"ng": {"title": "Nigeria", "value": true}}, "default": {"ng": {"title": "Nigeria", "value": true}}}', '{"en": {"en": {"value": true}}}', '{"en": {}}', '{"en": {}}'
  FROM unnest(ARRAY['Features.quiz_taking', 'Features.top_up', 'Features.buy_in', 'Features.withdraw', 'Features.sign_in', 'Features.sign_up']) n;
DO $t$ DECLARE f text; v text; r jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role": "service_role"}', true);
  r := what_is_open('ng'); IF NOT ((r ->> 'games')::boolean AND (r ->> 'add')::boolean AND (r ->> 'out')::boolean) THEN RAISE EXCEPTION 'TEST before: %', r; END IF;
  UPDATE public.features_table SET features_active = false WHERE features_checker IN ('Features.quiz_taking', 'Features.top_up', 'Features.buy_in');
  PERFORM _credit_turn();
  r := what_is_open('ng'); IF (r ->> 'games')::boolean OR (r ->> 'add')::boolean OR NOT (r ->> 'out')::boolean THEN RAISE EXCEPTION 'TEST after: %', r; END IF;
  FOREACH f IN ARRAY ARRAY['Features.quiz_taking', 'Features.top_up', 'Features.buy_in'] LOOP
    SELECT status INTO v FROM gate_check(f, 'en', NULL, 'ng', NULL); IF v IS NULL THEN RAISE EXCEPTION 'TEST % is still on', f; END IF;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Features.withdraw', 'Features.sign_in', 'Features.sign_up'] LOOP
    SELECT status INTO v FROM gate_check(f, 'en', NULL, 'ng', NULL); IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST % went off (%)', f, v; END IF;
  END LOOP;
END $t$;
