-- schema:   public
-- function: _practice_locale(p_topic uuid, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_locale(p_topic uuid, p_locale text)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN coalesce(p_locale, 'en') = 'en' OR (SELECT count(*) FROM (SELECT 1 FROM questions_table q WHERE q.topics_id = p_topic AND q.questions_bank = 'practice' AND q.questions_visible
      AND q.questions_pulled_at IS NULL AND q.questions_identity ? p_locale AND q.language_control ? p_locale LIMIT 3) x) = 3 THEN coalesce(p_locale, 'en') ELSE 'en' END $function$

