-- schema:   public
-- function: _credit_seat_open_trg()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_seat_open_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public._credit_seat_open((SELECT users_id FROM payment_profile_table WHERE payment_profile_id = NEW.payment_profile_sender_id),
                                   NEW.transaction_id, abs(coalesce(NEW.transaction_sender_amount, 0)));
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING '_credit_seat_open_trg %: %', NEW.transaction_id, SQLERRM;  -- an entry is never refused over this record
  RETURN NEW;
END $function$;
