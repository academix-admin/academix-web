-- schema:   public
-- function: _translation_checker()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translation_checker()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT u.users_id FROM public.users_table u JOIN public.roles_table r ON r.roles_id = u.roles_id
   WHERE u.users_id = auth.uid() AND r.roles_checker IN ('Roles.reviewer', 'Roles.academix_reviewer') AND public.fetch_user_activation_status(u.users_id);
$function$

