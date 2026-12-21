-- schema:   public
-- function: check_email_exist(p_email text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.check_email_exist(p_email text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.users_table
     WHERE users_email = p_email AND users_login_type = 'UserLoginType.email'
  );
$function$

