-- Tests for _share_04_comments.sql, after its APPLY body in one never-committed transaction.
-- Ends with 'DRYRUN_OK <n> checks' (raised, so everything rolls back). Uses three existing
-- users_table rows inside the transaction only (never printed).
DO $tests$
DECLARE
  v_maker uuid := (SELECT users_id FROM public.users_table ORDER BY users_id LIMIT 1);
  v_a uuid := (SELECT users_id FROM public.users_table ORDER BY users_id OFFSET 1 LIMIT 1);
  v_b uuid := (SELECT users_id FROM public.users_table ORDER BY users_id OFFSET 2 LIMIT 1);
  v_c uuid := (SELECT users_id FROM public.users_table ORDER BY users_id OFFSET 3 LIMIT 1);
  v_guest uuid := gen_random_uuid();
  v_code text;
  v_r jsonb;
  v_id uuid;
  v_n int := 0;
  v_questions jsonb := '[
    {"body":"Q1","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q2","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q3","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q4","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q5","options":[{"body":"a","correct":true},{"body":"b"}]}
  ]';
  i int;
BEGIN
  IF v_c IS NULL THEN RAISE EXCEPTION 'FAIL setup: need four users_table rows'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_maker, 'role', 'authenticated')::text, true);
  v_code := public.share_create_quiz('About me', v_questions, 20) ->> 'code';

  -- 1. anyone reads (no session): empty, and cannot post
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  v_r := public.share_comments(v_code);
  IF jsonb_array_length(v_r -> 'rows') <> 0 OR (v_r ->> 'can_post')::boolean THEN RAISE EXCEPTION 'FAIL 1: %', v_r; END IF;
  v_n := v_n + 1;

  -- 2. a guest reads but cannot post
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  IF (public.share_comments(v_code) ->> 'can_post')::boolean THEN RAISE EXCEPTION 'FAIL 2a: guest can_post'; END IF;
  BEGIN
    PERFORM public.share_post_comment(v_code, 'hello');
    RAISE EXCEPTION 'FAIL 2b: guest posted';
  EXCEPTION WHEN others THEN
    IF SQLERRM <> 'share_sign_up_required' THEN RAISE EXCEPTION 'FAIL 2b: %', SQLERRM; END IF;
  END;
  v_n := v_n + 2;

  -- 3. an account posts; tidied; empty, too long and links are refused
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  v_id := (public.share_post_comment(v_code, '  I knew   the jollof one!  ') ->> 'id')::uuid;
  v_r := public.share_comments(v_code);
  IF v_r -> 'rows' -> 0 ->> 'body' <> 'I knew the jollof one!' OR NOT (v_r -> 'rows' -> 0 ->> 'mine')::boolean
     OR NOT (v_r ->> 'can_post')::boolean OR (v_r -> 'rows' -> 0 ->> 'by_maker')::boolean THEN
    RAISE EXCEPTION 'FAIL 3a: %', v_r;
  END IF;
  BEGIN PERFORM public.share_post_comment(v_code, '   '); RAISE EXCEPTION 'FAIL 3b';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_comment_invalid' THEN RAISE EXCEPTION 'FAIL 3b: %', SQLERRM; END IF; END;
  BEGIN PERFORM public.share_post_comment(v_code, repeat('x', 281)); RAISE EXCEPTION 'FAIL 3c';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_comment_invalid' THEN RAISE EXCEPTION 'FAIL 3c: %', SQLERRM; END IF; END;
  BEGIN PERFORM public.share_post_comment(v_code, 'win money at https://spam.example'); RAISE EXCEPTION 'FAIL 3d';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_comment_links' THEN RAISE EXCEPTION 'FAIL 3d: %', SQLERRM; END IF; END;
  BEGIN PERFORM public.share_post_comment(v_code, 'visit cheapdeals.ng now'); RAISE EXCEPTION 'FAIL 3e';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_comment_links' THEN RAISE EXCEPTION 'FAIL 3e: %', SQLERRM; END IF; END;
  v_n := v_n + 5;

  -- 4. at most 5 a minute
  FOR i IN 1..4 LOOP PERFORM public.share_post_comment(v_code, 'again ' || i); END LOOP;
  BEGIN PERFORM public.share_post_comment(v_code, 'one too many'); RAISE EXCEPTION 'FAIL 4';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_comment_slow' THEN RAISE EXCEPTION 'FAIL 4: %', SQLERRM; END IF; END;
  v_n := v_n + 1;

  -- 5. pages: newest first, 3 at a time, with "more"
  v_r := public.share_comments(v_code, NULL, NULL, 3);
  IF jsonb_array_length(v_r -> 'rows') <> 3 OR NOT (v_r ->> 'more')::boolean OR v_r -> 'rows' -> 0 ->> 'body' <> 'again 4' THEN
    RAISE EXCEPTION 'FAIL 5a: %', v_r;
  END IF;
  v_r := public.share_comments(v_code, (v_r -> 'rows' -> 2 ->> 'created_at')::timestamptz, (v_r -> 'rows' -> 2 ->> 'id')::uuid, 3);
  IF jsonb_array_length(v_r -> 'rows') <> 2 OR (v_r ->> 'more')::boolean THEN RAISE EXCEPTION 'FAIL 5b: %', v_r; END IF;
  v_n := v_n + 2;

  -- 6. someone else cannot hide it; three reports hide it; a report twice counts once
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_b, 'role', 'authenticated')::text, true);
  BEGIN PERFORM public.share_hide_comment(v_id); RAISE EXCEPTION 'FAIL 6a';
  EXCEPTION WHEN others THEN IF SQLERRM <> 'share_not_owner' THEN RAISE EXCEPTION 'FAIL 6a: %', SQLERRM; END IF; END;
  PERFORM public.share_report_comment(v_id);
  PERFORM public.share_report_comment(v_id);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_c, 'role', 'authenticated')::text, true);
  v_r := public.share_report_comment(v_id);
  IF (v_r ->> 'hidden')::boolean THEN RAISE EXCEPTION 'FAIL 6b: two people hid it'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_maker, 'role', 'authenticated')::text, true);
  v_r := public.share_report_comment(v_id);
  IF NOT (v_r ->> 'hidden')::boolean THEN RAISE EXCEPTION 'FAIL 6c: three reports did not hide it'; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(public.share_comments(v_code, NULL, NULL, 50) -> 'rows') e WHERE e ->> 'id' = v_id::text) THEN
    RAISE EXCEPTION 'FAIL 6d: hidden comment still listed';
  END IF;
  v_n := v_n + 4;

  -- 7. the maker hides another comment on their quiz; the maker's own comment is marked
  v_id := ((public.share_comments(v_code, NULL, NULL, 1) -> 'rows' -> 0) ->> 'id')::uuid;
  PERFORM public.share_hide_comment(v_id);
  IF (SELECT share_comment_hidden_by FROM public.share_comment_table WHERE share_comment_id = v_id) <> 'maker' THEN
    RAISE EXCEPTION 'FAIL 7a: not hidden by the maker';
  END IF;
  PERFORM public.share_post_comment(v_code, 'Thanks for playing');
  v_r := public.share_comments(v_code, NULL, NULL, 1);
  IF NOT (v_r -> 'rows' -> 0 ->> 'by_maker')::boolean OR NOT (v_r ->> 'is_maker')::boolean THEN RAISE EXCEPTION 'FAIL 7b: %', v_r; END IF;
  v_n := v_n + 2;

  -- 8. the gate lets guests read comments
  IF NOT public.guest_allowed_path('/rpc/share_comments') THEN RAISE EXCEPTION 'FAIL 8'; END IF;
  v_n := v_n + 1;

  RAISE EXCEPTION 'DRYRUN_OK % checks', v_n;
END
$tests$;
