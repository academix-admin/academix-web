-- schema:   public
-- function: session_idle_window()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.session_idle_window()
 RETURNS interval
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$ select interval '15 minutes' $function$

