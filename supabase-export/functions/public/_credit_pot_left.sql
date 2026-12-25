-- schema:   public
-- function: _credit_pot_left(p_pot text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_pot_left(p_pot text)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT coalesce((SELECT balance FROM credit_pot_table WHERE pot = p_pot), 0)
$function$

