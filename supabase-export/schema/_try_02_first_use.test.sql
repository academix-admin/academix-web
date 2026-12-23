BEGIN;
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
  -- _try_02: a guest's first quiz is free to try; the next one asks them to sign up.
  IF public.is_guest() AND EXISTS (SELECT 1 FROM public.share_quiz_table WHERE share_quiz_owner = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_to_continue';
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
  -- _try_02: a guest's first group is free to try; the next one asks them to sign up.
  IF public.is_guest() AND EXISTS (SELECT 1 FROM public.share_group_table WHERE share_group_owner = v_uid) THEN
    RETURN jsonb_build_object('status', 'Group.sign_up_to_continue');
  END IF;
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

DO $test$
DECLARE v_guest uuid := gen_random_uuid(); g jsonb; q jsonb;
        v_questions jsonb := (SELECT jsonb_agg(jsonb_build_object('body', 'Q' || n || '?', 'options',
                               jsonb_build_array(jsonb_build_object('body', 'Right', 'correct', true), jsonb_build_object('body', 'Wrong', 'correct', false))))
                              FROM generate_series(1, 5) n);
BEGIN
  INSERT INTO auth.users (id, is_anonymous, aud, role, created_at, updated_at) VALUES (v_guest, true, 'authenticated', 'authenticated', now(), now());
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_guest, 'role', 'authenticated', 'is_anonymous', true)::text, true);
  g := share_group_create('First group');
  IF g->>'status' <> 'Group.created' THEN RAISE EXCEPTION 'TEST: first group %', g; END IF;
  IF share_group_create('Second group')->>'status' <> 'Group.sign_up_to_continue' THEN RAISE EXCEPTION 'TEST: second group allowed'; END IF;
  q := share_create_quiz('First', v_questions, 20, (g->>'group_id')::uuid);
  BEGIN PERFORM share_create_quiz('Second', v_questions, 20); RAISE EXCEPTION 'TEST: second quiz allowed';
  EXCEPTION WHEN OTHERS THEN IF SQLERRM <> 'share_sign_up_to_continue' THEN RAISE; END IF; END;
  RAISE EXCEPTION 'DRYRUN_OK first group and quiz free, second of each asks to sign up';
END
$test$;
ROLLBACK;
