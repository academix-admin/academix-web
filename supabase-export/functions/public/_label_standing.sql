-- schema:   public
-- function: _label_standing(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._label_standing(p_user uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object(
    'today', (SELECT count(*) FROM label_ticket_table WHERE users_id = p_user AND answered_at >= date_trunc('day', now() AT TIME ZONE 'Africa/Lagos') AT TIME ZONE 'Africa/Lagos'),
    'cap', public._label_cfg('label_daily_cap', 100),
    'answered', coalesce(w.answered, 0), 'checks_seen', coalesce(w.gold_seen, 0),
    'quality', CASE WHEN coalesce(w.gold_seen, 0) = 0 THEN NULL ELSE round(w.gold_right::numeric / w.gold_seen, 2) END,
    'min_checks', public._label_cfg('label_min_gold', 5), 'min_quality', public._label_cfg('label_min_accuracy', 0.8),
    'pending', coalesce(w.pending, 0), 'paid_total', coalesce(w.paid_total, 0),
    'reward', public._label_cfg('label_reward', 2), 'payout_at', public._label_cfg('label_payout_at', 20))
  FROM (SELECT 1) x LEFT JOIN label_worker_table w ON w.users_id = p_user
$function$

