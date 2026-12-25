-- schema:   public
-- function: _correction_ranks(p_pool uuid, p_question uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._correction_ranks(p_pool uuid, p_question uuid)
 RETURNS TABLE(users_id uuid, old_rank integer, new_rank integer, old_price numeric, new_price numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _trust_02: the game ranked again without one question, by rank_pool_quiz's own order (right
  -- answers, then answered anything, then the server's time, then who joined first). A prize belongs to
  -- a rank, so the new prize is what the member who held that rank was given.
  WITH bad AS (
    SELECT pools_question_id FROM pools_question_table WHERE pools_id = p_pool AND questions_id = p_question
  ), m AS (
    SELECT pmt.users_id, pmt.pools_members_rank AS old_rank, COALESCE(pmt.pools_members_price, 0) AS old_price,
           pmt.pools_completed_question_tracker_size - (
             SELECT count(*) FROM question_tracker_table t
             WHERE t.users_id = pmt.users_id AND t.pools_question_id IN (SELECT pools_question_id FROM bad)
               AND t.question_tracker_question_status = 'Question.completed') AS size_new,
           NOT EXISTS (
             SELECT 1 FROM question_tracker_table qtt
             JOIN pools_question_table pqt ON pqt.pools_question_id = qtt.pools_question_id
             WHERE pqt.pools_id = p_pool AND qtt.users_id = pmt.users_id) AS no_show,
           pmt.pools_completed_question_tracker_time AS tm, pmt.sort_created_id AS joined
    FROM pools_members_table pmt WHERE pmt.pools_id = p_pool
  ), r AS (
    SELECT m.*, (ROW_NUMBER() OVER (ORDER BY size_new DESC, no_show ASC, tm ASC, joined ASC))::int AS new_rank FROM m
  )
  SELECT r.users_id, r.old_rank, r.new_rank, r.old_price, COALESCE(p.pools_members_price, 0)
  FROM r LEFT JOIN pools_members_table p ON p.pools_id = p_pool AND p.pools_members_rank = r.new_rank
$function$

