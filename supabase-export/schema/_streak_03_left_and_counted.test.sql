DO $t$
DECLARE
  v_owner uuid := (SELECT users_id FROM public.users_table ORDER BY users_id LIMIT 1);
  v_p uuid := (SELECT users_id FROM public.users_table ORDER BY users_id DESC LIMIT 1);
  v_role uuid; v_quiz jsonb; v_r jsonb; v_a uuid; v_first uuid; v_feed boolean; v_max int; v_ms int; r record;
  v_q jsonb := '[{"body":"One?","options":[{"body":"A","correct":true},{"body":"B"}]},{"body":"Two?","options":[{"body":"A","correct":true},{"body":"B"}]},
    {"body":"Three?","options":[{"body":"A","correct":true},{"body":"B"}]},{"body":"Four?","options":[{"body":"A","correct":true},{"body":"B"}]},
    {"body":"Five?","options":[{"body":"A","correct":true},{"body":"B"}]}]';
BEGIN
  ASSERT v_owner <> v_p, 'needs two people';
  INSERT INTO auth.users (id) VALUES (v_owner), (v_p) ON CONFLICT DO NOTHING;

  -- 1. a quiz left half-way: a feed quiz opens the same question with its whole time; a friends' challenge keeps its clock
  FOREACH v_feed IN ARRAY ARRAY[true, false] LOOP
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
    v_quiz := public.share_create_quiz('Left half way', v_q, 20);
    IF v_feed THEN
      INSERT INTO public.feed_topic_table (feed_topic, names, position) VALUES ('football', '{"en":"Football"}', 1) ON CONFLICT DO NOTHING;
      INSERT INTO public.feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker) VALUES ((v_quiz ->> 'quiz_id')::uuid, (SELECT feed_topic FROM public.feed_topic_table LIMIT 1), 'en', 'world', 'world', v_owner);
    END IF;
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_p, 'role', 'authenticated')::text, true);
    v_r := public.share_start(v_quiz ->> 'code'); v_a := (v_r ->> 'attempt_id')::uuid; v_first := (v_r -> 'question' ->> 'id')::uuid;
    UPDATE public.share_attempt_table SET share_attempt_served = now() - interval '8 seconds' WHERE share_attempt_id = v_a;
    v_r := public.share_start(v_quiz ->> 'code');
    ASSERT (v_r ->> 'left_ms')::int BETWEEN 11900 AND 12100, 'a clock still running goes on: ' || v_r::text;
    UPDATE public.share_attempt_table SET share_attempt_served = now() - interval '2 days' WHERE share_attempt_id = v_a;
    v_r := public.share_start(v_quiz ->> 'code');
    ASSERT (v_r -> 'question' ->> 'id')::uuid = v_first AND (v_r ->> 'index')::int = 0, 'the same question';
    ASSERT (v_r ->> 'left_ms')::int = CASE WHEN v_feed THEN 20000 ELSE 0 END, format('feed %s left %s', v_feed, v_r ->> 'left_ms');
    ASSERT (SELECT count(*) = 1 FROM public.share_attempt_table WHERE share_attempt_player = v_p AND share_quiz_id = (v_quiz ->> 'quiz_id')::uuid), 'one attempt';
    IF v_feed THEN
      v_r := public.share_answer(v_a, (SELECT share_option_id FROM public.share_option_table WHERE share_question_id = v_first AND share_option_is_correct));
      SELECT share_attempt_ms INTO v_ms FROM public.share_attempt_table WHERE share_attempt_id = v_a;
      ASSERT v_ms = 0 AND (SELECT share_attempt_correct = 1 FROM public.share_attempt_table WHERE share_attempt_id = v_a), 'answered on the new clock, and counted';
    END IF;
  END LOOP;

  -- 2. the streak
  SELECT roles_id INTO v_role FROM public.users_table WHERE users_id = v_p;
  UPDATE public.roles_table SET roles_streak_duration = 28, roles_streak_amount = 0 WHERE roles_id = v_role;
  FOR r IN SELECT * FROM (VALUES (5, false, 6, false), (27, false, 28, true), (30, false, 28, true), (28, true, 1, false)) x(before, full_, now_, reached) LOOP
    DELETE FROM public.daily_streaks_table WHERE users_id = v_p;
    INSERT INTO public.daily_streaks_table (users_id, daily_streaks_count, daily_streaks_reached, streak_date, daily_streaks_created_at) VALUES (v_p, r.before, r.full_, CURRENT_DATE - 1, now()::text);
    v_r := public.claim_user_streaks('en');
    ASSERT v_r ->> 'status' = 'StreaksReward.success' AND (v_r -> 'daily_streaks_details' ->> 'daily_streaks_count')::int = r.now_ AND (v_r -> 'daily_streaks_details' ->> 'daily_streaks_reached')::boolean = r.reached, format('%s before: %s', r.before, v_r);
    ASSERT public.claim_user_streaks('en') ->> 'status' = 'StreaksReward.existing', 'once a day';
    ASSERT NOT EXISTS (SELECT 1 FROM public.get_user_streaks('en') s WHERE (s ->> 'daily_streaks_count')::int > (s ->> 'daily_streaks_max')::int), 'never day 30 of 28';
  END LOOP;
  DELETE FROM public.daily_streaks_table WHERE users_id = v_p;
  INSERT INTO public.daily_streaks_table (users_id, daily_streaks_count, streak_date, daily_streaks_created_at) VALUES (v_p, 9, CURRENT_DATE - 2, now()::text);
  ASSERT (public.claim_user_streaks('en') -> 'daily_streaks_details' ->> 'daily_streaks_count')::int = 1, 'a missed day starts again';
END $t$;
