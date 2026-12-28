-- schema:   public
-- function: _sign_in_account(p_login_type text, p_login_check text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._sign_in_account(p_login_type text, p_login_check text)
 RETURNS TABLE(id uuid, kind text, contact text, hash text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT u.users_id, u.users_login_type, CASE u.users_login_type WHEN 'UserLoginType.email' THEN u.users_email WHEN 'UserLoginType.phone' THEN u.users_phone END, a.encrypted_password::text
    FROM users_table u JOIN auth.users a ON a.id = u.users_id
   WHERE (p_login_type = 'UserLoginType.email' AND u.users_email = p_login_check)
      OR (p_login_type = 'UserLoginType.phone' AND u.users_phone = p_login_check)
      OR (p_login_type = 'UserLoginType.username' AND u.users_username = p_login_check)
   LIMIT 1 $function$

