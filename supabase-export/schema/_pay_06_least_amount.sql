-- _pay_06_least_amount (security pass, 28 Dec 2026): the least a currency can add or withdraw is shown on the pages but the server refused only
-- zero and below, so a request sent past the page could add or withdraw 1. The rule now stands where a payment is written.
-- Rollback: _pay_06_least_amount.rollback.sql.
BEGIN;
SET LOCAL lock_timeout = '4s';
CREATE OR REPLACE FUNCTION public._least_amount_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $f$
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
END $f$;
REVOKE ALL ON FUNCTION public._least_amount_guard() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS least_amount ON public.transaction_table;
CREATE TRIGGER least_amount BEFORE INSERT ON public.transaction_table FOR EACH ROW
  WHEN (NEW.transaction_type IN ('TransactionType.top_up', 'TransactionType.buy_in', 'TransactionType.withdraw')) EXECUTE FUNCTION public._least_amount_guard();
COMMIT;
