-- schema:   public
-- function: practice_finish(p_locale text, p_round_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_finish(p_locale text, p_round_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_round practice_round_table; v_streak jsonb;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id AND users_id = v_user FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('status', 'Practice.not_found');
  END IF;
  PERFORM _practice_recount(p_round_id);
  IF v_round.finished_at IS NULL THEN
    UPDATE practice_round_table SET finished_at = now() WHERE practice_round_id = p_round_id;
  END IF;
  SELECT * INTO v_round FROM practice_round_table WHERE practice_round_id = p_round_id;
  IF v_round.answered > 0 THEN
    v_streak := claim_user_streaks(p_locale);
  END IF;
  RETURN jsonb_build_object(
    'status', 'Practice.finished',
    'practice_round_id', p_round_id,
    'topic', _practice_topic_json(v_round.topics_id, p_locale),
    'total', cardinality(v_round.questions),
    'answered', v_round.answered,
    'correct', v_round.correct,
    'accuracy', CASE WHEN v_round.answered > 0 THEN ROUND(v_round.correct * 100.0 / v_round.answered) ELSE 0 END,
    'average_ms', CASE WHEN v_round.answered > 0 THEN v_round.time_ms / v_round.answered ELSE 0 END,
    'best_run', v_round.best_run,
    'streak_status', v_streak->>'status',
    'daily_streaks_details', v_streak->'daily_streaks_details');
END;
$function$

