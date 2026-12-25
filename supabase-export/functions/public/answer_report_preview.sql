-- schema:   public
-- function: answer_report_preview(p_locale text, p_questions_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.answer_report_preview(p_locale text, p_questions_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _trust_02: before upholding, what it costs: each settled paid game re-ranked without the question,
-- and what Academix would pay. A member whose prize is held or voided by a prize check is not paid.
DECLARE v_user uuid := auth.uid();
BEGIN
  IF NOT public._is_examiner(v_user) THEN
    RETURN jsonb_build_object('status', 'Report.not_allowed');
  END IF;
  RETURN (
    WITH rows AS (
      SELECT p.pools_id, r.*, GREATEST(r.new_price - r.old_price, 0) AS diff,
             EXISTS (SELECT 1 FROM prize_hold_table h WHERE h.pools_id = p.pools_id AND h.users_id = r.users_id AND h.hold_status IN ('held', 'voided')) AS held
      FROM _correction_pools(p_questions_id) p(pools_id), LATERAL _correction_ranks(p.pools_id, p_questions_id) r
    )
    SELECT jsonb_build_object(
      'status', 'Report.preview',
      'games', (SELECT count(DISTINCT pools_id) FROM rows),
      'players', (SELECT count(*) FROM rows WHERE diff > 0 AND NOT held),
      'total', COALESCE((SELECT sum(diff) FROM rows WHERE diff > 0 AND NOT held), 0),
      'held', (SELECT count(*) FROM rows WHERE diff > 0 AND held),
      'reporters', (SELECT count(*) FROM answer_report_table WHERE questions_id = p_questions_id AND report_status = 'open'),
      'credit', 100,
      'payouts', COALESCE((SELECT jsonb_agg(jsonb_build_object(
          'pools_id', pools_id, 'old_rank', old_rank, 'new_rank', new_rank, 'amount', diff, 'held', held,
          'player', get_user_fields(users_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image'])) ORDER BY diff DESC)
        FROM rows WHERE diff > 0), '[]'::jsonb)));
END;
$function$

