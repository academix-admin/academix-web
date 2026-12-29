-- schema:   public
-- function: _practice_taste()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_taste()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE s subject_table;
BEGIN
  SELECT * INTO s FROM subject_table WHERE topics_id = NEW.topics_id LIMIT 1;
  IF s.subject IS NOT NULL THEN PERFORM _feed_taste_subject(NEW.users_id, s.subject, 2); PERFORM _feed_taste(NEW.users_id, s.feed_topic, 0.5); END IF;
  RETURN NEW;
EXCEPTION WHEN others THEN RETURN NEW;   -- a round never fails because of this
END $function$

