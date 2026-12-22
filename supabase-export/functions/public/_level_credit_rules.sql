-- schema:   public
-- function: _level_credit_rules()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._level_credit_rules()
 RETURNS jsonb
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$ SELECT '{"per_level": 50, "days": 7}'::jsonb $function$

