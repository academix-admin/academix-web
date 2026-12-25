-- schema:   public
-- function: _play_grant_rules()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._play_grant_rules()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT '{"minutes": 30, "games": 5, "coins": 5000}'::jsonb $function$

