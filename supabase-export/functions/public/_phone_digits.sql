-- schema:   public
-- function: _phone_digits(p_phone text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._phone_digits(p_phone text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '') $function$

