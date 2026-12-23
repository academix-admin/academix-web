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
  IF v_uid IS NULL OR public.is_guest()
     OR NOT EXISTS (SELECT 1 FROM public.users_table WHERE users_id = v_uid) THEN
    RAISE EXCEPTION 'share_sign_up_required';
  END IF;
  IF (SELECT count(*) FROM public.share_quiz_table
       WHERE share_quiz_owner = v_uid AND share_quiz_created_at > now() - interval '1 day') >= 10 THEN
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
  IF v_uid IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Group.sign_up'); END IF;
  IF char_length(v_name) NOT BETWEEN 3 AND 60 THEN RETURN jsonb_build_object('status', 'Group.name_length'); END IF;
  IF (SELECT count(*) FROM public.share_group_table WHERE share_group_owner = v_uid AND share_group_closed_at IS NULL) >= 20 THEN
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

  UPDATE public.share_claim_table SET share_claim_used = now(), share_claim_by = v_uid
   WHERE share_claim_token = p_ticket;

  RETURN jsonb_build_object('moved', v_moved);
END;
$function$;

SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = 'guest-cleanup';
DROP FUNCTION IF EXISTS public._guest_cleanup();
COMMIT;
