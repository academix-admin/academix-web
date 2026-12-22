-- schema:   public
-- function: _is_examiner(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._is_examiner(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT p_user IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.users_table ut JOIN public.roles_table rt ON rt.roles_id = ut.roles_id
    WHERE ut.users_id = p_user AND rt.roles_checker = 'Roles.administrator')
$function$

