SET LOCAL session_replication_role = replica;
-- 45 more topics by player 4 in one category, one of them awkwardly named; the first 40 with 3 practice questions each.
INSERT INTO public.topics_table (sort_created_id, sort_updated_id, topics_id, topic_category_id, topics_identity, topics_visible, approval_status, topics_created_by, country_control, language_control, age_control, gender_control)
SELECT 'a' || lpad(i::text, 5, '0'), 'a' || lpad(i::text, 5, '0'), gen_random_uuid(), t.topic_category_id, jsonb_build_object('en', CASE WHEN i = 45 THEN '100%_Sure Things' ELSE 'Rivers part ' || i END), true, t.approval_status, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control
  FROM public.topics_table t, generate_series(1, 45) i WHERE t.topics_id = '00000000-0000-0000-0000-0000000000f1';
CREATE TEMP TABLE kind ON COMMIT DROP AS SELECT gen_random_uuid() AS id;
INSERT INTO public.question_type_table (question_type_id, question_type_identity, question_type_local_identity) SELECT id, '{"en":"One choice"}', 'QuestionType.one_choice' FROM kind;
INSERT INTO public.questions_table (sort_created_id, sort_updated_id, questions_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
SELECT t.sort_created_id || '-' || i, t.sort_created_id || '-' || i, gen_random_uuid(), t.topics_id, gen_random_uuid(), (SELECT id FROM kind), t.topic_category_id, jsonb_build_object('en', 'Which river? ' || i), true, 'practice', t.approval_status, t.topics_created_by, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control
  FROM public.topics_table t, generate_series(1, 3) i WHERE t.topics_identity ->> 'en' LIKE 'Rivers part %' AND split_part(t.topics_identity ->> 'en', ' ', 3)::int <= 40;
INSERT INTO public.options_table (questions_id, options_identity) SELECT questions_id, '{"en":"Niger"}' FROM public.questions_table WHERE questions_bank = 'practice';
-- Older than a week, so they stand in the plain part of the writer's list.
UPDATE public.topics_table SET topics_updated_at = now() - interval '30 days';
SET LOCAL session_replication_role = origin;

DO $$
DECLARE cat uuid; f1 uuid := '00000000-0000-0000-0000-0000000000f1'; a jsonb; b jsonb; n int;
  mine CONSTANT jsonb := '{"sort_id":null}';
BEGIN
  SELECT topic_category_id INTO cat FROM topics_table WHERE topics_id = f1;
  PERFORM pg_temp.as_user(4);

  -- What is live today sends no words, by name or by place, and gets what it always got.
  SELECT count(*) INTO n FROM fetch_topics(p_locale => 'en', p_limit_by => 20, p_after_topics => mine, p_type => 'private', p_category_id => cat);
  ASSERT n = 20, 'topics without words: ' || n;
  SELECT count(*) INTO n FROM fetch_questions(p_locale => 'en', p_limit_by => 20, p_after_questions => mine, p_type => 'private', p_topic_id => f1);
  ASSERT n = 12, 'questions without words: ' || n;

  -- By name, any case, spaces around it; also one beyond the first page.
  ASSERT (SELECT array_agg(x ->> 'topics_identity') FROM fetch_topics('en', 20, mine, 'private', cat, NULL, '  hiSTory ') x) = ARRAY['Nigerian History'], 'topic by name';
  ASSERT (SELECT count(*) FROM fetch_topics('en', 20, mine, 'private', cat, NULL, 'rivers PART 3') x) = 11, 'part 3, 30 to 39';
  ASSERT (SELECT count(*) FROM fetch_topics('en', 20, mine, 'private', cat, NULL, '   ') x) = 20, 'only spaces is no search';
  ASSERT (SELECT count(*) FROM fetch_topics('en', 20, mine, 'private', cat, NULL, 'volcano') x) = 0, 'nothing has that name';
  -- The signs mean themselves.
  ASSERT (SELECT array_agg(x ->> 'topics_identity') FROM fetch_topics('en', 20, mine, 'private', cat, NULL, '%') x) = ARRAY['100%_Sure Things'], 'percent is a percent';
  ASSERT (SELECT array_agg(x ->> 'topics_identity') FROM fetch_topics('en', 20, mine, 'private', cat, NULL, '_') x) = ARRAY['100%_Sure Things'], 'underscore is an underscore';
  -- A search has pages too.
  SELECT jsonb_agg(x) INTO a FROM fetch_topics('en', 20, mine, 'private', cat, NULL, 'rivers') x;
  SELECT jsonb_agg(x) INTO b FROM fetch_topics('en', 20, jsonb_build_object('sort_id', a -> 19 ->> 'sort_created_id'), 'private', cat, NULL, 'rivers') x;
  ASSERT jsonb_array_length(a) = 20 AND jsonb_array_length(b) = 20, 'two pages';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(a) p JOIN jsonb_array_elements(b) q ON p ->> 'topics_id' = q ->> 'topics_id'), 'no topic twice';

  ASSERT (SELECT count(*) FROM fetch_questions('en', 20, mine, 'private', f1, NULL, 'question 1') x) = 4, 'questions 1, 10, 11, 12';
  ASSERT (SELECT count(*) FROM fetch_questions('en', 20, mine, 'private', f1, NULL, 'river') x) = 0, 'only this topic';

  -- Somebody else finds nothing they could not open.
  PERFORM pg_temp.as_user(1);
  ASSERT (SELECT count(*) FROM fetch_topics('en', 20, mine, 'private', cat, NULL, 'rivers') x) = 0, 'not theirs';
  ASSERT (SELECT count(*) FROM fetch_topics('en', 20, mine, 'creator', cat, NULL, 'rivers') x) = (SELECT least(count(*), 20) FROM fetch_topics('en', 50, mine, 'creator', cat) x WHERE x ->> 'topics_identity' ILIKE '%rivers%'), 'only what the list shows them';

  -- Free practice, signed out: today's call, then pages, then a name.
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  a := practice_public_topics(p_locale => 'en');
  ASSERT jsonb_array_length(a -> 'topics') = 30 AND (a ->> 'more')::boolean, 'first 30 of 40';
  b := practice_public_topics('en', NULL, 30, 30);
  ASSERT jsonb_array_length(b -> 'topics') = 10 AND NOT (b ->> 'more')::boolean, 'the last 10';
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(a -> 'topics') p JOIN jsonb_array_elements(b -> 'topics') q ON p ->> 'topics_id' = q ->> 'topics_id'), 'none twice';
  ASSERT (a -> 'topics' -> 0 ->> 'questions')::int = 3 AND a -> 'topics' -> 0 ->> 'topics_identity' LIKE 'Rivers%', 'what a row holds';
  a := practice_public_topics('en', 'PART 40');
  ASSERT jsonb_array_length(a -> 'topics') = 1 AND NOT (a ->> 'more')::boolean, 'one by name';
  ASSERT jsonb_array_length(practice_public_topics('en', 'part 41') -> 'topics') = 0, 'a topic with nothing to practise stays out';
  ASSERT practice_public_topics('en', 'volcano') = '{"status":"Practice.topics","topics":[],"more":false}'::jsonb, 'nothing found';
  ASSERT jsonb_array_length(practice_public_topics('en', NULL, -5, 9999) -> 'topics') = 40, 'odd numbers are held in range';

  -- One of each, and the same people may call it.
  SELECT count(*) INTO n FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname IN ('fetch_topics', 'fetch_questions', 'practice_public_topics');
  ASSERT n = 3, 'no second version left behind: ' || n;
  ASSERT has_function_privilege('anon', 'public.practice_public_topics(text,text,integer,integer)', 'EXECUTE'), 'guests practise';
  ASSERT has_function_privilege('authenticated', 'public.fetch_topics(text,integer,jsonb,text,uuid,text,text)', 'EXECUTE')
     AND has_function_privilege('authenticated', 'public.fetch_questions(text,integer,jsonb,text,uuid,text,text)', 'EXECUTE'), 'accounts read their lists';
END $$;
