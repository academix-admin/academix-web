-- schema:   public
-- function: _hunt_hash(p_code text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._hunt_hash(p_code text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT md5('academix-hunt:' || upper(regexp_replace(coalesce(p_code, ''), '\s', '', 'g')))
$function$;
