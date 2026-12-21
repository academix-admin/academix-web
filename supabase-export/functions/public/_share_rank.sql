-- schema:   public
-- function: _share_rank(p_attempt share_attempt_table)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_rank(p_attempt share_attempt_table)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT 1 + count(*)::int
    FROM public.share_attempt_table a
   WHERE a.share_quiz_id = p_attempt.share_quiz_id
     AND a.share_attempt_done IS NOT NULL
     AND (a.share_attempt_correct > p_attempt.share_attempt_correct
          OR (a.share_attempt_correct = p_attempt.share_attempt_correct AND a.share_attempt_ms < p_attempt.share_attempt_ms)
          OR (a.share_attempt_correct = p_attempt.share_attempt_correct AND a.share_attempt_ms = p_attempt.share_attempt_ms
              AND a.share_attempt_done < p_attempt.share_attempt_done));
$function$

