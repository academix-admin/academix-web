-- schema:   public
-- function: _gift_close(p_gift uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._gift_close(p_gift uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE g gift_code_table; v_left numeric; rp jsonb; sp jsonb; tx jsonb; v_tx uuid;
BEGIN
  SELECT * INTO g FROM gift_code_table WHERE gift_id = p_gift FOR UPDATE;
  IF NOT FOUND OR g.status = 'ended' THEN RETURN 0; END IF;
  v_left := round((g.max_claims - g.claims) * g.unit, 2);
  IF v_left > 0 THEN
    SELECT * INTO rp FROM create_or_get_academix_profile(g.sponsor_id);
    SELECT * INTO sp FROM create_or_get_wallet_profile(g.sponsor_id, '', '', '', '');
    SELECT * INTO tx FROM handle_user_payment(g.sponsor_id, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid, v_left, 'TransactionType.participation', 'en', '', '', '', '');
    IF tx->>'status' <> 'Payment.success' OR tx->'transaction_details'->>'transaction_id' IS NULL THEN RAISE EXCEPTION 'gift return failed for %', p_gift; END IF;
    v_tx := (tx->'transaction_details'->>'transaction_id')::uuid;
    UPDATE transaction_table SET transaction_service = 'gift' WHERE transaction_id = v_tx;
  END IF;
  UPDATE gift_code_table SET status = 'ended', ended_at = now(), returned = v_left, return_tx = v_tx WHERE gift_id = p_gift;
  RETURN v_left;
END $function$;
