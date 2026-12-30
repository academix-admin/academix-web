-- schema:   public
-- function: _phone_code_on()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._phone_code_on()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.platform_config_table WHERE config_key = 'phone_code_on' AND config_value = 'true') $function$

