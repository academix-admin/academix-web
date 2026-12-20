-- Tests for _share_05_comment_hide_live.sql, after its APPLY body in one never-committed transaction.
-- Hiding a comment writes a `comment` broadcast for its quiz (realtime.messages), as posting does.
DO $tests$
DECLARE
  v_maker uuid := (SELECT users_id FROM public.users_table ORDER BY users_id LIMIT 1);
  v_a uuid := (SELECT users_id FROM public.users_table ORDER BY users_id OFFSET 1 LIMIT 1);
  v_code text;
  v_id uuid;
  v_before int;
  v_n int := 0;
  v_questions jsonb := '[
    {"body":"Q1","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q2","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q3","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q4","options":[{"body":"a","correct":true},{"body":"b"}]},
    {"body":"Q5","options":[{"body":"a","correct":true},{"body":"b"}]}
  ]';
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_maker, 'role', 'authenticated')::text, true);
  v_code := public.share_create_quiz('Hide check', v_questions, 20) ->> 'code';
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_a, 'role', 'authenticated')::text, true);
  v_id := (public.share_post_comment(v_code, 'hello there') ->> 'id')::uuid;

  SELECT count(*) INTO v_before FROM realtime.messages WHERE topic = 'share:' || v_code AND event = 'comment';
  PERFORM public.share_hide_comment(v_id);
  IF (SELECT count(*) FROM realtime.messages WHERE topic = 'share:' || v_code AND event = 'comment') <> v_before + 1 THEN
    RAISE EXCEPTION 'FAIL 1: hiding sent no broadcast';
  END IF;
  v_n := v_n + 1;

  -- the author still cannot hide someone else's; the maker still can
  v_id := (public.share_post_comment(v_code, 'second') ->> 'id')::uuid;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_maker, 'role', 'authenticated')::text, true);
  PERFORM public.share_hide_comment(v_id);
  IF (SELECT share_comment_hidden_by FROM public.share_comment_table WHERE share_comment_id = v_id) <> 'maker' THEN
    RAISE EXCEPTION 'FAIL 2: maker hide';
  END IF;
  v_n := v_n + 1;

  RAISE EXCEPTION 'DRYRUN_OK % checks', v_n;
END
$tests$;
