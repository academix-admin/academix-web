-- schema:   public
-- function: _play_credit_release()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._play_credit_release()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
-- _wallet_01: an entry code's use was released (left, cancelled, failed join, pool deleted): the credit
-- goes back to where it came from, and the entry code is closed.
BEGIN
  UPDATE play_credit_hold_table SET returned_at = now() WHERE entry_code_id = OLD.redeem_code_id AND returned_at IS NULL;
  UPDATE redeem_code_table SET redeem_code_active = FALSE WHERE redeem_code_id = OLD.redeem_code_id AND redeem_code_source = 'ENTRY';
  RETURN OLD;
END;
$function$;
