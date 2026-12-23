-- _try_01 TEST (dry run): rolled back.
BEGIN;
-- _try_01: a quiz's owner is a sign-in account (an account or a guest), no longer only a profile.
ALTER TABLE public.share_quiz_table DROP CONSTRAINT IF EXISTS share_quiz_table_share_quiz_owner_fkey;
ALTER TABLE public.share_quiz_table ADD CONSTRAINT share_quiz_table_share_quiz_owner_fkey FOREIGN KEY (share_quiz_owner) REFERENCES auth.users(id) ON DELETE CASCADE;

CREATE OR REPLACE FUNCTION public.share_create_quiz(p_title text, p_questions jsonb, p_seconds integer DEFAULT 20, p_group_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_title text := btrim(coalesce(p_title, ''));
  v_quiz uuid;
  v_code text;
  v_q jsonb;
  v_o jsonb;
  v_qid uuid;
  v_qpos int := 0;
  v_opos int;
  v_right int;
BEGIN
  -- _try_01: a guest may make quizzes too (3 a day); an account needs its profile.
  IF v_uid IS NULL OR (NOT public.is_guest() AND NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid)) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  IF (SELECT count(*) FROM public.share_quiz_table
       WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= (CASE WHEN public.is_guest() THEN 3 ELSE 10 END) THEN
    RAISE EXCEPTION 'share_quiz_limit';
  END IF;

  -- _hosts_01: a quiz for a group is made by the group's owner.
  IF p_group_id IS NOT NULL AND NOT EXISTS (
       SELECT 1 FROM public.share_group_table WHERE share_group_id = p_group_id AND share_group_owner = v_uid AND share_group_closed_at IS NULL) THEN
    RAISE EXCEPTION 'share_group_not_yours';
  END IF;
  -- Check everything before writing anything.
  IF char_length(v_title) NOT BETWEEN 3 AND 80
     OR coalesce(p_seconds, 0) NOT BETWEEN 10 AND 60
     OR jsonb_typeof(p_questions) IS DISTINCT FROM 'array'
     OR jsonb_array_length(p_questions) NOT BETWEEN 5 AND 10 THEN
    RAISE EXCEPTION 'share_invalid_quiz';
  END IF;
  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    IF char_length(btrim(coalesce(v_q ->> 'body', ''))) NOT BETWEEN 1 AND 160
       OR jsonb_typeof(v_q -> 'options') IS DISTINCT FROM 'array'
       OR jsonb_array_length(v_q -> 'options') NOT BETWEEN 2 AND 4 THEN
      RAISE EXCEPTION 'share_invalid_quiz';
    END IF;
    v_right := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      IF char_length(btrim(coalesce(v_o ->> 'body', ''))) NOT BETWEEN 1 AND 80 THEN
        RAISE EXCEPTION 'share_invalid_quiz';
      END IF;
      IF coalesce((v_o ->> 'correct')::boolean, false) THEN v_right := v_right + 1; END IF;
    END LOOP;
    IF v_right <> 1 THEN
      RAISE EXCEPTION 'share_invalid_quiz';
    END IF;
  END LOOP;

  v_code := public._share_new_code();
  INSERT INTO public.share_quiz_table (share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_seconds, share_group_id)
  VALUES (v_code, v_uid, v_title, p_seconds, p_group_id)
  RETURNING share_quiz_id INTO v_quiz;

  FOR v_q IN SELECT * FROM jsonb_array_elements(p_questions) LOOP
    v_qpos := v_qpos + 1;
    INSERT INTO public.share_question_table (share_quiz_id, share_question_position, share_question_body)
    VALUES (v_quiz, v_qpos, btrim(v_q ->> 'body'))
    RETURNING share_question_id INTO v_qid;
    v_opos := 0;
    FOR v_o IN SELECT * FROM jsonb_array_elements(v_q -> 'options') LOOP
      v_opos := v_opos + 1;
      INSERT INTO public.share_option_table (share_question_id, share_option_position, share_option_body, share_option_is_correct)
      VALUES (v_qid, v_opos, btrim(v_o ->> 'body'), coalesce((v_o ->> 'correct')::boolean, false));
    END LOOP;
  END LOOP;

  RETURN jsonb_build_object('quiz_id', v_quiz, 'code', v_code);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_group_create(p_name text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
-- _hosts_01: a named group (Class 3B, Youth Fellowship) for anyone with an account; 20 at most.
DECLARE v_uid uuid := auth.uid(); v_name text := regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'); v_id uuid; v_code text;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;  -- _try_01: guests too (3 open)
  IF char_length(v_name) NOT BETWEEN 3 AND 60 THEN RETURN jsonb_build_object('status', 'Group.name_length'); END IF;
  IF (SELECT count(*) FROM public.share_group_table WHERE share_group_owner = v_uid AND share_group_closed_at IS NULL) >= (CASE WHEN public.is_guest() THEN 3 ELSE 20 END) THEN
    RETURN jsonb_build_object('status', 'Group.limit');
  END IF;
  v_code := public._share_group_code();
  INSERT INTO public.share_group_table (share_group_owner, share_group_name, share_group_code) VALUES (v_uid, v_name, v_code)
  RETURNING share_group_id INTO v_id;
  RETURN jsonb_build_object('status', 'Group.created', 'group_id', v_id, 'code', v_code);
END;
$function$;

CREATE OR REPLACE FUNCTION public.share_claim(p_ticket text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_name text;
  v_claim public.share_claim_table;
  v_moved int := 0;
  v_made int := 0;
  v_groups int := 0;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  SELECT users_username INTO v_name FROM public.users_table WHERE users_id = v_uid;
  IF v_name IS NULL THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;

  SELECT * INTO v_claim FROM public.share_claim_table WHERE share_claim_token = p_ticket FOR UPDATE;
  IF NOT FOUND OR v_claim.share_claim_used IS NOT NULL
     OR v_claim.share_claim_created < now() - interval '7 days' THEN
    RAISE EXCEPTION 'share_claim_invalid';
  END IF;

  UPDATE public.share_attempt_table a
     SET share_attempt_player = v_uid, share_attempt_name = v_name, share_attempt_guest = false
   WHERE a.share_attempt_player = v_claim.share_claim_guest
     AND NOT EXISTS (SELECT 1 FROM public.share_quiz_table q
                      WHERE q.share_quiz_id = a.share_quiz_id AND q.share_quiz_owner = v_uid)
     AND NOT EXISTS (SELECT 1 FROM public.share_attempt_table mine
                      WHERE mine.share_quiz_id = a.share_quiz_id AND mine.share_attempt_player = v_uid);
  GET DIAGNOSTICS v_moved = ROW_COUNT;

  -- _try_01: what the guest made comes too: quizzes, groups, and the groups they joined.
  UPDATE public.share_quiz_table SET share_quiz_owner = v_uid WHERE share_quiz_owner = v_claim.share_claim_guest;
  GET DIAGNOSTICS v_made = ROW_COUNT;
  UPDATE public.share_group_table SET share_group_owner = v_uid WHERE share_group_owner = v_claim.share_claim_guest;
  GET DIAGNOSTICS v_groups = ROW_COUNT;
  INSERT INTO public.share_group_member_table (share_group_id, users_id, joined_at)
  SELECT m.share_group_id, v_uid, m.joined_at FROM public.share_group_member_table m
  WHERE m.users_id = v_claim.share_claim_guest
    AND NOT EXISTS (SELECT 1 FROM public.share_group_table g WHERE g.share_group_id = m.share_group_id AND g.share_group_owner = v_uid)
  ON CONFLICT DO NOTHING;
  DELETE FROM public.share_group_member_table WHERE users_id = v_claim.share_claim_guest;

  UPDATE public.share_claim_table SET share_claim_used = now(), share_claim_by = v_uid
   WHERE share_claim_token = p_ticket;

  RETURN jsonb_build_object('moved', v_moved, 'made', v_made, 'groups', v_groups);
END;
$function$;

CREATE OR REPLACE FUNCTION public._guest_cleanup()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal', 'auth'
AS $function$
-- _try_01: what guests made more than 3 days ago and never moved to an account (still anonymous) goes:
-- their quizzes (with questions, options, plays, answers, comments) and their groups (with members).
-- Plays a guest made on other people's quizzes stay. Run daily by pg_cron.
DECLARE v_quizzes uuid[]; v_groups uuid[];
BEGIN
  SELECT COALESCE(array_agg(q.share_quiz_id), '{}') INTO v_quizzes
  FROM share_quiz_table q JOIN auth.users u ON u.id = q.share_quiz_owner
  WHERE u.is_anonymous AND q.share_quiz_created_at < now() - interval '3 days'
    AND NOT EXISTS (SELECT 1 FROM share_reward_table r WHERE r.share_quiz_id = q.share_quiz_id);
  SELECT COALESCE(array_agg(g.share_group_id), '{}') INTO v_groups
  FROM share_group_table g JOIN auth.users u ON u.id = g.share_group_owner
  WHERE u.is_anonymous AND g.share_group_created_at < now() - interval '3 days';
  -- quizzes in those groups go with them
  v_quizzes := v_quizzes || COALESCE((SELECT array_agg(share_quiz_id) FROM share_quiz_table
                                      WHERE share_group_id = ANY (v_groups) AND NOT (share_quiz_id = ANY (v_quizzes))
                                        AND NOT EXISTS (SELECT 1 FROM share_reward_table r WHERE r.share_quiz_id = share_quiz_table.share_quiz_id)), '{}');
  DELETE FROM share_answer_table WHERE share_attempt_id IN (SELECT share_attempt_id FROM share_attempt_table WHERE share_quiz_id = ANY (v_quizzes));
  DELETE FROM share_attempt_table WHERE share_quiz_id = ANY (v_quizzes);
  DELETE FROM share_comment_report_table WHERE share_comment_id IN (SELECT share_comment_id FROM share_comment_table WHERE share_quiz_id = ANY (v_quizzes));
  DELETE FROM share_comment_table WHERE share_quiz_id = ANY (v_quizzes);
  DELETE FROM share_option_table WHERE share_question_id IN (SELECT share_question_id FROM share_question_table WHERE share_quiz_id = ANY (v_quizzes));
  DELETE FROM share_question_table WHERE share_quiz_id = ANY (v_quizzes);
  DELETE FROM share_quiz_table WHERE share_quiz_id = ANY (v_quizzes);
  UPDATE share_quiz_table SET share_group_id = NULL WHERE share_group_id = ANY (v_groups);
  DELETE FROM share_group_member_table WHERE share_group_id = ANY (v_groups);
  DELETE FROM share_group_table WHERE share_group_id = ANY (v_groups);
  RETURN jsonb_build_object('quizzes', cardinality(v_quizzes), 'groups', cardinality(v_groups));
END;
$function$;

REVOKE ALL ON FUNCTION public._guest_cleanup() FROM PUBLIC, anon, authenticated;
SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = 'guest-cleanup';
SELECT cron.schedule('guest-cleanup', '15 3 * * *', $$SELECT public._guest_cleanup()$$);

DO $test$
DECLARE v_guest uuid := gen_random_uuid(); v_acct uuid; q jsonb; g jsonb; v_ticket text; r jsonb; v_old_q uuid; v_old_g uuid; c jsonb;
        v_questions jsonb := (SELECT jsonb_agg(jsonb_build_object('body', 'Q' || n || '?', 'options',
                               jsonb_build_array(jsonb_build_object('body', 'Right', 'correct', true), jsonb_build_object('body', 'Wrong', 'correct', false))))
                              FROM generate_series(1, 5) n);
BEGIN
  INSERT INTO auth.users (id, is_anonymous, aud, role, created_at, updated_at) VALUES (v_guest, true, 'authenticated', 'authenticated', now(), now());
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  g := share_group_create('Try class');
  IF g->>'status' <> 'Group.created' THEN RAISE EXCEPTION 'TEST: guest group %', g; END IF;
  q := share_create_quiz('Try quiz', v_questions, 20, (g->>'group_id')::uuid);
  IF q->>'code' IS NULL THEN RAISE EXCEPTION 'TEST: guest quiz'; END IF;
  PERFORM share_create_quiz('Try 2', v_questions, 20); PERFORM share_create_quiz('Try 3', v_questions, 20);
  BEGIN PERFORM share_create_quiz('Try 4', v_questions, 20); RAISE EXCEPTION 'TEST: a 4th guest quiz';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'share_quiz_limit' THEN RAISE; END IF; END;
  v_ticket := (share_claim_ticket()->>'ticket');

  -- signs up: everything moves
  SELECT users_id INTO v_acct FROM users_table LIMIT 1;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_acct, 'role', 'authenticated')::text, true);
  r := share_claim(v_ticket);
  IF (r->>'made')::int <> 3 OR (r->>'groups')::int <> 1 THEN RAISE EXCEPTION 'TEST: claim %', r; END IF;
  IF (SELECT share_quiz_owner FROM share_quiz_table WHERE share_quiz_code = q->>'code') <> v_acct THEN RAISE EXCEPTION 'TEST: quiz not moved'; END IF;

  -- another guest who never signs up, 4 days ago: cleaned
  v_guest := gen_random_uuid();
  INSERT INTO auth.users (id, is_anonymous, aud, role, created_at, updated_at) VALUES (v_guest, true, 'authenticated', 'authenticated', now(), now());
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  g := share_group_create('Old class'); v_old_g := (g->>'group_id')::uuid;
  q := share_create_quiz('Old quiz', v_questions, 20, v_old_g); v_old_q := (q->>'quiz_id')::uuid;
  UPDATE share_quiz_table SET share_quiz_created_at = now() - interval '4 days' WHERE share_quiz_id = v_old_q;
  UPDATE share_group_table SET share_group_created_at = now() - interval '4 days' WHERE share_group_id = v_old_g;
  c := _guest_cleanup();
  IF EXISTS (SELECT 1 FROM share_quiz_table WHERE share_quiz_id = v_old_q) OR EXISTS (SELECT 1 FROM share_group_table WHERE share_group_id = v_old_g) THEN RAISE EXCEPTION 'TEST: not cleaned %', c; END IF;
  IF NOT EXISTS (SELECT 1 FROM share_quiz_table WHERE share_quiz_code IS NOT NULL AND share_quiz_owner = v_acct AND share_quiz_title = 'Try quiz') THEN RAISE EXCEPTION 'TEST: claimed quiz was cleaned'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK guest=group+3quizzes(4th refused) claim=%  cleanup=%', r, c;
END
$test$;
ROLLBACK;
