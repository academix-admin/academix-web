-- schema:   public
-- function: _user_age(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._user_age(p_user uuid)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v text;
BEGIN
  SELECT users_dob INTO v FROM users_table WHERE users_id = p_user;
  RETURN date_part('year', age(now()::date, v::date))::int;
EXCEPTION WHEN OTHERS THEN RETURN NULL;
END $function$

