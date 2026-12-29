-- schema:   public
-- function: _signed_by(p_how text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._signed_by(p_how text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  SELECT coalesce(auth.jwt() -> 'amr' @> jsonb_build_array(jsonb_build_object('method', p_how)), false) $function$

