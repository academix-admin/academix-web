-- schema:   public
-- function: _share_is_adult(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._share_is_adult(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- _hosts_02 (D8: cash is 18+): true only when the date of birth reads and says 18 or over.
  SELECT COALESCE((SELECT CASE WHEN u.users_dob ~ '^\d{4}-\d{2}-\d{2}'
                               THEN substr(u.users_dob, 1, 10)::date <= (current_date - interval '18 years')::date END
                   FROM users_table u WHERE u.users_id = p_user), false)
$function$;
