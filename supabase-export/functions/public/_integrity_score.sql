-- schema:   public
-- function: _integrity_score(p_pool uuid, p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._integrity_score(p_pool uuid, p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  WITH sig AS (
    SELECT t.question_tracker_signals AS s, t.question_tracker_question_status AS st, t.question_tracker_time_taken AS tt
    FROM question_tracker_table t
    JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
    WHERE pqt.pools_id = p_pool AND t.users_id = p_user
  ), per_q AS (
    SELECT
      (CASE WHEN jsonb_typeof(s->'left_app') = 'number' THEN (s->>'left_app')::numeric ELSE 0 END) > 0 AS left_app,
      ((CASE WHEN jsonb_typeof(s->'copy') = 'number' THEN (s->>'copy')::numeric ELSE 0 END)
        + (CASE WHEN jsonb_typeof(s->'paste') = 'number' THEN (s->>'paste')::numeric ELSE 0 END)) > 0 AS copy_paste,
      (CASE WHEN jsonb_typeof(s->'blur') = 'number' THEN (s->>'blur')::numeric ELSE 0 END) > 0 AS blur,
      (st = 'Question.completed' AND tt < 0.8) AS fast
    FROM sig
  ), pen AS (
    SELECT left_app, copy_paste, blur, fast,
           (CASE WHEN left_app THEN 15 ELSE 0 END) + (CASE WHEN copy_paste THEN 20 ELSE 0 END)
         + (CASE WHEN fast THEN 10 ELSE 0 END) + (CASE WHEN blur THEN 5 ELSE 0 END) AS p
    FROM per_q
  )
  SELECT jsonb_build_object(
    -- _quiz_05: another seat in this game joined from the same device: -40, and it counts as one
    -- flagged item (so it holds a prize together with one other flagged question, never alone).
    'score', GREATEST(0, 100 - COALESCE(SUM(p), 0) - CASE WHEN public._seat_shared(p_pool, p_user) THEN 40 ELSE 0 END)::int,
    'questions', COUNT(*),
    'questions_flagged', COUNT(*) FILTER (WHERE p > 0) + CASE WHEN public._seat_shared(p_pool, p_user) THEN 1 ELSE 0 END,
    'shared_device', public._seat_shared(p_pool, p_user),
    'left_app', COUNT(*) FILTER (WHERE left_app),
    'copy_paste', COUNT(*) FILTER (WHERE copy_paste),
    'fast', COUNT(*) FILTER (WHERE fast),
    'blur', COUNT(*) FILTER (WHERE blur))
  FROM pen
$function$

