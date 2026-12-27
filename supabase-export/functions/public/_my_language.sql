-- schema:   public
-- function: _my_language(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._my_language(p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT lower(l.language_code) FROM public.users_table u JOIN public.language_table l ON l.language_id = u.language_id WHERE u.users_id = p_user;
$function$

