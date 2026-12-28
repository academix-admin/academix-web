-- schema:   public
-- function: _help_call(p_tell uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._help_call(p_tell uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v uuid; v_once text := 'desk:' || to_char(now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24');
BEGIN
  PERFORM _help_nudge('tell:' || p_tell); PERFORM _help_nudge((SELECT topic FROM help_key_table));
  FOR v IN SELECT users_id FROM help_agent_table WHERE active AND (on_duty OR NOT EXISTS (SELECT 1 FROM help_agent_table WHERE active AND on_duty)) LOOP PERFORM _notify(v, 'desk_waiting', v_once, '{}'); END LOOP;
  IF NOT EXISTS (SELECT 1 FROM help_agent_table WHERE active) THEN
    FOR v IN SELECT users_id FROM users_table u JOIN roles_table r USING (roles_id) WHERE r.roles_checker = 'Roles.administrator' LIMIT 20 LOOP PERFORM _notify(v, 'desk_waiting', v_once, '{}'); END LOOP;
  END IF;
END $function$

