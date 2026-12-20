-- Tests for _share_02_quiz_about_you.sql, run as one DO block AFTER the migration's APPLY body in the
-- same transaction. It always ends by raising, so a dry run on any database rolls everything back:
-- 'DRYRUN_OK <n> checks' means every check passed; anything else names the check that failed.
-- The quiz maker is any existing users_table row (used inside the transaction only, never printed).
DO $tests$
DECLARE
  v_owner uuid := (SELECT users_id FROM public.users_table LIMIT 1);
  v_g1 uuid := gen_random_uuid();
  v_g2 uuid := gen_random_uuid();
  v_g3 uuid := gen_random_uuid();
  v_quiz jsonb;
  v_code text;
  v_r jsonb;
  v_q jsonb;
  v_right uuid;
  v_wrong uuid;
  v_n int := 0;
  v_questions jsonb := '[
    {"body":"My favourite food?","options":[{"body":"Jollof","correct":true},{"body":"Amala"},{"body":"Eba"}]},
    {"body":"My city?","options":[{"body":"Lagos","correct":true},{"body":"Abuja"}]},
    {"body":"My team?","options":[{"body":"Arsenal"},{"body":"Chelsea","correct":true}]},
    {"body":"My pet?","options":[{"body":"Cat","correct":true},{"body":"Dog"},{"body":"None"},{"body":"Fish"}]},
    {"body":"My colour?","options":[{"body":"Green","correct":true},{"body":"Blue"}]}
  ]';
