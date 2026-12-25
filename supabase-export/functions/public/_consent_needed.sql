-- schema:   public
-- function: _consent_needed(p_uid uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._consent_needed(p_uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  -- _consent_01 (D15): an account under 18 (or with no readable date of birth) with no approved consent.
  SELECT p_uid IS NOT NULL
     AND EXISTS (SELECT 1 FROM users_table u WHERE u.users_id = p_uid)
     AND NOT public._share_is_adult(p_uid)
     AND NOT EXISTS (SELECT 1 FROM guardian_consent_table c WHERE c.users_id = p_uid AND c.status = 'approved')
$function$

