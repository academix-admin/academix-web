-- schema:   public
-- function: _credit_seat_refund_trg()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_seat_refund_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN PERFORM public._credit_seat_refund(NEW.transaction_id); RETURN NULL; END $function$;
