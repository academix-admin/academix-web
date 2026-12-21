-- schema:   public
-- function: has_login_pin()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.has_login_pin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM personal.users_login_pin_table
     WHERE users_id = (SELECT auth.uid()) AND pin_hash IS NOT NULL
  );
$function$

