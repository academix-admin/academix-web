-- A creator (user 1), another creator (2) and a reviewer (3), all writing in English.
DO $t$
DECLARE a uuid := pg_temp.u(1); b uuid := pg_temp.u(2); r jsonb; c uuid; k uuid; q uuid; n int; en uuid; pic text; base text := 'https://iewqfmkngcgayxbbnpiz.supabase.co/storage/v1/object/public/pictures/'; f text;
BEGIN
  SET LOCAL session_replication_role = replica;
  SELECT language_id INTO en FROM users_table WHERE users_id = a;
  INSERT INTO language_table SELECT * FROM jsonb_populate_record(NULL::language_table, jsonb_build_object('language_id', en, 'language_code', 'EN', 'language_identity', '{"en":"English"}'::jsonb, 'language_visible', true, 'language_created_at', now())
    || (SELECT coalesce(jsonb_object_agg(column_name, '{}'::jsonb), '{}') FROM information_schema.columns WHERE table_name = 'language_table' AND data_type = 'jsonb' AND column_name <> 'language_identity'));
  UPDATE users_table SET language_id = en WHERE users_id IN (a, b);
  -- Only who may write is replaced here: it has its own tests, and the sample has no paid roles.
  CREATE OR REPLACE FUNCTION public.assert_can_contribute(p_user_id uuid DEFAULT NULL, p_visibility text DEFAULT 'public') RETURNS void LANGUAGE sql AS 'SELECT';

  -- As the content service calls it.
  r := submit_category_content('en', '{}', '{}', '{}', '{}', a, true, 'Sport');
  IF r->>'status' <> 'ContentSubmission.success' THEN RAISE EXCEPTION 'TEST category: %', r; END IF;
  k := (r#>>'{category_details,topic_category_id}')::uuid;
  r := submit_topic_content('en', '{}', '{}', '{}', ARRAY['{"id":"10","value":false}'::jsonb], k, a, true, 'Football');
  IF r->>'status' <> 'ContentSubmission.success' THEN RAISE EXCEPTION 'TEST topic: %', r; END IF;
  c := (r#>>'{topics_details,topics_id}')::uuid;
  IF (SELECT approval_status->>'en' FROM topics_table WHERE topics_id = c) <> 'Approval.open' THEN RAISE EXCEPTION 'TEST a new topic still does not reach a reviewer'; END IF;

  -- Somebody else cannot rename them or take them over; a language they are not in yet is welcome; my own I may change.
  r := submit_topic_content('en', '{}', '{}', '{}', '{}', k, b, true, 'Mine now', c);
  IF r->>'error' IS DISTINCT FROM 'not_yours' THEN RAISE EXCEPTION 'TEST topic taken over: %', r; END IF;
  r := submit_category_content('en', '{}', '{}', '{}', '{}', b, true, 'Mine now', k);
  IF r->>'error' IS DISTINCT FROM 'not_yours' THEN RAISE EXCEPTION 'TEST category taken over: %', r; END IF;
  SELECT questions_id INTO q FROM questions_table WHERE questions_identity ? 'en' LIMIT 1;
  r := submit_question_content('en', '{}', '{}', '{}', '{}', c, NULL, NULL, b, true, 'Mine now', '{}', q);
  IF r->>'error' IS DISTINCT FROM 'not_yours' THEN RAISE EXCEPTION 'TEST question taken over: %', r; END IF;
  IF (SELECT topics_identity->>'en' FROM topics_table WHERE topics_id = c) <> 'Football' THEN RAISE EXCEPTION 'TEST renamed all the same'; END IF;
  r := submit_topic_content('fr', '{}', '{}', '{}', '{}', k, b, true, 'Le football', c);
  IF r->>'status' <> 'ContentSubmission.success' THEN RAISE EXCEPTION 'TEST translation refused: %', r; END IF;
  r := submit_topic_content('en', '{}', '{}', '{}', '{}', k, a, true, 'Football history', c);
  IF r->>'status' <> 'ContentSubmission.success' THEN RAISE EXCEPTION 'TEST my own refused: %', r; END IF;

  -- Pictures: my own stored one, never after approval.
  PERFORM pg_temp.as_user(1);
  pic := base || a || '/' || gen_random_uuid() || '.jpg';
  IF NOT update_topic_image('en', c, pic) OR NOT update_category_image('en', k, pic) THEN RAISE EXCEPTION 'TEST my own picture was refused'; END IF;
  FOREACH f IN ARRAY ARRAY['https://example.com/a.jpg', base || b || '/' || gen_random_uuid() || '.jpg'] LOOP
    IF update_topic_image('en', c, f) OR update_category_image('en', k, f) THEN RAISE EXCEPTION 'TEST took %', f; END IF;
  END LOOP;

  -- Eight days later both are still in my list, once, whatever others set for themselves.
  UPDATE topics_table SET topics_updated_at = (now() - interval '8 days')::text WHERE topics_id = c;
  UPDATE topic_category_table SET topic_category_updated_at = (now() - interval '8 days')::text WHERE topic_category_id = k;
  INSERT INTO topic_settings_table (users_id, topics_id, topic_is_favourite) VALUES (b, c, true), (pg_temp.u(3), c, false);
  SELECT count(*) INTO n FROM fetch_topics('en', 20, '{}'::jsonb, 'private', k) x;
  IF n <> 1 THEN RAISE EXCEPTION 'TEST my older topic shows % times', n; END IF;
  SELECT count(*) INTO n FROM fetch_categories('en', 'private', 20, '{}'::jsonb) x;
  IF n <> 1 THEN RAISE EXCEPTION 'TEST my older category shows % times', n; END IF;
  IF get_topic_by_id('en', c)->>'topics_identity' <> 'Football history' THEN RAISE EXCEPTION 'TEST the topic by its id'; END IF;
  INSERT INTO topic_settings_table (users_id, topics_id, topic_is_favourite) VALUES (a, c, true);
  SELECT count(*) INTO n FROM fetch_topics('en', 20, '{}'::jsonb, 'private', k) x;
  IF n <> 0 OR (SELECT count(*) FROM fetch_topics('en', 20, '{}'::jsonb, 'favourite', k) x) <> 1 THEN RAISE EXCEPTION 'TEST my favourite is not only under favourites'; END IF;

  UPDATE topics_table SET approval_status = approval_status || '{"en":"Approval.approved"}' WHERE topics_id = c;
  IF update_topic_image('en', c, NULL) THEN RAISE EXCEPTION 'TEST picture changed after approval'; END IF;

  IF has_function_privilege('authenticated', 'public.submit_topic_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, uuid, boolean, text, uuid)', 'EXECUTE') THEN RAISE EXCEPTION 'TEST a browser can still skip the checker'; END IF;
END $t$;
