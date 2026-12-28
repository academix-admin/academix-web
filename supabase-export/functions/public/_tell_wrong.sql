-- schema:   public
-- function: _tell_wrong(p_body text, p_picture text, p_me uuid, p_min integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._tell_wrong(p_body text, p_picture text, p_me uuid, p_min integer DEFAULT 1)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN char_length(p_body) > 2000 THEN 'Tell.long'
    WHEN p_picture IS NOT NULL AND (p_me IS NULL OR split_part(p_picture, '/', 1) <> p_me::text OR NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = 'help' AND name = p_picture)
      OR EXISTS (SELECT 1 FROM tell_us_line_table WHERE picture = p_picture)) THEN 'Tell.picture'
    WHEN char_length(p_body) < p_min AND p_picture IS NULL THEN 'Tell.short' END $function$

