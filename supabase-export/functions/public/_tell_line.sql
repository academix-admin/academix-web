-- schema:   public
-- function: _tell_line(l tell_us_line_table, p_team boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._tell_line(l tell_us_line_table, p_team boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('id', l.line_id, 'team', l.team, 'body', l.body, 'picture', l.picture, 'at', l.created_at, 'name', CASE WHEN l.team THEN _help_name(l.written_by) END)
      || CASE WHEN l.team THEN jsonb_build_object('image', (SELECT users_image FROM users_table WHERE users_id = l.written_by)) ELSE '{}' END
      || CASE WHEN p_team THEN jsonb_build_object('note', l.note) ELSE '{}' END $function$

