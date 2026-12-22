-- schema:   public
-- function: practice_stats(p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.practice_stats(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v record;
BEGIN
  IF v_user IS NULL OR public.is_guest() THEN
    RETURN jsonb_build_object('status', 'Practice.sign_in');
  END IF;
  SELECT count(*) AS rounds, COALESCE(sum(answered), 0) AS answered, COALESCE(sum(correct), 0) AS correct,
         COALESCE(sum(time_ms), 0) AS time_ms, COALESCE(max(best_run), 0) AS best_run, max(started_at) AS last_at,
         count(*) FILTER (WHERE started_at > now() - INTERVAL '7 days') AS week
  INTO v
  FROM practice_round_table WHERE users_id = v_user AND answered > 0;
  RETURN jsonb_build_object(
    'status', 'PracticeStats.success',
    'rounds', v.rounds,
    'answered', v.answered,
    'correct', v.correct,
    'accuracy', CASE WHEN v.answered > 0 THEN ROUND(v.correct * 100.0 / v.answered) ELSE 0 END,
    'average_ms', CASE WHEN v.answered > 0 THEN v.time_ms / v.answered ELSE 0 END,
    'best_run', v.best_run,
    'rounds_this_week', v.week,
    'last_round_at', v.last_at,
    'strongest', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('topic', _practice_topic_json(s.topics_id, p_locale), 'answered', s.a, 'accuracy', ROUND(s.c * 100.0 / s.a)) ORDER BY s.c::numeric / s.a DESC, s.a DESC)
      FROM (SELECT topics_id, sum(answered) AS a, sum(correct) AS c FROM practice_round_table
            WHERE users_id = v_user AND answered > 0 GROUP BY topics_id HAVING sum(answered) >= 5
            ORDER BY sum(correct)::numeric / sum(answered) DESC, sum(answered) DESC LIMIT 3) s), '[]'::jsonb));
END;
$function$

