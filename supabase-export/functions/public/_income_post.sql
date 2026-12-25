-- schema:   public
-- function: _income_post(p_kind text, p_envelope text, p_amount numeric, p_source text, p_pool uuid, p_user uuid, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._income_post(p_kind text, p_envelope text, p_amount numeric, p_source text DEFAULT NULL::text, p_pool uuid DEFAULT NULL::uuid, p_user uuid DEFAULT NULL::uuid, p_note text DEFAULT NULL::text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_bal numeric;
BEGIN
  IF coalesce(p_amount, 0) <= 0 THEN RETURN NULL; END IF;
  INSERT INTO income_envelope_table (envelope) VALUES (p_envelope) ON CONFLICT (envelope) DO NOTHING;
  UPDATE income_envelope_table
     SET balance = balance + CASE WHEN p_kind = 'income' THEN p_amount ELSE -p_amount END,
         received_total = received_total + CASE WHEN p_kind = 'income' THEN p_amount ELSE 0 END,
         spent_total = spent_total + CASE WHEN p_kind = 'spend' THEN p_amount ELSE 0 END,
         updated_at = now()
   WHERE envelope = p_envelope RETURNING balance INTO v_bal;
  INSERT INTO income_ledger_table (kind, envelope, amount, source, pools_id, users_id, note, balance_after)
  VALUES (p_kind, p_envelope, p_amount, p_source, p_pool, p_user, p_note, v_bal);
  RETURN v_bal;
END $function$

