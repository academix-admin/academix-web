-- Back to no feed. Quizzes posted to it stay as ordinary shared quizzes (their links still work).
BEGIN;
SELECT cron.unschedule('feed-roll') WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'feed-roll');
DROP TRIGGER IF EXISTS feed_no_reward ON public.share_reward_table;
DROP TRIGGER IF EXISTS feed_not_paid ON public.question_bank_draft_table;
DO $$ BEGIN
  EXECUTE replace(replace(pg_get_functiondef('public.bank_publish(uuid,uuid,boolean,numeric)'::regprocedure), chr(13), ''), 'AND bank_draft_feed IS NULL AND bank_draft_passed', 'AND bank_draft_passed');
END $$;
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
DO $$ DECLARE f record; BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND (p.proname ~ '^_?feed_' OR p.proname = '_share_insert_quiz') LOOP EXECUTE format('DROP FUNCTION %s', f.sig); END LOOP;
END $$;
DROP INDEX public.share_attempt_started_idx, public.share_attempt_done_idx;
DROP TABLE public.feed_search_table, public.feed_event_table, public.feed_mark_table, public.feed_taste_table, public.feed_seen_table, public.feed_quiz_table, public.feed_setting_table, public.feed_topic_table;
ALTER TABLE public.share_question_table DROP COLUMN share_question_note, DROP COLUMN feed_answers, DROP COLUMN feed_rights;
-- bank_draft_feed STAYS: it says which questions the public has seen, and they must never become paid ones.
COMMIT;
