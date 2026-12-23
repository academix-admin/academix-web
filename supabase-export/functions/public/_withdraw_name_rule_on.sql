-- schema:   public
-- function: _withdraw_name_rule_on()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._withdraw_name_rule_on()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT coalesce((SELECT lower(trim(config_value)) <> 'off' FROM public.platform_config_table WHERE config_key = 'withdraw_name_match'), true)
$function$;
