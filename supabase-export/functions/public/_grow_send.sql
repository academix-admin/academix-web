-- schema:   public
-- function: _grow_send(p_run uuid, p_by uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._grow_send(p_run uuid, p_by uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE r grow_run_table;
BEGIN
  UPDATE grow_run_table SET state = 'sent', decided_by = p_by, by_itself = p_by IS NULL, decided_at = now() WHERE run_id = p_run AND state = 'waiting' RETURNING * INTO r;
  IF NOT FOUND THEN RETURN false; END IF;
  INSERT INTO notification_table (users_id, kind, once_key, facts) SELECT t.users_id, 'grow', 'grow:' || r.run_id, t.facts || jsonb_build_object('play', r.play) FROM grow_told_table t WHERE t.run_id = r.run_id AND t.told
  ON CONFLICT (users_id, once_key) DO NOTHING;
  RETURN true;
END $function$

