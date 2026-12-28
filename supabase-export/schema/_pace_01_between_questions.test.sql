DO $t$
DECLARE
  v_owner uuid := (SELECT users_id FROM public.users_table LIMIT 1);
  v_g uuid := gen_random_uuid();
  v_quiz jsonb; v_r jsonb; v_right uuid; v_a uuid; v_n int := 0; v_ms int;
  v_q jsonb := '[{"body":"One?","options":[{"body":"A","correct":true},{"body":"B"}]},{"body":"Two?","options":[{"body":"A","correct":true},{"body":"B"}]},
    {"body":"Three?","options":[{"body":"A","correct":true},{"body":"B"}]},{"body":"Four?","options":[{"body":"A","correct":true},{"body":"B"}]},
    {"body":"Five?","options":[{"body":"A","correct":true},{"body":"B"}]}]';
BEGIN
  INSERT INTO auth.users (id) VALUES (v_owner), (v_g) ON CONFLICT DO NOTHING;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_quiz := public.share_create_quiz('Pace', v_q, 20);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g, 'role', 'authenticated', 'is_anonymous', true)::text, true);

  -- 1. the first question waits one second for its card, with its whole time left
  v_r := public.share_start(v_quiz ->> 'code', 'Tunde');
  v_a := (v_r ->> 'attempt_id')::uuid;
  IF (v_r ->> 'starts_in_ms')::int NOT BETWEEN 900 AND 1000 OR (v_r ->> 'left_ms')::int <> 20000 THEN RAISE EXCEPTION 'FAIL 1: %', v_r; END IF;

  -- 2. an answer inside that second costs no time, never a negative one; the next clock waits 2.3 s
  SELECT share_option_id INTO v_right FROM public.share_option_table WHERE share_question_id = (v_r -> 'question' ->> 'id')::uuid AND share_option_is_correct;
  v_r := public.share_answer(v_a, v_right);
  IF (v_r ->> 'starts_in_ms')::int <> 2300 OR (v_r ->> 'left_ms')::int <> 20000 THEN RAISE EXCEPTION 'FAIL 2a: %', v_r; END IF;
  SELECT share_attempt_ms INTO v_ms FROM public.share_attempt_table WHERE share_attempt_id = v_a;
  IF v_ms <> 0 THEN RAISE EXCEPTION 'FAIL 2b: %', v_ms; END IF;
  IF (SELECT share_attempt_served - now() FROM public.share_attempt_table WHERE share_attempt_id = v_a) <> interval '2.3 seconds' THEN RAISE EXCEPTION 'FAIL 2c'; END IF;

  -- 3. coming back 8 s in: no pause, 12 s left
  UPDATE public.share_attempt_table SET share_attempt_served = now() - interval '8 seconds' WHERE share_attempt_id = v_a;
  v_r := public.share_start(v_quiz ->> 'code', 'Tunde');
  IF (v_r ->> 'starts_in_ms')::int <> 0 OR (v_r ->> 'left_ms')::int NOT BETWEEN 11900 AND 12100 OR (v_r ->> 'index')::int <> 1 THEN RAISE EXCEPTION 'FAIL 3: %', v_r; END IF;

  -- 4. the time taken is still measured from when the question opened, and a late answer is still wrong
  SELECT share_option_id INTO v_right FROM public.share_option_table WHERE share_question_id = (v_r -> 'question' ->> 'id')::uuid AND share_option_is_correct;
  v_r := public.share_answer(v_a, v_right);
  SELECT share_attempt_ms INTO v_ms FROM public.share_attempt_table WHERE share_attempt_id = v_a;
  IF v_ms <> 8000 THEN RAISE EXCEPTION 'FAIL 4a: %', v_ms; END IF;
  UPDATE public.share_attempt_table SET share_attempt_served = now() - interval '30 seconds' WHERE share_attempt_id = v_a;
  SELECT share_option_id INTO v_right FROM public.share_option_table WHERE share_question_id = (v_r -> 'question' ->> 'id')::uuid AND share_option_is_correct;
  v_r := public.share_answer(v_a, v_right);
  IF (SELECT share_attempt_correct FROM public.share_attempt_table WHERE share_attempt_id = v_a) <> 2 THEN RAISE EXCEPTION 'FAIL 4b'; END IF;

  -- 5. to the end: a score, and nobody can play twice
  LOOP v_r := public.share_answer(v_a, NULL); EXIT WHEN (v_r ->> 'done')::boolean; END LOOP;
  IF (v_r ->> 'correct')::int <> 2 OR v_r ? 'starts_in_ms' THEN RAISE EXCEPTION 'FAIL 5a: %', v_r; END IF;
  BEGIN PERFORM public.share_start(v_quiz ->> 'code', 'Tunde'); RAISE EXCEPTION 'FAIL 5b';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_already_played' THEN RAISE; END IF; END;

  -- 6. the answer given on a card counts, in a feed quiz only
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_quiz := public.share_create_quiz('Pace two', v_q, 20);
  FOR v_n IN 1..4 LOOP
    v_g := gen_random_uuid();
    INSERT INTO auth.users (id) VALUES (v_g);
    PERFORM set_config('request.jwt.claims', json_build_object('sub', v_g, 'role', 'authenticated', 'is_anonymous', true)::text, true);
    IF v_n = 2 THEN
      INSERT INTO public.feed_topic_table (feed_topic, names, position) VALUES ('football', '{"en":"Football"}', 1) ON CONFLICT DO NOTHING;
      INSERT INTO public.feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker)
      VALUES ((v_quiz ->> 'quiz_id')::uuid, (SELECT feed_topic FROM public.feed_topic_table LIMIT 1), 'en', 'world', 'world', v_owner);
    END IF;
    SELECT q.share_question_id, o.share_option_id INTO v_a, v_right FROM public.share_question_table q JOIN public.share_option_table o USING (share_question_id)
     WHERE q.share_quiz_id = (v_quiz ->> 'quiz_id')::uuid AND q.share_question_position = 3 AND o.share_option_is_correct = (v_n <> 3);
    v_r := public.share_start(v_quiz ->> 'code', 'Tunde', CASE v_n WHEN 4 THEN jsonb_build_object('q', 'x', 'o', v_right) ELSE jsonb_build_object('q', v_a, 'o', v_right, 'ms', CASE v_n WHEN 3 THEN 900000 ELSE 4000 END) END);
    IF v_n = 1 AND ((v_r ->> 'index')::int <> 0 OR v_r ->> 'log' IS NOT NULL) THEN RAISE EXCEPTION 'FAIL 6a a friends challenge took it: %', v_r; END IF;
    IF v_n = 4 AND ((v_r ->> 'index')::int <> 0 OR v_r -> 'log' <> '[]') THEN RAISE EXCEPTION 'FAIL 6b nonsense taken: %', v_r; END IF;
    IF v_n IN (2, 3) THEN
      SELECT share_attempt_ms INTO v_ms FROM public.share_attempt_table WHERE share_attempt_player = v_g;
      IF (v_r ->> 'index')::int <> 1 OR v_r -> 'log' <> to_jsonb(ARRAY[v_n = 2]) OR (v_r -> 'question' ->> 'id')::uuid = v_a OR v_ms <> (CASE v_n WHEN 2 THEN 4000 ELSE 20000 END) THEN RAISE EXCEPTION 'FAIL 6c %: % %', v_n, v_r, v_ms; END IF;
    END IF;
  END LOOP;
  v_r := public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_g), NULL);
  IF (v_r ->> 'index')::int <> 1 THEN RAISE EXCEPTION 'FAIL 6d'; END IF;
  IF has_function_privilege('anon', 'public.share_start(text,text,jsonb)', 'EXECUTE') OR NOT has_function_privilege('authenticated', 'public.share_start(text,text,jsonb)', 'EXECUTE') THEN RAISE EXCEPTION 'FAIL 6e: who may call it'; END IF;
END $t$;
