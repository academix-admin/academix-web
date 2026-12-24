-- schema:   public
-- function: _credit_lock_move(p_user uuid, p_delta numeric, p_kind text, p_tx uuid, p_pool uuid, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_lock_move(p_user uuid, p_delta numeric, p_kind text, p_tx uuid DEFAULT NULL::uuid, p_pool uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
DECLARE v_old numeric; v_new numeric; v_bal numeric;
BEGIN
  IF p_user IS NULL OR coalesce(p_delta, 0) = 0 THEN RETURN NULL; END IF;
  INSERT INTO credit_lock_table (users_id) VALUES (p_user) ON CONFLICT (users_id) DO NOTHING;
  SELECT locked INTO v_old FROM credit_lock_table WHERE users_id = p_user FOR UPDATE;
  SELECT coalesce(users_balance_amount, 0) INTO v_bal FROM personal.users_balance_table WHERE users_id = p_user;
  v_new := GREATEST(LEAST(v_old + p_delta, coalesce(v_bal, 0)), 0);
  IF v_new = v_old THEN RETURN v_new; END IF;
  UPDATE credit_lock_table SET locked = v_new, updated_at = now() WHERE users_id = p_user;
  INSERT INTO credit_lock_ledger_table (users_id, kind, amount, locked_after, transaction_id, pools_id, note)
  VALUES (p_user, p_kind, abs(v_new - v_old), v_new, p_tx, p_pool, p_note);
  RETURN v_new;
END $function$;
