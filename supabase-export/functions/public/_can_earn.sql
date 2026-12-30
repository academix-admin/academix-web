-- schema:   public
-- function: _can_earn(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._can_earn(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT EXISTS (SELECT 1 FROM users_table WHERE users_id = p_user AND coalesce(trim(users_phone), '') <> '')
     AND (NOT _phone_code_on() OR _phone_proved(p_user)) $function$

