-- schema:   public
-- function: _feed_free_scene(p_maker uuid, p_scene text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._feed_free_scene(p_maker uuid, p_scene text)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  WITH d AS (SELECT '0123456789abcdefghijklmnopqrstuvwxyz'::text AS digits, split_part(p_scene, '-', 1) AS part, split_part(p_scene, '-', 2) AS way),
  n AS (SELECT part, digits, (strpos(digits, left(way, 1)) - 1) * 36 + strpos(digits, right(way, 1)) - 1 AS first FROM d WHERE way <> ''),
  tries AS (SELECT i, part || '-' || substr(digits, w / 36 + 1, 1) || substr(digits, w % 36 + 1, 1) AS code FROM n, generate_series(0, 63) i, LATERAL (SELECT (first + i) % 64 AS w) x)
  SELECT coalesce((SELECT code FROM tries t WHERE NOT EXISTS (SELECT 1 FROM feed_quiz_table f WHERE f.scene = t.code AND (f.maker = p_maker OR f.published_at > now() - interval '30 days')) ORDER BY i LIMIT 1), p_scene) $function$

