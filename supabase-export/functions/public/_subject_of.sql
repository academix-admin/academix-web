-- schema:   public
-- function: _subject_of(p_title text, p_topic text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._subject_of(p_title text, p_topic text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'extensions'
AS $function$
  SELECT coalesce(
    (SELECT s.subject FROM subject_table s WHERE ' ' || _feed_plain(p_title) || ' ' LIKE '% ' || _feed_plain(s.subject) || ' %' ORDER BY length(s.subject) DESC LIMIT 1),
    (SELECT s.subject FROM subject_table s CROSS JOIN LATERAL (SELECT max(word_similarity(w, s.names || ' ' || s.words)) AS near, max(length(w)) FILTER (WHERE ' ' || s.names || ' ' || s.words || ' ' LIKE '% ' || w || ' %') AS whole
         FROM unnest(string_to_array(_feed_plain(p_title), ' ')) w WHERE length(w) >= 5) x WHERE s.feed_topic = p_topic AND x.near = 1 AND x.whole IS NOT NULL ORDER BY x.whole DESC, s.subject LIMIT 1)) $function$

