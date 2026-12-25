-- Players 1-4 (dryrun/seed.sql). Player 4 is the examiner and the Academix account here.
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Admin"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(4);
UPDATE users_table SET users_names = 'Coach Tunde' WHERE users_id = pg_temp.u(1);
SET session_replication_role = origin;
CREATE FUNCTION pg_temp.qs(n int, w text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_agg(jsonb_build_object('body', w || ' question ' || i, 'note', 'Because ' || i, 'options', '[{"body":"Yes","correct":true},{"body":"No"},{"body":"Maybe"}]'::jsonb)) FROM generate_series(1, n) i $$;
CREATE FUNCTION pg_temp.good(q uuid) RETURNS uuid LANGUAGE sql AS $$ SELECT share_option_id FROM share_option_table WHERE share_question_id = q AND share_option_is_correct $$;
CREATE FUNCTION pg_temp.bad(q uuid) RETURNS uuid LANGUAGE sql AS $$ SELECT share_option_id FROM share_option_table WHERE share_question_id = q AND NOT share_option_is_correct LIMIT 1 $$;
DO $t$
DECLARE r jsonb; c jsonb; v_ball uuid; v_food uuid; v_q uuid; i int; k text; v_last text; v_n int; d uuid; v_same int := 0;
BEGIN
  -- Topics and picks
  PERFORM pg_temp.as_user(2);
  r := feed_topics('fr');
  ASSERT jsonb_array_length(r -> 'topics') = 12 AND r ->> 'chosen' = 'false' AND r -> 'topics' -> 1 ->> 'name' = 'Musique', 'topics in French: ' || r::text;
  ASSERT feed_pick('{}') ->> 'status' = 'Feed.pick_some', 'nothing picked';
  PERFORM feed_pick('{football,food}');
  ASSERT feed_topics() ->> 'chosen' = 'true', 'picked';
  ASSERT (SELECT jsonb_array_length(feed_next('en') -> 'cards')) = 0, 'an empty feed is empty, not an error';

  -- Making: a picture and a beat are not optional; one question is enough; share_create_quiz still wants five
  PERFORM pg_temp.as_user(1);
  BEGIN PERFORM feed_make('Afcon', pg_temp.qs(1, 'Ball'), 'football', NULL, 'football'); ASSERT false, 'no picture'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'feed_picture_needed', SQLERRM; END;
  BEGIN PERFORM feed_make('Afcon', pg_temp.qs(1, 'Ball'), 'football', 'football', ''); ASSERT false, 'no beat'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'feed_beat_needed', SQLERRM; END;
  BEGIN PERFORM feed_make('Afcon', '[]', 'football', 'football', 'football'); ASSERT false, 'no questions'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'share_invalid_quiz', SQLERRM; END;
  BEGIN PERFORM share_create_quiz('About me', pg_temp.qs(4, 'Me')); ASSERT false, 'four is too few'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'share_invalid_quiz', SQLERRM; END;
  ASSERT share_create_quiz('About me', pg_temp.qs(5, 'Me')) ->> 'code' IS NOT NULL, 'the old maker still works';
  ASSERT NOT EXISTS (SELECT 1 FROM feed_quiz_table), 'a private quiz never lands in the feed by itself';
  v_ball := (feed_make('Super Eagles glory', pg_temp.qs(3, 'Afcon'), 'football', 'football', 'football') ->> 'quiz_id')::uuid;
  v_food := (feed_make('Party jollof test', pg_temp.qs(3, 'Jollof'), 'food', 'food', 'food') ->> 'quiz_id')::uuid;
  PERFORM feed_make('One planet', pg_temp.qs(1, 'Mars'), 'science', 'science', 'science');
  PERFORM pg_temp.as_user(3);
  PERFORM feed_make('Market sums', pg_temp.qs(3, 'Profit'), 'money', 'money', 'money'); PERFORM feed_make('Old Lagos', pg_temp.qs(3, 'Lagos'), 'nigeria', 'nigeria', 'nigeria');
  PERFORM feed_make('Eko football', pg_temp.qs(3, 'Stadium'), 'football', 'football', 'football'); PERFORM feed_make('En francais', pg_temp.qs(2, 'Ballon'), 'football', 'football', 'football', 'fr');

  -- The feed: own quizzes left out, no topic or maker twice running while there is a choice
  PERFORM pg_temp.as_user(2);
  r := feed_next('en', 'you', '{}', '[]', NULL, 5);
  ASSERT jsonb_array_length(r -> 'cards') = 5, 'five cards: ' || jsonb_array_length(r -> 'cards');
  ASSERT (r -> 'cards' -> 0 -> 'question' ->> 'correct')::uuid = pg_temp.good((r -> 'cards' -> 0 -> 'question' ->> 'id')::uuid), 'the answer comes with it';
  ASSERT r::text NOT LIKE '%test.invalid%' AND r::text NOT LIKE '%En francais%', 'no emails, own language';
  FOR i IN 1..20 LOOP
    r := feed_next('en', 'you', '{}', '[]', NULL, 6); v_last := NULL;
    FOR c IN SELECT * FROM jsonb_array_elements(r -> 'cards') LOOP IF c ->> 'topic' = v_last THEN v_same := v_same + 1; END IF; v_last := c ->> 'topic'; END LOOP;
  END LOOP;
  ASSERT v_same = 0, 'topics repeat ' || v_same;
  SELECT count(*) INTO v_n FROM generate_series(1, 30) WHERE feed_next('en') -> 'cards' -> 0 ->> 'topic' IN ('football', 'food');
  ASSERT v_n = 30, 'what they like comes first: ' || v_n;
  PERFORM pg_temp.as_user(3); ASSERT feed_next('en')::text NOT LIKE '%Market sums%', 'never your own';

  -- An answer: the first counts, the second only shows
  PERFORM pg_temp.as_user(2);
  SELECT share_question_id INTO v_q FROM share_question_table WHERE share_quiz_id = v_ball AND share_question_position = 1;
  ASSERT _feed_answer(pg_temp.u(2), v_q, gen_random_uuid()) = 'bad', 'made up';
  PERFORM feed_sync(jsonb_build_array(jsonb_build_object('q', v_q, 'k', 'show'), jsonb_build_object('q', v_q, 'k', 'answer', 'o', pg_temp.bad(v_q)), jsonb_build_object('q', v_q, 'k', 'answer', 'o', pg_temp.good(v_q))));
  ASSERT (SELECT was_right AND share_option_id = pg_temp.bad(v_q) FROM feed_seen_table WHERE users_id = pg_temp.u(2) AND share_question_id = v_q), 'first answer kept, known now';
  ASSERT (SELECT count(*) FROM feed_event_table WHERE kind = 'right') = 0, 'a second go does not count as right';
  r := feed_open(v_ball);
  ASSERT jsonb_array_length(r -> 'answers') = 3 AND r -> 'answers' -> 0 ->> 'note' = 'Because 1' AND r -> 'quiz' ->> 'title' = 'Super Eagles glory', 'opened: ' || r::text;
  ASSERT (SELECT count(*) FROM feed_event_table WHERE kind = 'answer') = 1, 'counted once';
  ASSERT feed_next('en', 'you', '{}', '[]', NULL, 12)::text NOT LIKE '%' || v_q || '%', 'not shown again';
  -- ...and nothing on the phone comes twice
  SELECT share_question_id INTO v_q FROM share_question_table WHERE share_quiz_id = v_ball AND share_question_position = 2;
  ASSERT feed_next('en', 'you', ARRAY[v_q], '[]', NULL, 12)::text NOT LIKE '%' || v_q || '%', 'held on the phone';

  -- Marks count once however often they are tapped, and the maker cannot push their own
  PERFORM feed_mark(v_ball, 'like'); PERFORM feed_mark(v_ball, 'like'); PERFORM feed_mark(v_ball, 'share'); PERFORM feed_mark(v_ball, 'share');
  PERFORM pg_temp.as_user(1); PERFORM feed_mark(v_ball, 'like');
  PERFORM _feed_roll();
  ASSERT (SELECT (likes, shares, answers) = (1, 1, 1) FROM feed_quiz_table WHERE share_quiz_id = v_ball), 'counted: ' || (SELECT (likes, shares, answers, shows)::text FROM feed_quiz_table WHERE share_quiz_id = v_ball);
  ASSERT (SELECT count(*) FROM feed_event_table) = 0 AND _feed_roll() = 0, 'the queue is empty';
  ASSERT (SELECT quality FROM feed_quiz_table WHERE share_quiz_id = v_ball) > (SELECT quality FROM feed_quiz_table WHERE share_quiz_id = v_food), 'shared and liked ranks higher';
  PERFORM pg_temp.as_user(2); PERFORM feed_mark(v_ball, 'like', false); PERFORM _feed_roll();
  ASSERT (SELECT likes FROM feed_quiz_table WHERE share_quiz_id = v_ball) = 0, 'unliked';

  -- Skips teach it; junk from a phone is ignored
  SELECT share_question_id INTO v_q FROM share_question_table WHERE share_quiz_id = v_food AND share_question_position = 1;
  r := feed_next('en', 'you', '{}', jsonb_build_array(jsonb_build_object('q', v_q, 'k', 'skip'), jsonb_build_object('q', v_q, 'k', 'show'), '{"q":"x","k":"show"}'::jsonb, '7'::jsonb));
  ASSERT (SELECT weight FROM feed_taste_table WHERE users_id = pg_temp.u(2) AND feed_topic = 'food') < 3, 'food went down';
  ASSERT (SELECT count(*) FROM feed_event_table WHERE kind = 'skip') = 1, 'one skip';
  FOR i IN 1..40 LOOP PERFORM _feed_taste(pg_temp.u(2), 'food', 2); END LOOP;
  ASSERT (SELECT weight FROM feed_taste_table WHERE users_id = pg_temp.u(2) AND feed_topic = 'food') <= 10, 'capped';

  -- Not interested, following, opening on one quiz
  PERFORM feed_mark(v_food, 'hide');
  ASSERT feed_next('en', 'you', '{}', '[]', NULL, 12)::text NOT LIKE '%Party jollof%', 'hidden for them';
  ASSERT feed_next('en', 'following') ->> 'following' = 'false' AND jsonb_array_length(feed_next('en', 'following') -> 'cards') = 0, 'follows no one';
  PERFORM change_creator_follow_status(pg_temp.u(3));
  r := feed_next('en', 'following', '{}', '[]', NULL, 12);
  ASSERT jsonb_array_length(r -> 'cards') > 0 AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r -> 'cards') x WHERE x -> 'maker' ->> 'id' <> pg_temp.u(3)::text), 'only who they follow';
  ASSERT feed_next('en', 'you', '{}', '[]', v_ball) -> 'cards' -> 0 ->> 'id' = v_ball::text, 'opens on the quiz asked for';

  -- Search forgives spelling and knows topics, answers and people
  FOR k, v_last IN SELECT * FROM (VALUES ('jolof', 'Party jollof test'), ('super egles', 'Super Eagles glory'), ('Lagós', 'Old Lagos'), ('naija', 'Old Lagos'), ('cooking', 'Party jollof test'), ('marker sums', 'Market sums')) v LOOP
    ASSERT feed_search('en', k) -> 'quizzes' -> 0 ->> 'title' = v_last, k || ' found ' || coalesce(feed_search('en', k) -> 'quizzes' -> 0 ->> 'title', 'nothing');
  END LOOP;
  ASSERT jsonb_array_length(feed_search('en', 'xyzzy') -> 'quizzes') = 0, 'nothing for nonsense';
  ASSERT feed_search('en', 'coach tunde') -> 'people' -> 0 ->> 'id' = pg_temp.u(1)::text, 'a person';
  ASSERT jsonb_array_length(feed_search('en', '') -> 'quizzes') > 0 AND feed_search('en', ' % _ '' ') ->> 'status' = 'Feed.ok', 'rising, and odd characters';

  -- Lists
  PERFORM feed_mark(v_ball, 'save');
  ASSERT feed_list('en', 'saved') -> 'quizzes' -> 0 ->> 'title' = 'Super Eagles glory' AND jsonb_array_length(feed_list('en', 'mine') -> 'quizzes') = 0
     AND jsonb_array_length(feed_list('en', 'maker', pg_temp.u(3)) -> 'quizzes') = 4, 'lists';

  -- A prize and the feed never meet
  BEGIN INSERT INTO share_reward_table (share_quiz_id) VALUES (v_ball); ASSERT false, 'prize on a feed quiz'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'feed_has_no_reward', SQLERRM; END;

  -- Taking down: only the maker or an examiner
  ASSERT feed_take_down(v_ball) ->> 'status' = 'Feed.gone', 'not yours';
  PERFORM pg_temp.as_user(1); ASSERT feed_take_down(v_ball) ->> 'status' = 'Feed.ok', 'yours';
  SELECT share_question_id INTO v_q FROM share_question_table WHERE share_quiz_id = v_ball AND share_question_position = 3;
  PERFORM pg_temp.as_user(2); ASSERT _feed_answer(pg_temp.u(2), v_q, pg_temp.good(v_q)) = 'gone' AND feed_open(v_ball) ->> 'status' = 'Feed.gone', 'gone from the feed';

  -- Filling it: five good drafts make a checked quiz, and the paid bank can never take them
  INSERT INTO question_bank_topic_table (bank_topic_id, bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('00000000-0000-0000-0000-0000000000ff', 'Biology', 'school', 'all', 'approved');
  INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_explanation, bank_draft_passed)
  SELECT '00000000-0000-0000-0000-0000000000ff', 'Cell question number ' || g, '[{"text":"Right","correct":true},{"text":"A","correct":false},{"text":"B","correct":false},{"text":"C","correct":false}]', 'Why ' || g, true FROM generate_series(1, 7) g;
  UPDATE question_bank_draft_table SET bank_draft_sample = false WHERE bank_topic_id = '00000000-0000-0000-0000-0000000000ff';
  ASSERT feed_check_queue() ->> 'status' = 'Feed.not_allowed', 'examiners only';
  PERFORM pg_temp.as_user(4);
  ASSERT feed_check_queue('science') ->> 'ready' = 'false' AND jsonb_array_length(feed_check_queue('science') -> 'items') = 7, 'waiting for the account';
  SELECT (x ->> 'id')::uuid INTO d FROM jsonb_array_elements(feed_check_queue('science') -> 'items') x LIMIT 1;
  ASSERT feed_check_decide(d, true) ->> 'status' = 'Feed.no_official', 'no account to post as';
  PERFORM feed_set_official('player4');
  FOR i IN 1..6 LOOP
    SELECT (x ->> 'id')::uuid INTO d FROM jsonb_array_elements(feed_check_queue('science') -> 'items') x LIMIT 1;
    r := feed_check_decide(d, i <> 2);
    ASSERT (r ->> 'posted')::boolean = (i = 6), 'step ' || i || r::text;
  END LOOP;
  ASSERT (SELECT count(*) FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) WHERE s.share_quiz_title = 'Biology 1' AND f.checked_at IS NOT NULL) = 1, 'posted, with the shield';
  BEGIN UPDATE question_bank_draft_table SET bank_draft_published_question_id = gen_random_uuid() WHERE bank_draft_id = d; ASSERT false, 'a feed question went paid'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  ASSERT pg_get_functiondef('public.bank_publish(uuid,uuid,boolean,numeric)'::regprocedure) LIKE '%bank_draft_feed IS NULL AND bank_draft_passed%', 'bank_publish skips them';
  -- Five reports hide an unchecked quiz, never a checked one
  UPDATE feed_quiz_table SET hidden_at = NULL WHERE share_quiz_id = v_food;
  INSERT INTO feed_mark_table (users_id, share_quiz_id, kind) SELECT pg_temp.u(x), v_food, 'report' FROM generate_series(1, 3) x;
  PERFORM feed_mark(v_food, 'report'); ASSERT (SELECT hidden_at IS NULL FROM feed_quiz_table WHERE share_quiz_id = v_food), 'four is not five';
  -- Guests and signed-out people get nothing from here
  PERFORM set_config('request.jwt.claims', '{"role":"authenticated","is_anonymous":true,"sub":"00000000-0000-0000-0000-000000000099"}', false);
  BEGIN PERFORM feed_next(); ASSERT false, 'a guest'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'share_sign_up_required', SQLERRM; END;
  ASSERT NOT has_function_privilege('anon', 'public.feed_next(text,text,uuid[],jsonb,uuid,int)', 'execute') AND NOT has_function_privilege('authenticated', 'public._feed_roll()', 'execute')
     AND NOT has_function_privilege('authenticated', 'public.feed_set_official(text)', 'execute') AND NOT has_function_privilege('authenticated', 'public._share_insert_quiz(uuid,text,jsonb,int,uuid,int)', 'execute'), 'who may call what';
END $t$;
