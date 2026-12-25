-- schema:   public
-- function: feed_set_official(p_username text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_set_official(p_username text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v uuid := (SELECT users_id FROM users_table WHERE users_username = p_username);
BEGIN
  IF v IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_such_person'); END IF;
  INSERT INTO feed_setting_table (official) VALUES (v) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
  RETURN jsonb_build_object('status', 'Feed.ok');
END $function$

