-- schema:   public
-- function: share_reward_quote(p_amount_each numeric, p_winners integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_reward_quote(p_amount_each numeric, p_winners integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: what a reward would cost the host now (the fund and the fee), before they publish.
DECLARE v_uid uuid := auth.uid(); v_total numeric := round(COALESCE(p_amount_each, 0)) * COALESCE(p_winners, 0); v_first boolean;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Reward.sign_up'); END IF;
  v_first := NOT EXISTS (SELECT 1 FROM share_reward_table WHERE host_id = v_uid);
  RETURN jsonb_build_object('status', 'Reward.quote', 'total', v_total, 'fee', CASE WHEN v_first THEN 0 ELSE round(v_total * 0.10) END,
    'first_free', v_first, 'balance', COALESCE((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = v_uid), 0));
END;
$function$;
