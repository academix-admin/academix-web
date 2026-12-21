-- schema:   public
-- function: session_is_live(p_session_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.session_is_live(p_session_id uuid)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'auth', 'public'
AS $function$
  SELECT EXISTS(SELECT 1 FROM auth.sessions WHERE id = p_session_id);
$function$