BEGIN
  IF v_owner IS NULL THEN RAISE EXCEPTION 'FAIL setup: no users_table row'; END IF;

  -- 1. a guest cannot make a quiz
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g1, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  BEGIN
    PERFORM public.share_create_quiz('About me', v_questions, 20);
    RAISE EXCEPTION 'FAIL 1: guest made a quiz';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_sign_up_required' THEN RAISE EXCEPTION 'FAIL 1: %', SQLERRM; END IF;
  END;
  v_n := v_n + 1;

  -- 2. a real account makes one; 4 questions is refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.share_create_quiz('About me', v_questions - 4, 20);
    RAISE EXCEPTION 'FAIL 2a: 4 questions accepted';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_invalid_quiz' THEN RAISE EXCEPTION 'FAIL 2a: %', SQLERRM; END IF;
  END;
  BEGIN
    PERFORM public.share_create_quiz('About me', jsonb_set(v_questions, '{0,options,1,correct}', 'true'), 20);
    RAISE EXCEPTION 'FAIL 2b: two right answers accepted';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_invalid_quiz' THEN RAISE EXCEPTION 'FAIL 2b: %', SQLERRM; END IF;
  END;
  v_quiz := public.share_create_quiz('How well do you know me?', v_questions, 20);
  v_code := v_quiz ->> 'code';
  IF v_code !~ '^[a-hj-km-np-z2-9]{8}$' THEN RAISE EXCEPTION 'FAIL 2c: code %', v_code; END IF;
  v_n := v_n + 3;

  -- 3. the maker cannot play their own quiz
  BEGIN
    PERFORM public.share_start(v_code, NULL);
    RAISE EXCEPTION 'FAIL 3: owner played';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_own_quiz' THEN RAISE EXCEPTION 'FAIL 3: %', SQLERRM; END IF;
  END;
  v_n := v_n + 1;

  -- 4. anyone (no session) can open it and see the board; no "me"
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  v_r := public.share_get_quiz(upper(v_code));
  IF (v_r ->> 'questions')::int <> 5 OR v_r -> 'me' <> 'null'::jsonb OR v_r -> 'owner' ->> 'username' IS NULL THEN
    RAISE EXCEPTION 'FAIL 4: %', v_r;
  END IF;
  v_n := v_n + 1;

  -- 5. guest 1: a bad name is refused; then plays everything right
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g1, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  BEGIN
    PERFORM public.share_start(v_code, 'A');
    RAISE EXCEPTION 'FAIL 5a: one-letter name accepted';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_name_invalid' THEN RAISE EXCEPTION 'FAIL 5a: %', SQLERRM; END IF;
  END;
  v_r := public.share_start(v_code, '  Tunde   O ');
  IF (v_r ->> 'total')::int <> 5 OR (v_r ->> 'index')::int <> 0 THEN RAISE EXCEPTION 'FAIL 5b: %', v_r; END IF;
  IF v_r::text LIKE '%correct%' THEN RAISE EXCEPTION 'FAIL 5c: the right answer was sent to the player'; END IF;
  LOOP
    v_q := v_r -> 'question';
    SELECT share_option_id INTO v_right FROM public.share_option_table
     WHERE share_question_id = (v_q ->> 'id')::uuid AND share_option_is_correct;
    v_r := public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_g1), v_right);
    EXIT WHEN (v_r ->> 'done')::boolean;
    IF v_r::text LIKE '%correct%' THEN RAISE EXCEPTION 'FAIL 5d: answer leaked mid-quiz'; END IF;
  END LOOP;
  IF (v_r ->> 'correct')::int <> 5 OR (v_r ->> 'rank')::int <> 1 OR (v_r ->> 'players')::int <> 1 THEN
    RAISE EXCEPTION 'FAIL 5e: %', v_r;
  END IF;
  IF (SELECT share_attempt_name FROM public.share_attempt_table WHERE share_attempt_player = v_g1) <> 'Tunde O' THEN
    RAISE EXCEPTION 'FAIL 5f: name not tidied';
  END IF;
  v_n := v_n + 6;

  -- 6. guest 1 cannot play again, cannot close the quiz, cannot review while open
  BEGIN
    PERFORM public.share_start(v_code, 'Tunde');
    RAISE EXCEPTION 'FAIL 6a: played twice';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_already_played' THEN RAISE EXCEPTION 'FAIL 6a: %', SQLERRM; END IF;
  END;
  BEGIN
    PERFORM public.share_close_quiz((v_quiz ->> 'quiz_id')::uuid);
    RAISE EXCEPTION 'FAIL 6b: guest closed it';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_sign_up_required' THEN RAISE EXCEPTION 'FAIL 6b: %', SQLERRM; END IF;
  END;
  BEGIN
    PERFORM public.share_review(v_code);
    RAISE EXCEPTION 'FAIL 6c: review while open';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_review_locked' THEN RAISE EXCEPTION 'FAIL 6c: %', SQLERRM; END IF;
  END;
  v_n := v_n + 3;

  -- 7. guest 2: everything wrong, and one answer from another question is refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g2, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  v_r := public.share_start(v_code, 'Ada');
  SELECT o.share_option_id INTO v_wrong FROM public.share_option_table o
    JOIN public.share_question_table q ON q.share_question_id = o.share_question_id
   WHERE q.share_quiz_id = (v_quiz ->> 'quiz_id')::uuid AND q.share_question_id <> (v_r -> 'question' ->> 'id')::uuid LIMIT 1;
  BEGIN
    PERFORM public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_g2), v_wrong);
    RAISE EXCEPTION 'FAIL 7a: answer from another question accepted';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_bad_answer' THEN RAISE EXCEPTION 'FAIL 7a: %', SQLERRM; END IF;
  END;
  LOOP
    SELECT share_option_id INTO v_wrong FROM public.share_option_table
     WHERE share_question_id = (v_r -> 'question' ->> 'id')::uuid AND NOT share_option_is_correct LIMIT 1;
    v_r := public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_g2), v_wrong);
    EXIT WHEN (v_r ->> 'done')::boolean;
  END LOOP;
  IF (v_r ->> 'correct')::int <> 0 OR (v_r ->> 'rank')::int <> 2 THEN RAISE EXCEPTION 'FAIL 7b: %', v_r; END IF;
  v_n := v_n + 2;

  -- 8. guest 3: a right answer after the time limit counts as wrong; no answer counts as wrong
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g3, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  v_r := public.share_start(v_code, 'Bisi');
  UPDATE public.share_attempt_table SET share_attempt_served = now() - interval '60 seconds' WHERE share_attempt_player = v_g3;
  SELECT share_option_id INTO v_right FROM public.share_option_table
   WHERE share_question_id = (v_r -> 'question' ->> 'id')::uuid AND share_option_is_correct;
  v_r := public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_g3), v_right);
  v_r := public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_g3), NULL);
  IF (SELECT share_attempt_correct FROM public.share_attempt_table WHERE share_attempt_player = v_g3) <> 0 THEN
    RAISE EXCEPTION 'FAIL 8: a late answer scored';
  END IF;
  IF (SELECT share_attempt_ms FROM public.share_attempt_table WHERE share_attempt_player = v_g3) < 20000 THEN
    RAISE EXCEPTION 'FAIL 8b: a late answer was not charged the full time';
  END IF;
  v_n := v_n + 2;

  -- 9. the board: two finished players, best first, my row marked
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g2, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  v_r := public.share_leaderboard(v_code, 20);
  IF (v_r ->> 'players')::int <> 2 OR v_r -> 'rows' -> 0 ->> 'name' <> 'Tunde O'
     OR NOT (v_r -> 'rows' -> 1 ->> 'is_me')::boolean OR (v_r -> 'me' ->> 'rank')::int <> 2 THEN
    RAISE EXCEPTION 'FAIL 9: %', v_r;
  END IF;
  v_n := v_n + 1;

  -- 10. the maker closes it; a player can then review; a new player cannot start
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_r := public.share_close_quiz((v_quiz ->> 'quiz_id')::uuid);
  IF jsonb_array_length(public.share_my_quizzes()) < 1 THEN RAISE EXCEPTION 'FAIL 10a: my quizzes empty'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g1, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  v_r := public.share_review(v_code);
  IF jsonb_array_length(v_r) <> 5 OR v_r -> 0 -> 'chosen' IS NULL OR v_r -> 0 -> 'chosen' = 'null'::jsonb THEN
    RAISE EXCEPTION 'FAIL 10b: %', v_r;
  END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated', 'is_anonymous', true)::text, true);
  BEGIN
    PERFORM public.share_start(v_code, 'Late Comer');
    RAISE EXCEPTION 'FAIL 10c: started a closed quiz';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_closed' THEN RAISE EXCEPTION 'FAIL 10c: %', SQLERRM; END IF;
  END;
  v_n := v_n + 3;

  -- 11. the S1 gate lets guests reach these functions and nothing else
  IF NOT public.guest_allowed_path('/rpc/share_start') OR public.guest_allowed_path('/rpc/get_user_record') THEN
    RAISE EXCEPTION 'FAIL 11: gate paths';
  END IF;
  v_n := v_n + 1;

  RAISE EXCEPTION 'DRYRUN_OK % checks', v_n;
END
$tests$;
