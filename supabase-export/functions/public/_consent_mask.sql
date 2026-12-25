-- schema:   public
-- function: _consent_mask(p_email text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._consent_mask(p_email text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT CASE WHEN position('@' in coalesce(p_email, '')) > 1
              THEN left(p_email, 1) || repeat('*', greatest(1, least(6, position('@' in p_email) - 2))) || substr(p_email, position('@' in p_email))
              ELSE '' END
$function$

