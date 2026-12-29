-- schema:   public
-- function: find_topics(p_text text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.find_topics(p_text text)
 RETURNS TABLE(topics_id uuid)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$ SELECT s.topics_id FROM _find_subjects(p_text) s WHERE s.topics_id IS NOT NULL $function$

