-- schema:   public
-- function: _integrity_pay(p_hold uuid, p_by uuid, p_auto boolean, p_note text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._integrity_pay(p_hold uuid, p_by uuid, p_auto boolean, p_note text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE h prize_hold_table; rp jsonb; sp jsonb; tx jsonb; tid uuid;
BEGIN
  SELECT * INTO h FROM prize_hold_table WHERE prize_hold_id = p_hold FOR UPDATE;
  IF NOT FOUND OR h.hold_status <> 'held' THEN RETURN false; END IF;
  SELECT * INTO rp FROM create_or_get_academix_profile(h.users_id);
  SELECT * INTO sp FROM create_or_get_wallet_profile(h.users_id, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN false; END IF;
  SELECT * INTO tx FROM handle_user_payment(h.users_id, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid,
                                            h.amount, 'TransactionType.participation', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' OR tx->'transaction_details'->>'transaction_id' IS NULL THEN RETURN false; END IF;
  tid := (tx->'transaction_details'->>'transaction_id')::uuid;
  UPDATE transaction_table SET pools_id = h.pools_id WHERE transaction_id = tid;
  UPDATE pools_members_table SET pools_members_paid_amount = h.amount WHERE pools_id = h.pools_id AND users_id = h.users_id;
  UPDATE pools_table
  SET pools_members_paid = COALESCE(pools_members_paid, 0) + h.amount,
      pools_platform_kept = CASE WHEN pools_platform_kept IS NULL THEN NULL ELSE pools_platform_kept - h.amount END
  WHERE pools_id = h.pools_id;
  UPDATE prize_hold_table
  SET hold_status = 'released', decided_by = p_by, decided_note = p_note, auto_released = p_auto, decided_at = now(), transaction_id = tid
  WHERE prize_hold_id = p_hold;
  RETURN true;
END;
$function$

