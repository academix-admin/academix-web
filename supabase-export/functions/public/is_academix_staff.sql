-- schema:   public
-- function: is_academix_staff(p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.is_academix_staff(p_user_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT EXISTS (SELECT 1 FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id
                 WHERE ut.users_id = p_user_id AND rt.roles_checker IN ('Roles.manager', 'Roles.administrator'))
$function$;
