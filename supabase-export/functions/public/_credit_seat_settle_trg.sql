-- schema:   public
-- function: _credit_seat_settle_trg()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_seat_settle_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public._credit_seat_settle(NEW.users_id, NEW.transaction_id, NEW.pools_id, NEW.pools_members_paid_amount, public._credit_pot_share(NEW.pools_id));
  RETURN NULL;
END $function$;
