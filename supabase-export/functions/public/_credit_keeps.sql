-- schema:   public
-- function: _credit_keeps()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_keeps()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.redeem_code_expires > now() AND NOT _games_open_for(NEW.users_id) THEN
    NEW.redeem_code_kept := NEW.redeem_code_expires - now(); NEW.redeem_code_expires := NULL;
  END IF;
  RETURN NEW;
END $function$

