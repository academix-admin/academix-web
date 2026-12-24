-- schema:   public
-- function: _credit_unlock_ratio()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_unlock_ratio()
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT GREATEST(coalesce((SELECT config_value FROM platform_config_table WHERE config_key = 'credit_unlock_ratio')::numeric, 2), 0)
$function$;
