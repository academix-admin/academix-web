-- schema:   public
-- function: _user_level(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._user_level(p_user uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT COALESCE((get_engagement_level_info_by_points(COALESCE((
    SELECT SUM(pmt.pools_members_points)
    FROM pools_members_table pmt
    JOIN pools_table pt ON pt.pools_id = pmt.pools_id
    WHERE pmt.users_id = p_user AND pt.pools_completed_at IS NOT NULL), 0), 'en')->>'engagement_levels_id')::int, 1)
$function$

