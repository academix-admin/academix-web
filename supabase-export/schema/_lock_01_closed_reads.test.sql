DO $t$ DECLARE t text; n int; u uuid; q uuid; owner_ uuid; r jsonb; hit boolean;
BEGIN
  FOREACH t IN ARRAY ARRAY['achievements_progress_table', 'daily_streaks_table', 'giveback_table', 'media_operation_table', 'mission_progress_table', 'option_tracker_table', 'options_table', 'personalized_table', 'pools_members_table', 'pools_question_table', 'question_tracker_table', 'questions_table', 'redeem_code_table', 'redirect_consume_table', 'redirect_link_table', 'topics_table', 'user_engagement_progress_table', 'users_followers_table'] LOOP CONTINUE WHEN to_regclass('public.' || t) IS NULL; EXECUTE format('GRANT SELECT ON public.%I TO anon, authenticated', t); END LOOP;
  GRANT SELECT ON public.pools_table TO anon, authenticated; GRANT USAGE ON SCHEMA public TO anon, authenticated;
  SELECT users_id INTO u FROM users_table ORDER BY users_id LIMIT 1;
  SELECT questions_id INTO q FROM questions_table LIMIT 1;
  UPDATE questions_table SET questions_created_by = jsonb_build_object('en', u) WHERE questions_id = q;
  INSERT INTO options_table (questions_id, options_is_correct, options_identity) VALUES (q, true, '{"en":"Yes"}'), (q, false, '{"en":"No"}');
  -- 1. No closed table gives a visitor or a member a row by its own address; a function still reads it.
  FOREACH t IN ARRAY ARRAY['achievements_progress_table', 'daily_streaks_table', 'giveback_table', 'media_operation_table', 'mission_progress_table', 'option_tracker_table', 'options_table', 'personalized_table', 'pools_members_table', 'pools_question_table', 'question_tracker_table', 'questions_table', 'redeem_code_table', 'redirect_consume_table', 'redirect_link_table', 'topics_table', 'user_engagement_progress_table', 'users_followers_table'] LOOP
    CONTINUE WHEN to_regclass('public.' || t) IS NULL;
    PERFORM set_config('request.path', '/' || t, true);
    PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true); SET LOCAL ROLE anon;
    EXECUTE format('SELECT count(*) FROM (SELECT 1 FROM public.%I LIMIT 1) x', t) INTO n; RESET ROLE;
    IF n > 0 THEN RAISE EXCEPTION 'TEST a visitor reads %', t; END IF;
    PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true); SET LOCAL ROLE authenticated;
    EXECUTE format('SELECT count(*) FROM (SELECT 1 FROM public.%I LIMIT 1) x', t) INTO n; RESET ROLE;
    IF n > 0 THEN RAISE EXCEPTION 'TEST a member reads %', t; END IF;
  END LOOP;
  SELECT questions_id INTO q FROM options_table LIMIT 1;  -- the table owner still sees them
  IF q IS NULL THEN RAISE EXCEPTION 'TEST the seed has no options, so nothing was proved'; END IF;
  PERFORM set_config('request.path', '/rpc/fetch_questions', true); SET LOCAL ROLE authenticated;
  SELECT count(*) INTO n FROM options_table WHERE questions_id = q; RESET ROLE;
  IF n = 0 THEN RAISE EXCEPTION 'TEST a function called by a member cannot read options'; END IF;
  -- 2. Names only the server uses are refused; names the clients use are not.
  FOREACH t IN ARRAY ARRAY['/rpc/get_option_evaluation', '/rpc/get_all_question_options', '/rpc/new_option', '/rpc/_feed_answer', '/rpc/get%5Foption_evaluation', '/%72pc/new_option', '/rpc/write_deposit_ledger_entry'] LOOP
    PERFORM set_config('request.path', t, true); hit := false;
    BEGIN PERFORM enforce_request(); EXCEPTION WHEN OTHERS THEN hit := SQLERRM LIKE '%AX_INTERNAL%'; END;
    IF NOT hit THEN RAISE EXCEPTION 'TEST % got through', t; END IF;
  END LOOP;
  FOREACH t IN ARRAY ARRAY['/rpc/fetch_questions', '/rpc/submit_question_tracker', '/rpc/share_open', '/rpc/get_question_evaluation', '/pools_table', '/', NULL] LOOP
    IF _internal_path(t) THEN RAISE EXCEPTION 'TEST % was refused', t; END IF;
  END LOOP;
  PERFORM set_config('request.path', '/rpc/write_wallet_ledger_entry', true); PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true); hit := false;
  BEGIN PERFORM enforce_request(); EXCEPTION WHEN OTHERS THEN hit := SQLERRM LIKE '%AX_INTERNAL%'; END;
  IF hit THEN RAISE EXCEPTION 'TEST the Lambdas were refused'; END IF;
  -- 3. A question's answer: its writer yes, somebody else no.
  SELECT (SELECT c.value::uuid FROM jsonb_each_text(questions_created_by) c LIMIT 1) INTO owner_ FROM questions_table WHERE questions_id = q;
  IF owner_ IS NOT NULL AND NOT _may_see_answer(q, owner_) THEN RAISE EXCEPTION 'TEST the writer cannot see it'; END IF;
  SELECT ut.users_id INTO u FROM users_table ut JOIN roles_table rt USING (roles_id) WHERE rt.roles_checker NOT IN ('Roles.reviewer', 'Roles.academix_reviewer') AND ut.users_id IS DISTINCT FROM owner_ LIMIT 1;
  IF u IS NULL THEN RAISE EXCEPTION 'TEST the seed has nobody else'; END IF;
  IF _may_see_answer(q, u) THEN RAISE EXCEPTION 'TEST a player sees the answer'; END IF;
  -- 4. A private room shows to the people in it only; a public game to every member.
  SELECT pools_id INTO q FROM pools_table LIMIT 1;
  IF q IS NOT NULL THEN
    PERFORM set_config('request.path', '/pools_table', true); PERFORM set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true);
    SELECT count(*) INTO n FROM pools_members_table WHERE pools_id = q AND users_id = u;
    UPDATE pools_table SET pools_auth = 'PoolAuth.private' WHERE pools_id = q;
    SET LOCAL ROLE authenticated; SELECT count(*) - n INTO n FROM pools_table WHERE pools_id = q; RESET ROLE;
    IF n <> 0 THEN RAISE EXCEPTION 'TEST a private room (off by %)', n; END IF;
    UPDATE pools_table SET pools_auth = 'PoolAuth.public' WHERE pools_id = q;
    SET LOCAL ROLE authenticated; SELECT count(*) INTO n FROM pools_table WHERE pools_id = q; RESET ROLE;
    IF n <> 1 THEN RAISE EXCEPTION 'TEST a public game is hidden'; END IF;
  ELSE RAISE WARNING 'no game in the seed: private rooms not proved'; END IF;
END $t$;
