-- schema:   public
-- function: _verify_code(p_uid uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._verify_code(p_uid uuid)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT 'academix-' || left(md5('seal:' || p_uid::text), 8) $function$

