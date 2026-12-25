-- schema:   public
-- function: _feed_taste(p_uid uuid, p_topic text, p_by numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_taste(p_uid uuid, p_topic text, p_by numeric)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  INSERT INTO feed_taste_table AS t (users_id, feed_topic, weight) VALUES (p_uid, p_topic, greatest(-4, least(10, p_by)))
  ON CONFLICT (users_id, feed_topic) DO UPDATE SET updated_at = now(),
    weight = greatest(-4, least(10, t.weight + CASE WHEN p_by > 0 THEN p_by * (1 - greatest(t.weight, 0) / 10) ELSE p_by END)) $function$

