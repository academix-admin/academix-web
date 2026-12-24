-- schema:   public
-- function: _ad_account_post(p_user uuid, p_kind text, p_amount numeric, p_campaign uuid, p_tx uuid, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._ad_account_post(p_user uuid, p_kind text, p_amount numeric, p_campaign uuid DEFAULT NULL::uuid, p_tx uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_bal numeric;
BEGIN
  INSERT INTO ad_account_table (users_id) VALUES (p_user) ON CONFLICT (users_id) DO NOTHING;
  UPDATE ad_account_table
     SET balance = balance + CASE WHEN p_kind = 'fund' THEN p_amount ELSE -p_amount END,
         funded_total = funded_total + CASE WHEN p_kind = 'fund' THEN p_amount ELSE 0 END,
         spent_total = spent_total + CASE WHEN p_kind = 'spend' THEN p_amount ELSE 0 END,
         returned_total = returned_total + CASE WHEN p_kind = 'return' THEN p_amount ELSE 0 END,
         updated_at = now()
   WHERE users_id = p_user RETURNING balance INTO v_bal;
  INSERT INTO ad_account_ledger_table (users_id, kind, amount, campaign_id, transaction_id, note, balance_after)
  VALUES (p_user, p_kind, p_amount, p_campaign, p_tx, p_note, v_bal);
  RETURN v_bal;
END $function$;
