-- schema:   public
-- function: check_phone_exist(p_phone text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.check_phone_exist(p_phone text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.users_table
     WHERE users_phone = p_phone AND users_login_type = 'UserLoginType.phone'
  );
$function$

