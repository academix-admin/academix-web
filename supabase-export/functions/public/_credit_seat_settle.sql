-- schema:   public
-- function: _credit_seat_settle(p_user uuid, p_tx uuid, p_pool uuid, p_paid numeric, p_share numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_seat_settle(p_user uuid, p_tx uuid, p_pool uuid, p_paid numeric, p_share numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_own numeric := 0; v_add numeric; v_release numeric;
BEGIN
  IF p_tx IS NOT NULL THEN
    UPDATE credit_seat_table SET settled_at = now(), pools_id = p_pool
     WHERE transaction_id = p_tx AND settled_at IS NULL AND refunded_at IS NULL RETURNING own_part INTO v_own;
    v_own := coalesce(v_own, 0);
  END IF;
  v_add := round(GREATEST(coalesce(p_paid, 0), 0) * LEAST(GREATEST(coalesce(p_share, 0), 0), 1), 2);
  v_release := round(v_own * public._credit_unlock_ratio(), 2);
  IF v_add > 0 THEN PERFORM public._credit_lock_move(p_user, v_add, 'lock', p_tx, p_pool, 'prize won with play credit'); END IF;
  IF v_release > 0 THEN PERFORM public._credit_lock_move(p_user, -v_release, 'release', p_tx, p_pool, 'unlocked by your own play'); END IF;
END $function$;
