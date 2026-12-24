-- schema:   public
-- function: _credit_locked(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._credit_locked(p_user uuid)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'personal'
AS $function$
  -- a signed-in player reads only their own
  SELECT CASE WHEN coalesce(auth.role(), '') = 'authenticated' AND p_user IS DISTINCT FROM auth.uid() THEN 0::numeric ELSE
         GREATEST(LEAST(coalesce((SELECT locked FROM credit_lock_table WHERE users_id = p_user), 0),
                        coalesce((SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = p_user), 0)), 0) END
$function$;
