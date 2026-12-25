-- schema:   public
-- function: push_devices_gone(p_addresses text[])
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.push_devices_gone(p_addresses text[])
 RETURNS integer
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH d AS (DELETE FROM push_device_table WHERE address = ANY (p_addresses) RETURNING 1) SELECT count(*)::int FROM d
$function$

