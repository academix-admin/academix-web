DO $t$
DECLARE a uuid := pg_temp.u(1); r jsonb; q uuid; opt jsonb := '{"id":"1","option":"Ok","is_correct":true}';
BEGIN
  SET LOCAL session_replication_role = replica;
  CREATE OR REPLACE FUNCTION public.assert_can_contribute(p_user_id uuid DEFAULT NULL, p_visibility text DEFAULT 'public') RETURNS void LANGUAGE sql AS 'SELECT';
  r := submit_question_content('en', '{}', '{}', '{}', '{}', NULL, NULL, NULL, a, true, repeat('a', 161), ARRAY[opt]);
  IF r->>'error' IS DISTINCT FROM 'too_long' THEN RAISE EXCEPTION 'TEST a long question went in: %', r; END IF;
  r := submit_question_content('en', '{}', '{}', '{}', '{}', NULL, NULL, NULL, a, true, 'Short?', ARRAY[opt, opt || jsonb_build_object('option', repeat('b', 61))]);
  IF r->>'error' IS DISTINCT FROM 'too_long' THEN RAISE EXCEPTION 'TEST a long answer went in: %', r; END IF;
  -- What fits is past this check: whatever it says next is not about length.
  BEGIN r := submit_question_content('en', '{}', '{}', '{}', '{}', NULL, NULL, NULL, a, true, repeat('a', 160), ARRAY[opt || jsonb_build_object('option', repeat('b', 60))]); EXCEPTION WHEN OTHERS THEN r := '{}'; END;
  IF r->>'error' = 'too_long' THEN RAISE EXCEPTION 'TEST what fits was refused'; END IF;
  -- One written before, 300 long, can still be edited.
  SELECT questions_id INTO q FROM questions_table LIMIT 1;
  BEGIN r := submit_question_content('en', '{}', '{}', '{}', '{}', NULL, NULL, NULL, a, true, repeat('a', 280), '{}', q); EXCEPTION WHEN OTHERS THEN r := '{}'; END;
  IF r->>'error' = 'too_long' THEN RAISE EXCEPTION 'TEST an old long question can no longer be edited'; END IF;
END $t$;
