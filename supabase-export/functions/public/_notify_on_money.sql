-- schema:   public
-- function: _notify_on_money()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._notify_on_money()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_user uuid; v_in boolean := NEW.transaction_type = 'TransactionType.top_up';
BEGIN
  SELECT users_id INTO v_user FROM payment_profile_table
   WHERE payment_profile_id = CASE WHEN v_in THEN NEW.payment_profile_receiver_id ELSE NEW.payment_profile_sender_id END;
  PERFORM _notify(v_user, CASE WHEN v_in THEN 'top_up' ELSE 'withdraw' END, 'money:' || NEW.transaction_id,
    jsonb_build_object('transaction_id', NEW.transaction_id, 'ok', NEW.transaction_receiver_status = 'TransactionStatus.success',
                       'amount', CASE WHEN v_in THEN NEW.transaction_receiver_amount ELSE NEW.transaction_sender_amount END));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_money %: %', NEW.transaction_id, SQLERRM; RETURN NULL;
END $function$

