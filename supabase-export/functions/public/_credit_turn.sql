-- schema:   public
-- function: _credit_turn()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_turn()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE kept int; going int;
BEGIN
  UPDATE redeem_code_table SET redeem_code_kept = redeem_code_expires - now(), redeem_code_expires = NULL
   WHERE redeem_code_active AND redeem_code_expires > now() AND NOT _games_open_for(users_id);
  GET DIAGNOSTICS kept = ROW_COUNT;
  UPDATE redeem_code_table SET redeem_code_expires = now() + redeem_code_kept, redeem_code_kept = NULL
   WHERE redeem_code_kept IS NOT NULL AND _games_open_for(users_id);
  GET DIAGNOSTICS going = ROW_COUNT;
  RETURN jsonb_build_object('kept', kept, 'going', going);
END $function$

