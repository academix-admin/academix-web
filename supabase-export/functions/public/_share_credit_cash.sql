-- schema:   public
-- function: _share_credit_cash(p_user uuid, p_amount numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_credit_cash(p_user uuid, p_amount numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _hosts_02: pay an amount to a player's balance (a participation payment, as a released prize).
DECLARE rp jsonb; sp jsonb; tx jsonb;
BEGIN
  SELECT * INTO rp FROM create_or_get_academix_profile(p_user);
  SELECT * INTO sp FROM create_or_get_wallet_profile(p_user, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN NULL; END IF;
  SELECT * INTO tx FROM handle_user_payment(p_user, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid,
                                            p_amount, 'TransactionType.participation', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' THEN RETURN NULL; END IF;
  RETURN (tx->'transaction_details'->>'transaction_id')::uuid;
END;
$function$;
