-- schema:   public
-- function: share_answer(p_attempt uuid, p_option uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_answer(p_attempt uuid, p_option uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_attempt public.share_attempt_table;
  v_quiz public.share_quiz_table;
  v_question uuid;
  v_limit_ms int;
  v_elapsed int;
  v_right boolean := false;
  v_rank int;
  v_players int;
BEGIN
  SELECT * INTO v_attempt FROM public.share_attempt_table WHERE share_attempt_id = p_attempt FOR UPDATE;
  IF NOT FOUND OR v_uid IS NULL OR v_attempt.share_attempt_player <> v_uid THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;
  IF v_attempt.share_attempt_done IS NOT NULL THEN
    RAISE EXCEPTION 'share_already_played';
  END IF;
  SELECT * INTO v_quiz FROM public.share_quiz_table WHERE share_quiz_id = v_attempt.share_quiz_id;

  v_question := v_attempt.share_attempt_order[v_attempt.share_attempt_index + 1];
  v_limit_ms := v_quiz.share_quiz_seconds * 1000;
  v_elapsed := greatest(0, floor(extract(epoch FROM now() - v_attempt.share_attempt_served) * 1000))::int;

  IF p_option IS NOT NULL THEN
    SELECT share_option_is_correct INTO v_right FROM public.share_option_table
     WHERE share_option_id = p_option AND share_question_id = v_question;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'share_bad_answer';
    END IF;
    IF v_elapsed > v_limit_ms + 3000 THEN
      v_right := false;
    END IF;
  END IF;

  INSERT INTO public.share_answer_table (share_attempt_id, share_question_id, share_option_id, share_answer_right, share_answer_ms)
  VALUES (v_attempt.share_attempt_id, v_question, p_option, v_right, least(v_elapsed, v_limit_ms));

  UPDATE public.share_attempt_table SET
    share_attempt_correct = share_attempt_correct + CASE WHEN v_right THEN 1 ELSE 0 END,
    share_attempt_ms = share_attempt_ms + least(v_elapsed, v_limit_ms),
    share_attempt_index = share_attempt_index + 1,
    share_attempt_served = now() + interval '2300 milliseconds',   -- _pace_01
    share_attempt_done = CASE WHEN share_attempt_index + 1 >= cardinality(share_attempt_order) THEN now() END
   WHERE share_attempt_id = v_attempt.share_attempt_id
  RETURNING * INTO v_attempt;

  IF v_attempt.share_attempt_done IS NULL THEN
    RETURN jsonb_build_object(
      'done', false,
      'starts_in_ms', 2300,
      'left_ms', v_limit_ms,
      'index', v_attempt.share_attempt_index,
      'total', cardinality(v_attempt.share_attempt_order),
      'served_at', v_attempt.share_attempt_served,
      'question', public._share_question_json(v_attempt));
  END IF;

  v_rank := public._share_rank(v_attempt);
  SELECT count(*) INTO v_players FROM public.share_attempt_table
   WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_done IS NOT NULL;

  -- Tell open leaderboards. Never let a Realtime problem fail the answer.
  BEGIN
    PERFORM realtime.send(
      jsonb_build_object('code', v_quiz.share_quiz_code, 'players', v_players),
      'leaderboard', 'share:' || v_quiz.share_quiz_code, false);
  EXCEPTION WHEN others THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'done', true,
    'correct', v_attempt.share_attempt_correct,
    'total', cardinality(v_attempt.share_attempt_order),
    'ms', v_attempt.share_attempt_ms,
    'rank', v_rank,
    'players', v_players);
END;
$function$

