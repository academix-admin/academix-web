-- schema:   public
-- function: _share_reward_pay(p_quiz uuid, p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_reward_pay(p_quiz uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: pay one pending winner (an account): cash to the balance if the host chose cash and the winner
-- is 18 or over, otherwise play credit for 30 days.
DECLARE r share_reward_table; w share_reward_winner_table; tid uuid; v_code jsonb;
BEGIN
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = p_quiz;
  SELECT * INTO w FROM share_reward_winner_table WHERE share_quiz_id = p_quiz AND users_id = p_user FOR UPDATE;
  IF NOT FOUND OR w.status <> 'pending' THEN RETURN; END IF;
  IF r.kind = 'cash' AND _share_is_adult(p_user) THEN
    tid := _share_credit_cash(p_user, r.amount_each);
    UPDATE share_reward_winner_table SET status = CASE WHEN tid IS NULL THEN 'failed' ELSE 'paid' END, tx = tid, paid_as = 'cash', paid_at = now()
    WHERE share_quiz_id = p_quiz AND users_id = p_user;
  ELSE
    v_code := _play_credit(p_user, r.amount_each, 'GROUP', now() + interval '30 days', 'GROUP');
    UPDATE share_reward_winner_table SET status = 'paid', code = (v_code->>'redeem_code_id')::uuid, paid_as = 'credit', paid_at = now()
    WHERE share_quiz_id = p_quiz AND users_id = p_user;
  END IF;
END;
$function$

