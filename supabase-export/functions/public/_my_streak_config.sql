-- schema:   public
-- function: _my_streak_config()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._my_streak_config()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT jsonb_build_object('duration', NULLIF(rt.roles_streak_duration, 0), 'amount', rt.roles_streak_amount)
  FROM users_table ut JOIN roles_table rt ON rt.roles_id = ut.roles_id
  WHERE ut.users_id = auth.uid()
$function$

