-- schema:   public
-- function: is_guest()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.is_guest()
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
$function$

