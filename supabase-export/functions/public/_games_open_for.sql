-- schema:   public
-- function: _games_open_for(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._games_open_for(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT _open_here('Features.quiz_taking', p_user, (SELECT lower(c.country_two_iso_code) FROM users_table u JOIN country_table c USING (country_id) WHERE u.users_id = p_user)) $function$

