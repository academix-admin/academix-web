-- schema:   public
-- function: _credit_seat_open(p_user uuid, p_tx uuid, p_cash numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_seat_open(p_user uuid, p_tx uuid, p_cash numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
DECLARE v_bal numeric; v_lock numeric; v_own numeric; v_lk numeric;
BEGIN
  IF p_user IS NULL OR p_tx IS NULL OR coalesce(p_cash, 0) <= 0 THEN RETURN; END IF;
  SELECT coalesce(users_balance_amount, 0) INTO v_bal FROM personal.users_balance_table WHERE users_id = p_user;
  v_lock := public._credit_locked(p_user);
  v_own := LEAST(p_cash, GREATEST(coalesce(v_bal, 0) - v_lock, 0));
  v_lk := LEAST(p_cash - v_own, v_lock);
  INSERT INTO credit_seat_table (transaction_id, users_id, cash, locked_part, own_part)
  VALUES (p_tx, p_user, p_cash, v_lk, v_own) ON CONFLICT (transaction_id) DO NOTHING;
  IF NOT FOUND THEN RETURN; END IF;
  IF v_lk > 0 THEN PERFORM public._credit_lock_move(p_user, -v_lk, 'use', p_tx, NULL, 'entry paid with locked prize money'); END IF;
END $function$;
