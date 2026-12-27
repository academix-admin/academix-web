-- 1 is the translator (French), 2 the French reviewer, 3 a player, 4 wrote and checked everything in English.
DO $t$
DECLARE en uuid := gen_random_uuid(); fr uuid := gen_random_uuid(); r jsonb; it jsonb; q uuid; o1 uuid; o2 uuid; o3 uuid; n int; i int; pool uuid := gen_random_uuid(); ok boolean; cat uuid; asked int := 0; kinds text := '';
        T constant uuid := '00000000-0000-0000-0000-0000000000f1';
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO language_table (language_id, language_code, language_identity, age_control_old, gender_control_old, age_control, gender_control) VALUES (en, 'en', '{"en":"English","fr":"Anglais"}', '{}', '{}', '{}', '{}'), (fr, 'fr', '{"en":"French","fr":"Français"}', '{}', '{}', '{}', '{}');
  INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a2', 'Roles.translator', '{"en":"T"}', 2), ('00000000-0000-0000-0000-0000000000a3', 'Roles.reviewer', '{"en":"R"}', 3);
  UPDATE users_table SET language_id = en, users_active = true;
  UPDATE users_table SET language_id = fr, roles_id = '00000000-0000-0000-0000-0000000000a2' WHERE users_id = pg_temp.u(1);
  UPDATE users_table SET language_id = fr, roles_id = '00000000-0000-0000-0000-0000000000a3' WHERE users_id = pg_temp.u(2);
  INSERT INTO role_grants (users_id, roles_id_to, role_grants_reason) VALUES (pg_temp.u(1), '00000000-0000-0000-0000-0000000000a2', 'RoleGrant.earned'), (pg_temp.u(2), '00000000-0000-0000-0000-0000000000a3', 'RoleGrant.earned');
  UPDATE topics_table SET topics_identity = '{"en":"Nigerian History"}', topics_visible = true; SELECT topic_category_id INTO cat FROM topics_table WHERE topics_id = T;
  INSERT INTO topic_category_table (topic_category_id, topic_category_identity, topic_category_visible, approval_status, topic_category_created_by, country_control, language_control, age_control, gender_control)
  VALUES (cat, '{"en":"History"}', true, '{"en":"Approval.approved"}', jsonb_build_object('en', pg_temp.u(4)), '{}', '{}', '{}', '{}');
  UPDATE questions_table SET questions_explanation = jsonb_build_object('en', 'Because it is so, says the book.'), questions_source = 'A book', language_control = '{"en":{"en":{"value":true},"fr":{"value":true}}}';
  INSERT INTO options_table (questions_id, options_is_correct, options_identity) SELECT questions_id, k = 1, jsonb_build_object('en', (ARRAY['Yes', 'No', '1960'])[k]) FROM questions_table, generate_series(1, 3) k;
  INSERT INTO topic_count_table (topics_id, n, good, practice) VALUES (T, 12, 12, 0) ON CONFLICT DO NOTHING; PERFORM _topic_games_roll();
  IF (SELECT games FROM topic_count_table WHERE topics_id = T) <> 2 THEN RAISE EXCEPTION 'TEST games are not counted'; END IF;

  -- Only a translator, and the pair first.
  PERFORM pg_temp.as_user(3);
  IF translate_home('en') ->> 'status' <> 'Translate.not_translator' OR translate_next() ->> 'status' <> 'Translate.not_translator' OR translate_check_next() ->> 'status' <> 'Translate.not_checker' THEN RAISE EXCEPTION 'TEST anybody translates'; END IF;
  PERFORM pg_temp.as_user(1);
  r := translate_home('en'); IF r ->> 'into' <> 'fr' OR r ->> 'from' IS NOT NULL OR jsonb_array_length(r -> 'languages') <> 2 THEN RAISE EXCEPTION 'TEST home %', r; END IF;
  IF translate_next() ->> 'status' <> 'Translate.pick_language' OR translate_set_from('fr') ->> 'status' <> 'Translate.bad_language' OR translate_set_from('xx') ->> 'status' <> 'Translate.bad_language' OR translate_set_from('EN') ->> 'status' <> 'Translate.saved' THEN RAISE EXCEPTION 'TEST picking the language'; END IF;

  -- The category's name, the topic's, then questions; five may wait until proven.
  FOR i IN 1..5 LOOP
    r := translate_next(); it := r -> 'item'; IF it IS NULL THEN RAISE EXCEPTION 'TEST nothing to translate at %: %', i, r; END IF;
    kinds := kinds || left(it ->> 'kind', 1);
    IF translate_next() -> 'item' ->> 'translation_id' <> it ->> 'translation_id' THEN RAISE EXCEPTION 'TEST two in hand'; END IF;
    IF it ->> 'kind' = 'question' THEN
      IF it::text ~ 'correct' OR jsonb_array_length(it -> 'source' -> 'options') <> 2 THEN RAISE EXCEPTION 'TEST the card says too much, or asks for a number: %', it; END IF;
      IF q IS NULL THEN
        SELECT content_id INTO q FROM content_translation_table WHERE translation_id = (it ->> 'translation_id')::uuid;
        IF translate_save((it ->> 'translation_id')::uuid, jsonb_build_object('text', 'Question ?')) ->> 'part' <> 'options' OR translate_save((it ->> 'translation_id')::uuid, jsonb_build_object('text', it -> 'source' ->> 'text')) ->> 'status' <> 'Translate.same' THEN RAISE EXCEPTION 'TEST took half a translation'; END IF;
        IF translate_save((it ->> 'translation_id')::uuid, jsonb_build_object('text', 'La question ?', 'why', 'Parce que le livre le dit.', 'options', jsonb_build_object(it #>> '{source,options,0,id}', 'Oui', it #>> '{source,options,1,id}', 'oui'))) ->> 'status' <> 'Translate.twice' THEN RAISE EXCEPTION 'TEST two answers the same'; END IF;
      END IF;
      r := translate_save((it ->> 'translation_id')::uuid, jsonb_build_object('text', 'La question ' || i || ' ?', 'why', 'Parce que le livre le dit.', 'options', jsonb_build_object(it #>> '{source,options,0,id}', 'Mot A', it #>> '{source,options,1,id}', 'Mot B')));
    ELSE r := translate_save((it ->> 'translation_id')::uuid, jsonb_build_object('text', 'Histoire')); END IF;
    IF r ->> 'status' <> 'Translate.sent' THEN RAISE EXCEPTION 'TEST save %: %', i, r; END IF;
  END LOOP;
  IF kinds <> 'ctqqq' THEN RAISE EXCEPTION 'TEST order %', kinds; END IF;
  IF translate_next() ->> 'status' <> 'Translate.wait_for_check' THEN RAISE EXCEPTION 'TEST an unproven translator goes on'; END IF;

  -- Waiting changes nothing live.
  IF (SELECT questions_identity ? 'fr' OR approval_status ? 'fr' FROM questions_table WHERE questions_id = q) THEN RAISE EXCEPTION 'TEST a waiting translation reached the question'; END IF;
  PERFORM pg_temp.as_user(3); SELECT count(*) INTO n FROM get_accepted_questions(pg_temp.u(3), T, 'fr', 'ng', '30', 'm'); IF n <> 0 THEN RAISE EXCEPTION 'TEST a waiting translation is played: %', n; END IF;
  -- Who translated them is not dealt them, in either language.
  PERFORM pg_temp.as_user(1); SELECT count(*) INTO n FROM get_accepted_questions(pg_temp.u(1), T, 'en', 'ng', '30', 'm'); IF n <> 9 THEN RAISE EXCEPTION 'TEST a translator is dealt what they translated: %', n; END IF;

  -- The reviewer: their language, not their own, only what they were shown.
  PERFORM pg_temp.as_user(2);
  IF (get_role_dashboard('en') ->> 'translations_waiting')::int <> 5 THEN RAISE EXCEPTION 'TEST the count %', get_role_dashboard('en') ->> 'translations_waiting'; END IF;
  IF translate_decide((SELECT translation_id FROM content_translation_table WHERE content_id = q), true) ->> 'status' <> 'Translate.not_yours' THEN RAISE EXCEPTION 'TEST decided unseen'; END IF;
  ok := false;
  FOR i IN 1..5 LOOP
    r := translate_check_next(); it := r -> 'item'; IF it IS NULL THEN RAISE EXCEPTION 'TEST nothing to check: %', r; END IF;
    IF NOT ok AND it ->> 'kind' = 'question' AND EXISTS (SELECT 1 FROM content_translation_table WHERE translation_id = (it ->> 'translation_id')::uuid AND content_id <> q) THEN
      ok := true;
      IF translate_decide((it ->> 'translation_id')::uuid, false, '') ->> 'status' <> 'Translate.reason' OR translate_decide((it ->> 'translation_id')::uuid, false, 'The second answer is not French.') ->> 'status' <> 'Translate.refused' THEN RAISE EXCEPTION 'TEST sending back'; END IF;
    ELSIF translate_decide((it ->> 'translation_id')::uuid, true) ->> 'status' <> 'Translate.approved' OR translate_decide((it ->> 'translation_id')::uuid, true) ->> 'status' <> 'Translate.done' THEN RAISE EXCEPTION 'TEST approving'; END IF;
  END LOOP;
  IF translate_check_next() ->> 'status' <> 'Translate.none' THEN RAISE EXCEPTION 'TEST still something to check'; END IF;
  IF NOT EXISTS (SELECT 1 FROM questions_table WHERE questions_id = q AND questions_identity ->> 'fr' LIKE 'La question %' AND approval_status = '{"en":"Approval.approved","fr":"Approval.approved"}' AND questions_created_by ->> 'fr' = pg_temp.u(1)::text
       AND questions_created_by ->> 'en' = pg_temp.u(4)::text AND questions_reviewed_by ->> 'fr' = pg_temp.u(2)::text AND questions_explanation ->> 'fr' IS NOT NULL) THEN RAISE EXCEPTION 'TEST not written: %', (SELECT to_jsonb(x) FROM questions_table x WHERE questions_id = q); END IF;
  IF (SELECT count(*) FROM options_table WHERE questions_id = q AND options_identity ->> 'fr' IN ('Mot A', 'Mot B', '1960')) <> 3 THEN RAISE EXCEPTION 'TEST answers'; END IF;
  IF (SELECT topics_identity ->> 'fr' FROM topics_table WHERE topics_id = T) <> 'Histoire' OR (SELECT topics_created_by ? 'fr' FROM topics_table WHERE topics_id = T) THEN RAISE EXCEPTION 'TEST the topic changed hands'; END IF;
  PERFORM pg_temp.as_user(3); SELECT count(*) INTO n FROM get_accepted_questions(pg_temp.u(3), T, 'fr', 'ng', '30', 'm'); IF n <> 2 THEN RAISE EXCEPTION 'TEST French players after: %', n; END IF;
  SELECT count(*) INTO n FROM get_accepted_questions(pg_temp.u(3), T, 'en', 'ng', '30', 'm'); IF n <> 12 THEN RAISE EXCEPTION 'TEST English players after: %', n; END IF;
  PERFORM pg_temp.as_user(2); SELECT count(*) INTO n FROM get_accepted_questions(pg_temp.u(2), T, 'en', 'ng', '30', 'm'); IF n <> 9 THEN RAISE EXCEPTION 'TEST a checker is dealt what they checked: %', n; END IF;

  -- Sent back: the reason, the words kept, and again.
  PERFORM pg_temp.as_user(1); r := translate_home('en');
  IF r #>> '{back,0,reason}' <> 'The second answer is not French.' OR (r ->> 'approved')::int <> 4 OR (r ->> 'proven')::boolean THEN RAISE EXCEPTION 'TEST home after %', r; END IF;
  it := translate_fix((r #>> '{back,0,translation_id}')::uuid) -> 'item'; IF it #>> '{words,text}' IS NULL OR it ->> 'state' <> 'taken' THEN RAISE EXCEPTION 'TEST fixing %', it; END IF;
  IF translate_save((it ->> 'translation_id')::uuid, it -> 'words') ->> 'status' <> 'Translate.sent' THEN RAISE EXCEPTION 'TEST sending again'; END IF;
  PERFORM pg_temp.as_user(2); it := translate_check_next() -> 'item'; PERFORM translate_decide((it ->> 'translation_id')::uuid, true);
  PERFORM pg_temp.as_user(1); IF NOT (translate_home('en') ->> 'proven')::boolean THEN RAISE EXCEPTION 'TEST five approved do not prove'; END IF;
  -- Skipping gives a different one; the skipped one is never dealt to them either.
  it := translate_next() -> 'item'; r := translate_next((it ->> 'translation_id')::uuid) -> 'item'; IF r ->> 'translation_id' = it ->> 'translation_id' THEN RAISE EXCEPTION 'TEST skip'; END IF;
  UPDATE platform_config_table SET config_value = '7' WHERE config_key = 'translate_daily';
  PERFORM translate_save((r ->> 'translation_id')::uuid, jsonb_build_object('text', 'La question 9 ?', 'why', 'Parce que le livre le dit.', 'options', jsonb_build_object(r #>> '{source,options,0,id}', 'A', r #>> '{source,options,1,id}', 'B')));
  IF translate_next() ->> 'status' <> 'Translate.enough_today' THEN RAISE EXCEPTION 'TEST no daily limit: %', translate_next(); END IF;

  -- A game: what a player wrote, checked or translated goes, whoever drew it; unless it would be left short.
  INSERT INTO pools_table (pools_id, topics_id, challenge_id, pools_status) VALUES (pool, T, '00000000-0000-0000-0000-0000000000e2', 'Pools.active');
  INSERT INTO pools_members_table (pools_id, users_id) VALUES (pool, pg_temp.u(1)), (pool, pg_temp.u(3));
  UPDATE questions_table SET questions_created_by = jsonb_build_object('en', pg_temp.u(3)) WHERE questions_id = (SELECT questions_id FROM questions_table WHERE NOT questions_id = ANY (_questions_seen(ARRAY[pg_temp.u(1)], T)) LIMIT 1);
  UPDATE challenge_table SET challenge_question_count = 5 WHERE challenge_id = '00000000-0000-0000-0000-0000000000e2';
  INSERT INTO pools_question_table (pools_id, questions_id, users_id) SELECT pool, questions_id, pg_temp.u(3) FROM questions_table WHERE topics_id = T;
  PERFORM prepare_pools_questions(pool);
  SELECT count(*), count(*) FILTER (WHERE questions_id = ANY (_questions_seen(ARRAY[pg_temp.u(1)], T)) OR EXISTS (SELECT 1 FROM questions_table x WHERE x.questions_id = p.questions_id AND x.questions_created_by ->> 'en' = pg_temp.u(3)::text)) INTO n, i FROM pools_question_table p WHERE pools_id = pool;
  IF n <> 5 OR i <> 0 THEN RAISE EXCEPTION 'TEST the game has % questions, % known to a player', n, i; END IF;
  DELETE FROM pools_question_table WHERE pools_id = pool; UPDATE challenge_table SET challenge_question_count = 11 WHERE challenge_id = '00000000-0000-0000-0000-0000000000e2';
  INSERT INTO pools_question_table (pools_id, questions_id, users_id) SELECT pool, questions_id, pg_temp.u(3) FROM questions_table WHERE topics_id = T;
  PERFORM prepare_pools_questions(pool); SELECT count(*) INTO n FROM pools_question_table WHERE pools_id = pool; IF n <> 11 THEN RAISE EXCEPTION 'TEST left short: %', n; END IF;

  -- Pay. Two games of the same two questions (one translated, one not), 10 for a writer and 5 for a checker each. The money moves are stand-ins.
  UPDATE challenge_table SET challenge_creator_share = 10, challenge_reviewer_share = 5, challenge_role_share = '{}', challenge_development_charge = 30, challenge_price = 300 WHERE challenge_id = '00000000-0000-0000-0000-0000000000e2';
  CREATE OR REPLACE FUNCTION public.create_or_get_academix_profile(p_target_user uuid DEFAULT NULL::uuid, p_locale text DEFAULT NULL::text) RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''payment_profile_id'', gen_random_uuid())';
  CREATE OR REPLACE FUNCTION public.create_or_get_wallet_profile(p_user_id uuid, p_locale text, p_country text, p_gender text, p_age text) RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''payment_profile_id'', gen_random_uuid())';
  CREATE OR REPLACE FUNCTION public.handle_user_payment(p_user_id uuid, p_sender_profile_id uuid, p_receiver_profile_id uuid, p_amount numeric, p_type text, p_locale text, p_country text, p_gender text, p_age text, p_payment_session_id text) RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''status'', ''Payment.success'', ''transaction_details'', jsonb_build_object(''transaction_id'', gen_random_uuid()))';
  UPDATE questions_table SET questions_created_by = questions_created_by || jsonb_build_object('en', pg_temp.u(4)) WHERE questions_id = q;
  IF _question_writer(q, (SELECT questions_created_by FROM questions_table WHERE questions_id = q), 'fr') IS DISTINCT FROM pg_temp.u(4) OR _question_writer(q, (SELECT questions_created_by FROM questions_table WHERE questions_id = q), 'en') IS NOT NULL
     OR _question_writer(q, jsonb_build_object('en', pg_temp.u(1), 'fr', pg_temp.u(1)), 'fr') IS NOT NULL THEN RAISE EXCEPTION 'TEST who wrote it first'; END IF;
  DECLARE pfr uuid := gen_random_uuid(); pen uuid := gen_random_uuid(); own uuid; tot numeric; BEGIN
    -- The other question was written in both languages by its writer: no translation, so nothing to share.
    SELECT questions_id INTO own FROM questions_table WHERE topics_id = T AND NOT questions_created_by ? 'fr' LIMIT 1;
    UPDATE questions_table SET questions_created_by = jsonb_build_object('en', pg_temp.u(4), 'fr', pg_temp.u(4)), questions_reviewed_by = jsonb_build_object('en', pg_temp.u(4), 'fr', pg_temp.u(2)) WHERE questions_id = own;
    DELETE FROM contributor_earning_table;
    INSERT INTO pools_table (pools_id, topics_id, challenge_id, pools_status, pools_locale, pools_completed_at) VALUES (pfr, T, '00000000-0000-0000-0000-0000000000e2', 'Pools.closed', 'fr', now()::text), (pen, T, '00000000-0000-0000-0000-0000000000e2', 'Pools.closed', 'en', now()::text);
    INSERT INTO pools_question_table (pools_id, questions_id, users_id) SELECT p, x, pg_temp.u(3) FROM unnest(ARRAY[pfr, pen]) p, unnest(ARRAY[q, own]) x;
    PERFORM pay_pool_quiz(pfr); PERFORM pay_pool_quiz(pen); PERFORM pay_pool_quiz(pfr);
    -- French: the translator 8, the first writer 2 of that and 10 of their own, the French checker 5 + 5. English: all to the writer and checker (the same person).
    IF NOT EXISTS (SELECT 1 FROM contributor_earning_table WHERE pools_id = pfr AND users_id = pg_temp.u(1) AND amount = 8 AND translator_amount = 8 AND writer_amount = 0) THEN RAISE EXCEPTION 'TEST the translator''s pay %', (SELECT jsonb_agg(c) FROM contributor_earning_table c); END IF;
    IF NOT EXISTS (SELECT 1 FROM contributor_earning_table WHERE pools_id = pfr AND users_id = pg_temp.u(4) AND amount = 12 AND writer_amount = 2 AND translator_amount = 0)
       OR NOT EXISTS (SELECT 1 FROM contributor_earning_table WHERE pools_id = pfr AND users_id = pg_temp.u(2) AND amount = 10 AND reviewer_amount = 10)
       OR NOT EXISTS (SELECT 1 FROM contributor_earning_table WHERE pools_id = pen AND users_id = pg_temp.u(4) AND amount = 30 AND writer_amount = 0) THEN RAISE EXCEPTION 'TEST pay %', (SELECT jsonb_agg(c) FROM contributor_earning_table c); END IF;
    SELECT sum(amount) INTO tot FROM contributor_earning_table WHERE pools_id = pfr; IF tot <> (SELECT sum(amount) FROM contributor_earning_table WHERE pools_id = pen) OR tot <> 30 THEN RAISE EXCEPTION 'TEST the total changed: %', tot; END IF;
    IF (SELECT pools_contributors_paid FROM pools_table WHERE pools_id = pfr) <> 30 THEN RAISE EXCEPTION 'TEST the game''s own total'; END IF;
    PERFORM pg_temp.as_user(1); r := get_my_earnings(); IF (r ->> 'translations')::numeric <> 8 OR (r ->> 'translated_by_others')::numeric <> 0 OR (r #>> '{by_source,questions}')::numeric <> 8 OR (r ->> 'writer_share')::int <> 20 THEN RAISE EXCEPTION 'TEST the translator reads %', r - 'weekly'; END IF;
    PERFORM pg_temp.as_user(4); r := get_my_earnings(); IF (r ->> 'translated_by_others')::numeric <> 2 OR (r ->> 'translations')::numeric <> 0 THEN RAISE EXCEPTION 'TEST the writer reads %', r - 'weekly'; END IF;
    PERFORM pg_temp.as_user(1); IF (translate_home('en') ->> 'writer_share')::int <> 20 THEN RAISE EXCEPTION 'TEST the share is not told'; END IF;
  END;
END $t$;
-- Closed to direct reads and to anyone not signed in.
DO $t$ BEGIN
  IF has_table_privilege('authenticated', 'public.content_translation_table', 'SELECT') OR has_table_privilege('anon', 'public.content_translator_table', 'SELECT') OR has_function_privilege('anon', 'public.translate_next(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public._translation_source(text, uuid, text)', 'EXECUTE') OR NOT has_function_privilege('authenticated', 'public.translate_decide(uuid, boolean, text)', 'EXECUTE') THEN RAISE EXCEPTION 'TEST who may call'; END IF;
END $t$;
