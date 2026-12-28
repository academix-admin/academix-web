-- schema:   public
-- function: pin_try_right(p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.pin_try_right(p_user_id uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
  UPDATE personal.users_login_pin_table SET failed_attempts = 0, locked_until = NULL WHERE users_id = p_user_id $function$

