-- schema:   public
-- function: share_reward_fund(p_quiz_id uuid, p_kind text, p_amount_each numeric, p_winners integer, p_pass_pct integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.share_reward_fund(p_quiz_id uuid, p_kind text, p_amount_each numeric, p_winners integer, p_pass_pct integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: the host puts up the reward for their open quiz before anyone plays: amount each x winners,
-- plus 10% from their second reward quiz (the first is free). Taken from their balance now.
DECLARE v_uid uuid := auth.uid(); q share_quiz_table; v_total numeric; v_fee numeric; v_first boolean; v_bal numeric; v_tx uuid; v_fee_tx uuid;
BEGIN
  IF v_uid IS NULL OR public.is_guest() THEN RETURN jsonb_build_object('status', 'Reward.sign_up'); END IF;
  SELECT * INTO q FROM share_quiz_table WHERE share_quiz_id = p_quiz_id FOR UPDATE;
  IF NOT FOUND OR q.share_quiz_owner <> v_uid THEN RETURN jsonb_build_object('status', 'Reward.not_yours'); END IF;
  IF q.share_quiz_status <> 'open' OR q.share_quiz_plays > 0 THEN RETURN jsonb_build_object('status', 'Reward.too_late'); END IF;
  IF EXISTS (SELECT 1 FROM share_reward_table WHERE share_quiz_id = p_quiz_id) THEN RETURN jsonb_build_object('status', 'Reward.already'); END IF;
  IF p_kind NOT IN ('cash', 'credit') OR COALESCE(p_amount_each, 0) < 50 OR COALESCE(p_winners, 0) NOT BETWEEN 1 AND 500
     OR COALESCE(p_pass_pct, 0) NOT BETWEEN 50 AND 100 THEN
    RETURN jsonb_build_object('status', 'Reward.invalid');
  END IF;
  v_total := round(p_amount_each) * p_winners;
  v_first := NOT EXISTS (SELECT 1 FROM share_reward_table WHERE host_id = v_uid);
  v_fee := CASE WHEN v_first THEN 0 ELSE round(v_total * 0.10) END;
  SELECT users_balance_amount INTO v_bal FROM personal.users_balance_table WHERE users_id = v_uid;
  IF COALESCE(v_bal, 0) < v_total + v_fee THEN
    RETURN jsonb_build_object('status', 'Reward.short', 'needed', v_total + v_fee, 'balance', COALESCE(v_bal, 0));
  END IF;
  v_tx := _share_debit(v_uid, v_total);
  IF v_tx IS NULL THEN RETURN jsonb_build_object('status', 'Reward.payment_failed'); END IF;
  IF v_fee > 0 THEN
    v_fee_tx := _share_debit(v_uid, v_fee);
    IF v_fee_tx IS NULL THEN RAISE EXCEPTION 'share_reward_fee_failed'; END IF;  -- undoes the fund too
  END IF;
  INSERT INTO share_reward_table (share_quiz_id, host_id, kind, amount_each, winners, pass_pct, fee, fund_tx, fee_tx)
  VALUES (p_quiz_id, v_uid, p_kind, round(p_amount_each), p_winners, p_pass_pct, v_fee, v_tx, v_fee_tx);
  RETURN jsonb_build_object('status', 'Reward.funded', 'total', v_total, 'fee', v_fee, 'first_free', v_first);
END;
$function$

