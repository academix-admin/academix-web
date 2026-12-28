-- schema:   public
-- function: picture_desk_public()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.picture_desk_public()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH newest AS (SELECT DISTINCT ON (kind, key) kind, key, picture, beat FROM picture_desk_table ORDER BY kind, key, choice_id DESC)
  SELECT jsonb_build_object(
    'places', coalesce((SELECT jsonb_object_agg(key, picture) FROM newest WHERE kind = 'place' AND picture IS NOT NULL), '{}'),
    'words', coalesce((SELECT jsonb_agg(jsonb_build_object('w', key, 'p', picture, 'b', beat) ORDER BY key) FROM newest WHERE kind = 'word' AND (picture IS NOT NULL OR beat IS NOT NULL)), '[]')) $function$

