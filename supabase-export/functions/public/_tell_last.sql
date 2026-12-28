-- schema:   public
-- function: _tell_last(p_tell uuid, p_team boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._tell_last(p_tell uuid, p_team boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT _tell_line(l, p_team) FROM tell_us_line_table l WHERE tell_id = p_tell AND (p_team OR NOT note) ORDER BY line_id DESC LIMIT 1 $function$

