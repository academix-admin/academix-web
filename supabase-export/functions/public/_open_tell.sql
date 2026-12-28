-- schema:   public
-- function: _open_tell()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._open_tell()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE n int;
BEGIN
  WITH who AS (SELECT w.users_id FROM open_wait_table w JOIN users_table u USING (users_id) LEFT JOIN country_table c USING (country_id)
                WHERE w.told_at IS NULL AND _open_here('Features.quiz_taking', w.users_id, lower(c.country_two_iso_code)) FOR UPDATE OF w),
       sent AS (INSERT INTO notification_table (users_id, kind, once_key, facts) SELECT users_id, 'games_open', 'games_open:' || current_date, '{}' FROM who ON CONFLICT (users_id, once_key) DO NOTHING)
  UPDATE open_wait_table w SET told_at = now() FROM who WHERE who.users_id = w.users_id;
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END $function$

