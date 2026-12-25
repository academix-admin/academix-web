-- schema:   public
-- function: _correction_pools(p_question uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._correction_pools(p_question uuid)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _trust_02: settled paid games that used the question.
  SELECT DISTINCT pt.pools_id
  FROM pools_question_table pqt JOIN pools_table pt ON pt.pools_id = pqt.pools_id
  WHERE pqt.questions_id = p_question
    AND pt.pools_rewarded_at IS NOT NULL
    AND COALESCE(pt.pools_total_amount, 0) > 0
$function$

