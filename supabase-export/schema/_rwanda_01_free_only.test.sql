-- The runner has already run the change on an empty list: the rows go in here, and the same change runs again.
DELETE FROM public.features_table;
INSERT INTO public.features_table (features_active, features_checker, features_identity, country_control, language_control, age_control, gender_control)
SELECT true, n, '{"en": "x"}', '{"en": {"ng": {"title": "Nigeria", "value": true}, "rw": {"title": "Rwanda", "value": true}}, "default": {"ng": {"title": "Nigeria", "value": true}, "rw": {"title": "Rwanda", "value": true}}}',
  '{"en": {"en": {"value": true}}}', '{"en": {}}', '{"en": {}}'
  FROM unnest(ARRAY['Features.quiz_taking', 'Features.top_up', 'Features.withdraw', 'Features.sign_in', 'Features.sign_up']) n;
UPDATE public.features_table f
   SET country_control = (SELECT jsonb_object_agg(l.key, CASE WHEN l.value ? 'rw' THEN jsonb_set(l.value, '{rw,value}', 'false') ELSE l.value END) FROM jsonb_each(f.country_control) l)
 WHERE f.features_checker IN ('Features.quiz_taking', 'Features.top_up');
DO $t$ DECLARE f text; v text;
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role": "service_role"}', true);
  -- People there can still take their money out: that is _rwanda_02, decided by itself.
  IF (SELECT status FROM gate_check('Features.withdraw', 'en', NULL, 'rw', NULL)) IS NOT NULL THEN RAISE EXCEPTION 'TEST withdrawing went off too'; END IF;
  FOREACH f IN ARRAY ARRAY['Features.quiz_taking', 'Features.top_up'] LOOP
    SELECT status INTO v FROM gate_check(f, 'en', NULL, 'rw', NULL);
    IF v IS DISTINCT FROM 'Feature.unavailable' THEN RAISE EXCEPTION 'TEST % is still on in Rwanda (%)', f, v; END IF;
    SELECT status INTO v FROM gate_check(f, 'en', NULL, 'ng', NULL);
    IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST % is off in Nigeria (%)', f, v; END IF;
  END LOOP;
  SELECT status INTO v FROM gate_check('Features.sign_in', 'en', NULL, 'rw', NULL);
  IF v IS NOT NULL THEN RAISE EXCEPTION 'TEST signing in is off in Rwanda (%)', v; END IF;
  IF (SELECT country_control -> 'default' -> 'rw' FROM features_table WHERE features_checker = 'Features.top_up') <> '{"title": "Rwanda", "value": false}' THEN RAISE EXCEPTION 'TEST the name was lost'; END IF;
END $t$;
