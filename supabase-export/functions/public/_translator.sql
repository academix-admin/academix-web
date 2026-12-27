-- schema:   public
-- function: _translator()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translator()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT u.users_id FROM public.users_table u JOIN public.roles_table r ON r.roles_id = u.roles_id
   WHERE u.users_id = auth.uid() AND r.roles_checker = 'Roles.translator' AND public.fetch_user_activation_status(u.users_id);
$function$

