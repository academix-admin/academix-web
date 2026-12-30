-- schema:   public
-- function: _feed_seconds(p_style text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_seconds(p_style text)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT CASE p_style WHEN 'climb' THEN 25 WHEN 'fire' THEN 10 ELSE 20 END $function$

