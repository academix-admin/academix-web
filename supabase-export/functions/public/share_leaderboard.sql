-- schema:   public
-- function: share_leaderboard(p_code text, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_leaderboard(p_code text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_quiz public.share_quiz_table;
  v_mine public.share_attempt_table;
  v_rows jsonb;
BEGIN
  SELECT * INTO v_quiz FROM public.share_quiz_table
   WHERE share_quiz_code = lower(btrim(coalesce(p_code, ''))) AND share_quiz_status <> 'hidden';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'share_not_found';
  END IF;

  SELECT coalesce(jsonb_agg(r ORDER BY (r ->> 'rank')::int), '[]'::jsonb) INTO v_rows
    FROM (
      SELECT jsonb_build_object(
               'rank', row_number() OVER (ORDER BY a.share_attempt_correct DESC, a.share_attempt_ms, a.share_attempt_done),
               'name', a.share_attempt_name,
               'guest', a.share_attempt_guest,
               'image', CASE WHEN a.share_attempt_guest THEN NULL ELSE u.users_image END,
               'correct', a.share_attempt_correct,
               'total', cardinality(a.share_attempt_order),
               'ms', a.share_attempt_ms,
               'is_me', a.share_attempt_player = v_uid) AS r
        FROM public.share_attempt_table a
        LEFT JOIN public.users_table u ON u.users_id = a.share_attempt_player AND NOT a.share_attempt_guest
       WHERE a.share_quiz_id = v_quiz.share_quiz_id AND a.share_attempt_done IS NOT NULL
       ORDER BY a.share_attempt_correct DESC, a.share_attempt_ms, a.share_attempt_done
       LIMIT greatest(1, least(coalesce(p_limit, 20), 100))
    ) s;

  IF v_uid IS NOT NULL THEN
    SELECT * INTO v_mine FROM public.share_attempt_table
     WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_player = v_uid AND share_attempt_done IS NOT NULL;
  END IF;

  RETURN jsonb_build_object(
    'code', v_quiz.share_quiz_code,
    'title', v_quiz.share_quiz_title,
    'status', v_quiz.share_quiz_status,
    'players', (SELECT count(*) FROM public.share_attempt_table
                 WHERE share_quiz_id = v_quiz.share_quiz_id AND share_attempt_done IS NOT NULL),
    'rows', v_rows,
    'me', CASE WHEN v_mine.share_attempt_id IS NULL THEN NULL ELSE jsonb_build_object(
      'rank', public._share_rank(v_mine),
      'correct', v_mine.share_attempt_correct,
      'total', cardinality(v_mine.share_attempt_order),
      'ms', v_mine.share_attempt_ms) END);
END;
$function$

