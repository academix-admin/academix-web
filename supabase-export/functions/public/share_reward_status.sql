-- schema:   public
-- function: share_reward_status(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_reward_status(p_code text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: a quiz's reward for its page: what it pays, how many places are left, and whether you won.
DECLARE v_uid uuid := auth.uid(); q share_quiz_table; r share_reward_table; w share_reward_winner_table;
BEGIN
  SELECT * INTO q FROM share_quiz_table WHERE share_quiz_code = lower(btrim(coalesce(p_code, '')));
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Reward.none'); END IF;
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = q.share_quiz_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Reward.none'); END IF;
  SELECT * INTO w FROM share_reward_winner_table WHERE share_quiz_id = q.share_quiz_id AND users_id = v_uid;
  RETURN jsonb_build_object('status', 'Reward.ok', 'kind', r.kind, 'amount_each', r.amount_each, 'winners', r.winners, 'pass_pct', r.pass_pct,
    'left', GREATEST(r.winners - (SELECT count(*) FROM share_reward_winner_table x WHERE x.share_quiz_id = q.share_quiz_id AND x.status IN ('paid', 'pending', 'failed')), 0),
    'closed', r.status = 'closed', 'refunded', CASE WHEN q.share_quiz_owner = v_uid THEN r.refunded END,
    'you', CASE WHEN w.users_id IS NULL THEN NULL ELSE jsonb_build_object('place', w.place, 'status', w.status, 'paid_as', w.paid_as) END);
END;
$function$;
