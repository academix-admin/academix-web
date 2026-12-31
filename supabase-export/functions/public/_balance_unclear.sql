-- schema:   public
-- function: _balance_unclear(p_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._balance_unclear(p_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE c balance_clear_table;
BEGIN
  UPDATE balance_clear_table SET undone_at = now() WHERE balance_clear_id = p_id AND undone_at IS NULL RETURNING * INTO c;
  IF c.users_id IS NULL THEN RAISE EXCEPTION 'nothing to give back'; END IF;
  UPDATE personal.users_balance_table SET users_balance_amount = users_balance_amount + c.had WHERE users_id = c.users_id;
  RETURN c.had;
END $function$

