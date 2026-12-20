-- Tests for _share_03_guest_claim.sql, run after its APPLY body in one never-committed transaction.
-- Ends with 'DRYRUN_OK <n> checks' (raised, so everything rolls back).
DO $tests$
DECLARE
  v_owner uuid := (SELECT users_id FROM public.users_table ORDER BY users_id LIMIT 1);
  v_real uuid := (SELECT users_id FROM public.users_table ORDER BY users_id OFFSET 1 LIMIT 1);
  v_guest uuid := gen_random_uuid();
  v_quiz jsonb;
  v_r jsonb;
  v_ticket text;
  v_n int := 0;
  v_questions jsonb := '[
    {"body":"Q1","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q2","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q3","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q4","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q5","options":[{"body":"a","correct":true},{"body":"b"}]}
  ]';
BEGIN
  IF v_real IS NULL THEN RAISE EXCEPTION 'FAIL setup: need two users_table rows'; END IF;

  -- a quiz by the owner; the guest plays it to the end
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  v_quiz := public.share_create_quiz('About me', v_questions, 20);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  v_r := public.share_start(v_quiz ->> 'code', 'Guest Ada');
  LOOP
    v_r := public.share_answer((SELECT share_attempt_id FROM public.share_attempt_table WHERE share_attempt_player = v_guest),
      (SELECT share_option_id FROM public.share_option_table WHERE share_question_id = (v_r -> 'question' ->> 'id')::uuid AND share_option_is_correct));
    EXIT WHEN (v_r ->> 'done')::boolean;
  END LOOP;

  -- 1. the guest gets a ticket, and the same one when asking again
  v_ticket := public.share_claim_ticket() ->> 'ticket';
  IF length(v_ticket) <> 64 OR public.share_claim_ticket() ->> 'ticket' <> v_ticket THEN
    RAISE EXCEPTION 'FAIL 1: ticket %', v_ticket;
  END IF;
  v_n := v_n + 1;

  -- 2. a guest cannot claim; a real account cannot get a ticket
  BEGIN
    PERFORM public.share_claim(v_ticket);
    RAISE EXCEPTION 'FAIL 2a: guest claimed';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_sign_up_required' THEN RAISE EXCEPTION 'FAIL 2a: %', SQLERRM; END IF;
  END;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_real, 'role', 'authenticated')::text, true);
  BEGIN
    PERFORM public.share_claim_ticket();
    RAISE EXCEPTION 'FAIL 2b: real account got a ticket';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_guest_only' THEN RAISE EXCEPTION 'FAIL 2b: %', SQLERRM; END IF;
  END;
  v_n := v_n + 2;

  -- 3. the new account claims: the attempt is theirs, under their username, no longer a guest
  v_r := public.share_claim(v_ticket);
  IF (v_r ->> 'moved')::int <> 1 THEN RAISE EXCEPTION 'FAIL 3a: %', v_r; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.share_attempt_table a JOIN public.users_table u ON u.users_id = v_real
                  WHERE a.share_attempt_player = v_real AND a.share_attempt_name = u.users_username AND NOT a.share_attempt_guest) THEN
    RAISE EXCEPTION 'FAIL 3b: attempt not moved';
  END IF;
  IF (public.share_leaderboard(v_quiz ->> 'code', 5) -> 'me' ->> 'rank')::int <> 1 THEN
    RAISE EXCEPTION 'FAIL 3c: the board does not show it as mine';
  END IF;
  v_n := v_n + 3;

  -- 4. a used ticket is refused; an unknown one too
  BEGIN
    PERFORM public.share_claim(v_ticket);
    RAISE EXCEPTION 'FAIL 4a: ticket used twice';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_claim_invalid' THEN RAISE EXCEPTION 'FAIL 4a: %', SQLERRM; END IF;
  END;
  BEGIN
    PERFORM public.share_claim('nope');
    RAISE EXCEPTION 'FAIL 4b: unknown ticket accepted';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_claim_invalid' THEN RAISE EXCEPTION 'FAIL 4b: %', SQLERRM; END IF;
  END;
  v_n := v_n + 2;

  -- 5. a guest attempt on the claimer's own quiz is not moved onto it
  v_guest := gen_random_uuid();
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_real, 'role', 'authenticated')::text, true);
  v_quiz := public.share_create_quiz('Mine', v_questions, 20);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  PERFORM public.share_start(v_quiz ->> 'code', 'Second Guest');
  v_ticket := public.share_claim_ticket() ->> 'ticket';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_real, 'role', 'authenticated')::text, true);
  v_r := public.share_claim(v_ticket);
  IF (v_r ->> 'moved')::int <> 0 THEN RAISE EXCEPTION 'FAIL 5: moved onto own quiz: %', v_r; END IF;
  v_n := v_n + 1;

  -- 6. the gate lets a guest ask for a ticket
  IF NOT public.guest_allowed_path('/rpc/share_claim_ticket') THEN RAISE EXCEPTION 'FAIL 6'; END IF;
  v_n := v_n + 1;

  RAISE EXCEPTION 'DRYRUN_OK % checks', v_n;
END
$tests$;
