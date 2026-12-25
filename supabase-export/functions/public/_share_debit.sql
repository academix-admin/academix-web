-- schema:   public
-- function: _share_debit(p_user uuid, p_amount numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_debit(p_user uuid, p_amount numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: take an amount from a player's balance now (a quiz-type payment, settled at once). Null if it did not go through.
DECLARE rp jsonb; sp jsonb; tx jsonb; tid uuid;
BEGIN
  SELECT * INTO rp FROM create_or_get_academix_profile(p_user);
  SELECT * INTO sp FROM create_or_get_wallet_profile(p_user, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO tx FROM handle_user_payment(p_user, (rp->>'payment_profile_id')::uuid, (sp->>'payment_profile_id')::uuid,
                                            p_amount, 'TransactionType.quiz', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' THEN RETURN NULL; END IF;
  tid := (tx->'transaction_details'->>'transaction_id')::uuid;
  IF tid IS NULL THEN RETURN NULL; END IF;
  UPDATE transaction_table SET transaction_receiver_status = 'TransactionStatus.success' WHERE transaction_id = tid;
  RETURN tid;
END;
$function$

