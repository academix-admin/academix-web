-- schema:   public
-- function: _grow_result(p_play text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._grow_result(p_play text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT jsonb_build_object('told', count(*) FILTER (WHERE told), 'told_back', count(*) FILTER (WHERE told AND back), 'held', count(*) FILTER (WHERE NOT told), 'held_back', count(*) FILTER (WHERE NOT told AND back))
    FROM (SELECT t.told, _grow_active(t.users_id, r.decided_at, r.decided_at + interval '3 days') AS back FROM grow_run_table r JOIN grow_told_table t USING (run_id)
           WHERE r.play = p_play AND r.state = 'sent' AND r.decided_at BETWEEN now() - interval '30 days' AND now() - interval '3 days') x $function$

