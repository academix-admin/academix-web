-- schema:   public
-- function: _translate_cfg(p_key text, p_default integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translate_cfg(p_key text, p_default integer)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT coalesce((SELECT config_value::int FROM public.platform_config_table WHERE config_key = p_key AND config_value ~ '^[0-9]{1,6}$'), p_default);
$function$

