-- schema:   public
-- function: _first_game_on()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._first_game_on()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT coalesce((SELECT lower(config_value) = 'on' FROM platform_config_table WHERE config_key = 'first_game'), false) $function$

