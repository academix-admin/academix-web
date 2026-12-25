-- schema:   public
-- function: _notify_on_credit()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._notify_on_credit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM _notify(NEW.users_id, 'play_credit', 'credit:' || NEW.redeem_code_id,
    jsonb_build_object('amount', NEW.redeem_code_amount, 'source', NEW.redeem_code_source, 'expires', NEW.redeem_code_expires));
  RETURN NULL;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_notify_on_credit: %', SQLERRM; RETURN NULL;
END $function$

