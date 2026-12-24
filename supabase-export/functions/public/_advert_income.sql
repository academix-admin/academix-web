-- schema:   public
-- function: _advert_income(p_amount numeric, p_campaign uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._advert_income(p_amount numeric, p_campaign uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_adc uuid := public.get_adc_wallet_id();
BEGIN
  IF coalesce(p_amount, 0) <= 0 THEN RETURN; END IF;
  PERFORM public._treasury_fill(p_amount, 'advert cut', NULL, p_campaign::text);
  IF v_adc IS NOT NULL THEN
    INSERT INTO wallet_ledger_table (payment_wallet_id, transaction_id, transaction_type, gross_amount, principal_amount, flutterwave_fee_amount,
                                     our_profit_amount, adc_amount, exchange_rate, currency, method_checker, pools_id, redeem_code_id)
    VALUES (v_adc, NULL, 'profit', p_amount, 0, 0, p_amount, p_amount, 1, 'ADC', 'advert', NULL, NULL);
  END IF;
END $function$;
