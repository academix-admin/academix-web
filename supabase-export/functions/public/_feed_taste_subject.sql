-- schema:   public
-- function: _feed_taste_subject(p_uid uuid, p_subject text, p_by numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_taste_subject(p_uid uuid, p_subject text, p_by numeric)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  INSERT INTO feed_subject_taste_table AS t (users_id, subject, weight) SELECT p_uid, p_subject, greatest(-4, least(10, p_by)) WHERE p_subject IS NOT NULL
  ON CONFLICT (users_id, subject) DO UPDATE SET updated_at = now(),
    weight = greatest(-4, least(10, t.weight + CASE WHEN p_by > 0 THEN p_by * (1 - greatest(t.weight, 0) / 10) ELSE p_by END)) $function$

