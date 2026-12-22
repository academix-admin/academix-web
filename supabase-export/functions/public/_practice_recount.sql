-- schema:   public
-- function: _practice_recount(p_round uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_recount(p_round uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  UPDATE practice_round_table r
  SET answered = s.answered, correct = s.correct, time_ms = s.time_ms, best_run = s.best_run
  FROM (
    SELECT count(*) FILTER (WHERE a.answered_at IS NOT NULL) AS answered,
           count(*) FILTER (WHERE a.correct) AS correct,
           COALESCE(sum((EXTRACT(EPOCH FROM (a.answered_at - a.served_at)) * 1000)::bigint) FILTER (WHERE a.answered_at IS NOT NULL), 0) AS time_ms,
           COALESCE((SELECT max(c) FROM (
               SELECT count(*) AS c FROM (
                 SELECT x.position - row_number() OVER (ORDER BY x.position) AS grp
                 FROM practice_answer_table x WHERE x.practice_round_id = p_round AND x.correct) y
               GROUP BY y.grp) z), 0) AS best_run
    FROM practice_answer_table a WHERE a.practice_round_id = p_round
  ) s
  WHERE r.practice_round_id = p_round
$function$

