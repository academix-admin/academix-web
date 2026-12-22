BEGIN;
SELECT cron.unschedule('pairing-scan');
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
    'score', GREATEST(0, 100 - COALESCE(SUM(p), 0))::int,
    'questions', COUNT(*),
    'questions_flagged', COUNT(*) FILTER (WHERE p > 0),
    'left_app', COUNT(*) FILTER (WHERE left_app),
    'copy_paste', COUNT(*) FILTER (WHERE copy_paste),
    'fast', COUNT(*) FILTER (WHERE fast),
    'blur', COUNT(*) FILTER (WHERE blur))
  FROM pen
$function$;

CREATE OR REPLACE FUNCTION public.integrity_holds(p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN
    RETURN jsonb_build_object('status', 'Hold.not_allowed');
  END IF;
  RETURN jsonb_build_object('status', 'Hold.list', 'holds', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'prize_hold_id', h.prize_hold_id, 'pools_id', h.pools_id, 'amount', h.amount, 'score', h.score, 'evidence', h.evidence,
      'void_votes', cardinality(h.void_votes), 'you_voted', auth.uid() = ANY (h.void_votes),
      'created_at', h.created_at, 'release_at', h.created_at + INTERVAL '72 hours',
      'topic', (SELECT translation FROM translate(t.topics_identity, p_locale)),
      'player', get_user_fields(h.users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])
    ) ORDER BY h.created_at)
    FROM prize_hold_table h
    JOIN pools_table p ON p.pools_id = h.pools_id
    LEFT JOIN topics_table t ON t.topics_id = p.topics_id
    WHERE h.hold_status = 'held'), '[]'::jsonb));
END;
$function$;
DROP FUNCTION IF EXISTS public.pairing_scan();
DROP FUNCTION IF EXISTS public.seat_record(uuid, uuid, uuid);
DROP FUNCTION IF EXISTS public._seat_shared(uuid, uuid);
DROP FUNCTION IF EXISTS public.play_grant_record(uuid, uuid, uuid);
DROP FUNCTION IF EXISTS public.play_grant_check(uuid, uuid, uuid);
DROP FUNCTION IF EXISTS public.play_grant_issue(uuid, uuid);
DROP FUNCTION IF EXISTS public._play_grant_rules();
-- tables kept (records): play_grant_table, seat_device_table, pairing_flag_table
COMMIT;
