-- schema:   public
-- function: guest_allowed_path(p_path text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.guest_allowed_path(p_path text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT coalesce(p_path, '') ~ '^/rpc/(share|practice)_[a-z0-9_]+$';
$function$

