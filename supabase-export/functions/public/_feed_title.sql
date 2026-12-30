-- schema:   public
-- function: _feed_title(p_subject text, p_part text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_title(p_subject text, p_part text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN p_part = p_subject THEN p_subject
              WHEN char_length(p_subject || ': ' || p_part) <= 72 THEN p_subject || ': ' || p_part
              WHEN char_length(p_part) <= 72 THEN upper(left(p_part, 1)) || substr(p_part, 2)
              ELSE regexp_replace(left(p_part, 72), '\s+\S*$', '') END $function$

