-- schema:   public
-- function: _tell_new(v tell_us_table)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._tell_new(v tell_us_table)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT EXISTS (SELECT 1 FROM tell_us_line_table l WHERE l.tell_id = v.tell_id AND l.team AND NOT l.note AND l.created_at > v.seen_at) $function$

