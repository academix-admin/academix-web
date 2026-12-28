-- schema:   public
-- function: _least_amount_guard()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._least_amount_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_in boolean := NEW.transaction_type <> 'TransactionType.withdraw'; v_least numeric; v_amount numeric;
BEGIN
  SELECT CASE WHEN v_in THEN w.payment_wallet_buy_min ELSE w.payment_wallet_sell_min END INTO v_least
    FROM public.payment_profile_table f JOIN public.payment_method_table m USING (payment_method_id) JOIN public.payment_wallet_table w USING (payment_wallet_id)
   WHERE f.payment_profile_id = CASE WHEN v_in THEN NEW.payment_profile_sender_id ELSE NEW.payment_profile_receiver_id END;
  v_amount := CASE WHEN v_in THEN NEW.transaction_sender_amount ELSE NEW.transaction_receiver_amount END;
  IF v_amount < v_least THEN
    RAISE EXCEPTION 'amount_too_small:%', v_least USING errcode = 'P0001';
  END IF;
  RETURN NEW;
END $function$

