-- schema:   public
-- function: _feed_topic_of(p_subject text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_topic_of(p_subject text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
  SELECT CASE
    WHEN p_subject IN ('Nigerian Football', 'World Football') THEN 'football'
    WHEN p_subject IN ('Nigerian Music', 'Music Around the World') THEN 'music'
    WHEN p_subject = 'Nigerian Food' THEN 'food'
    WHEN p_subject IN ('Economics', 'Commerce', 'Financial Accounting', 'Marketing', 'Business and Money Basics', 'The Nigerian Economy and the Naira') THEN 'money'
    WHEN p_subject IN ('English Language', 'Literature in English', 'Nigerian Literature and Writers') THEN 'words'
    WHEN p_subject IN ('Physics', 'Chemistry', 'Biology', 'Basic Science', 'Science and Nature', 'Space and Astronomy', 'The Human Body and Health') THEN 'science'
    WHEN p_subject = 'Health Education' THEN 'skills'
    WHEN p_subject IN ('Mathematics', 'Further Mathematics') THEN 'maths'
    WHEN p_subject IN ('Computer Studies', 'Technology and Computing', 'Inventions and Inventors') THEN 'tech'
    WHEN p_subject IN ('Agricultural Science', 'Animals and Wildlife') THEN 'nature'
    WHEN p_subject IN ('History', 'Government', 'Civic Education', 'Social Studies', 'Nollywood', 'Notable Nigerians') OR p_subject LIKE 'Nigerian %' THEN 'nigeria'
    ELSE 'world' END $function$

