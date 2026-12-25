-- schema:   public
-- function: _feed_no_reward()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_no_reward()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM feed_quiz_table WHERE share_quiz_id = NEW.share_quiz_id) THEN RAISE EXCEPTION 'feed_has_no_reward'; END IF;
  RETURN NEW;
END $function$

