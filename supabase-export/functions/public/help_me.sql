-- schema:   public
-- function: help_me()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_me()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('new', (SELECT count(*) FROM tell_us_table t WHERE users_id = auth.uid() AND _tell_new(t)), 'last', tell_us_mine() -> 'items' -> 0,
    'agent', _is_help_agent(auth.uid()), 'admin', _is_examiner(auth.uid()), 'jobs', coalesce((SELECT to_jsonb(jobs) FROM staff_table WHERE users_id = auth.uid() AND active), '[]'), 'duty', coalesce((SELECT on_duty FROM help_agent_table WHERE users_id = auth.uid() AND active), false),
    'listed', EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = auth.uid() AND active), 'waiting', CASE WHEN _is_help_agent(auth.uid()) THEN (SELECT count(*) FROM tell_us_table WHERE state = 'open') END) $function$

