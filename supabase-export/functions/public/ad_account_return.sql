-- schema:   public
-- function: ad_account_return(p_amount numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.ad_account_return(p_amount numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid := auth.uid(); v_bal numeric; v_amt numeric; rp jsonb; sp jsonb; tx jsonb; v_tx uuid;
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  SELECT balance INTO v_bal FROM ad_account_table WHERE users_id = v_user FOR UPDATE;
  v_amt := round(coalesce(p_amount, v_bal, 0), 2);
  IF v_amt <= 0 OR v_amt > coalesce(v_bal, 0) THEN RETURN jsonb_build_object('status', 'Ads.bad_amount', 'balance', coalesce(v_bal, 0)); END IF;
  SELECT * INTO rp FROM create_or_get_academix_profile(v_user);
  SELECT * INTO sp FROM create_or_get_wallet_profile(v_user, '', '', '', '');
  IF rp IS NULL OR sp IS NULL THEN RETURN jsonb_build_object('status', 'Ads.payment_failed'); END IF;
  SELECT * INTO tx FROM handle_user_payment(v_user, (sp->>'payment_profile_id')::uuid, (rp->>'payment_profile_id')::uuid, v_amt, 'TransactionType.participation', 'en', '', '', '', '');
  IF tx->>'status' <> 'Payment.success' OR tx->'transaction_details'->>'transaction_id' IS NULL THEN RETURN jsonb_build_object('status', 'Ads.payment_failed'); END IF;
  v_tx := (tx->'transaction_details'->>'transaction_id')::uuid;
  UPDATE transaction_table SET transaction_service = 'advert' WHERE transaction_id = v_tx;
  RETURN jsonb_build_object('status', 'Ads.returned', 'amount', v_amt, 'balance', public._ad_account_post(v_user, 'return', v_amt, NULL, v_tx, 'to wallet'));
END $function$;
