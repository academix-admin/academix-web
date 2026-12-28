-- schema:   public
-- function: _help_name(p_user uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._help_name(p_user uuid)
 RETURNS text
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  SELECT coalesce((SELECT shown_name FROM help_agent_table WHERE users_id = p_user), (SELECT split_part(btrim(users_names), ' ', 1) FROM users_table WHERE users_id = p_user), 'Academix') $function$

