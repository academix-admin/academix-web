-- schema:   public
-- function: ad_account_fund(p_amount numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.ad_account_fund(p_amount numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
DECLARE v_user uuid := auth.uid(); v_bal numeric; v_tx uuid; v_min numeric := coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'advert_min_fund')::numeric, 500);
BEGIN
  IF v_user IS NULL THEN RETURN jsonb_build_object('status', 'Ads.not_signed_in'); END IF;
  IF coalesce(p_amount, 0) < v_min THEN RETURN jsonb_build_object('status', 'Ads.too_small', 'min', v_min); END IF;
  SELECT users_balance_amount INTO v_bal FROM personal.users_balance_table WHERE users_id = v_user;
  IF coalesce(v_bal, 0) < p_amount THEN RETURN jsonb_build_object('status', 'Ads.short', 'balance', coalesce(v_bal, 0)); END IF;
  v_tx := public._share_debit(v_user, round(p_amount, 2));
  IF v_tx IS NULL THEN RETURN jsonb_build_object('status', 'Ads.payment_failed'); END IF;
  UPDATE transaction_table SET transaction_service = 'advert' WHERE transaction_id = v_tx;
  RETURN jsonb_build_object('status', 'Ads.funded', 'balance', public._ad_account_post(v_user, 'fund', round(p_amount, 2), NULL, v_tx, 'from wallet'));
END $function$;
