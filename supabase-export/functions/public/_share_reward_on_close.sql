-- schema:   public
-- function: _share_reward_on_close()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_reward_on_close()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: the quiz closed. Guests who won but never signed up lose the place; what nobody won (and what
-- could not be paid) goes back to the host's balance. The fee is not returned (§10.2).
DECLARE r share_reward_table; v_paid int; v_back numeric; tid uuid;
BEGIN
  SELECT * INTO r FROM share_reward_table WHERE share_quiz_id = NEW.share_quiz_id AND status = 'funded' FOR UPDATE;
  IF NOT FOUND THEN RETURN NEW; END IF;
  UPDATE share_reward_winner_table SET status = 'expired' WHERE share_quiz_id = NEW.share_quiz_id AND status = 'pending';
  SELECT count(*) INTO v_paid FROM share_reward_winner_table WHERE share_quiz_id = NEW.share_quiz_id AND status = 'paid';
  v_back := (r.winners - v_paid) * r.amount_each;
  IF v_back > 0 THEN tid := _share_credit_cash(r.host_id, v_back); END IF;
  UPDATE share_reward_table SET status = 'closed', closed_at = now(), refunded = CASE WHEN v_back > 0 AND tid IS NOT NULL THEN v_back ELSE 0 END, refund_tx = tid
  WHERE share_quiz_id = NEW.share_quiz_id;
  RETURN NEW;
END;
$function$

