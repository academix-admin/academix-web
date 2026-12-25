-- schema:   public
-- function: _label_cfg(k text, d numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._label_cfg(k text, d numeric)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT coalesce((SELECT config_value FROM platform_config_table WHERE config_key = k)::numeric, d)
$function$

