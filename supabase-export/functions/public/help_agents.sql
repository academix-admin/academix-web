-- schema:   public
-- function: help_agents()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_agents()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE WHEN NOT _is_help_agent(auth.uid()) THEN '{"status": "Tell.not_allowed"}'::jsonb ELSE jsonb_build_object('status', 'Tell.ok', 'admin', _is_examiner(auth.uid()), 'items', (SELECT coalesce(jsonb_agg(
    jsonb_build_object('id', a.users_id, 'name', a.shown_name, 'username', u.users_username, 'image', u.users_image, 'on', a.on_duty AND a.seen_at > now() - interval '15 minutes', 'me', a.users_id = auth.uid())
    || CASE WHEN _is_examiner(auth.uid()) THEN (SELECT jsonb_build_object('settled', count(*) FILTER (WHERE state = 'done'), 'holds', count(*) FILTER (WHERE state <> 'done'), 'stars', round(avg(stars), 1)) FROM tell_us_table t WHERE t.taken_by = a.users_id AND t.last_at > now() - interval '30 days') ELSE '{}' END ORDER BY a.shown_name), '[]')
    FROM help_agent_table a JOIN users_table u USING (users_id) WHERE a.active)) END $function$

