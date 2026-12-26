-- schema:   public
-- function: _in_pool(p_pools_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._in_pool(p_pools_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (SELECT 1 FROM public.pools_members_table m WHERE m.pools_id = p_pools_id AND m.users_id = auth.uid());
$function$

