-- schema:   public
-- function: _feed_taste_quiz(p_uid uuid, f feed_quiz_table, p_by numeric)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_taste_quiz(p_uid uuid, f feed_quiz_table, p_by numeric)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN PERFORM _feed_taste(p_uid, f.feed_topic, p_by); PERFORM _feed_taste_subject(p_uid, f.subject, p_by); END $function$

