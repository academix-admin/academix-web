-- schema:   public
-- function: check_username_exist(p_username text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.check_username_exist(p_username text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM public.users_table
     WHERE lower(users_username) = lower(CASE WHEN left(p_username, 1) = '@' THEN p_username ELSE '@' || p_username END)
  );
$function$

