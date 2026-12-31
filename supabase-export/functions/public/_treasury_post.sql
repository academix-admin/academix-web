-- schema:   public
-- function: _treasury_post(p_kind text, p_amount numeric, p_source text, p_code uuid, p_pool uuid, p_user uuid, p_note text, p_pot text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._treasury_post(p_kind text, p_amount numeric, p_source text DEFAULT NULL::text, p_code uuid DEFAULT NULL::uuid, p_pool uuid DEFAULT NULL::uuid, p_user uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text, p_pot text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE t credit_treasury_table;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN RETURN; END IF;
  INSERT INTO credit_treasury_table (currency) VALUES ('ADC') ON CONFLICT (currency) DO NOTHING;
  SELECT * INTO t FROM credit_treasury_table WHERE currency = 'ADC' FOR UPDATE;
  CASE p_kind
    WHEN 'fund'   THEN t.available := t.available + p_amount;
    WHEN 'mint'   THEN t.available := t.available - p_amount; t.outstanding := t.outstanding + p_amount;
    WHEN 'spend'  THEN t.outstanding := t.outstanding - p_amount;
    WHEN 'return' THEN t.outstanding := t.outstanding + p_amount;  -- _quiz_09: a spend undone, the credit is owed again
    WHEN 'expire' THEN t.outstanding := t.outstanding - p_amount; t.available := t.available + p_amount;
    WHEN 'void'   THEN t.outstanding := t.outstanding - p_amount;
  END CASE;
  UPDATE credit_treasury_table SET available = t.available, outstanding = GREATEST(t.outstanding, 0), updated_at = now() WHERE currency = 'ADC';
  IF p_pot IS NOT NULL AND p_kind IN ('fund', 'mint', 'expire') THEN
    INSERT INTO credit_pot_table (pot) VALUES (p_pot) ON CONFLICT (pot) DO NOTHING;
    UPDATE credit_pot_table
       SET balance = balance + CASE WHEN p_kind = 'mint' THEN -p_amount ELSE p_amount END,
           funded_total = funded_total + CASE WHEN p_kind = 'fund' THEN p_amount ELSE 0 END,
           given_total = given_total + CASE WHEN p_kind = 'mint' THEN p_amount WHEN p_kind = 'expire' THEN -p_amount ELSE 0 END,
           updated_at = now()
     WHERE pot = p_pot;
  END IF;
  INSERT INTO credit_treasury_ledger_table (kind, source, amount, redeem_code_id, pools_id, users_id, note, available_after, outstanding_after, pot)
  VALUES (p_kind, p_source, p_amount, p_code, p_pool, p_user, p_note, t.available, GREATEST(t.outstanding, 0), p_pot);
END $function$

