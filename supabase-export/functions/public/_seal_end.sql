-- schema:   public
-- function: _seal_end(p_uid uuid, p_why text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._seal_end(p_uid uuid, p_why text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  UPDATE verified_table SET ended_at = now(), ended_why = p_why WHERE users_id = p_uid AND ended_at IS NULL;
  IF NOT FOUND THEN RETURN false; END IF;
  PERFORM _notify(p_uid, 'seal_off', 'seal_off:' || extract(epoch FROM clock_timestamp())::bigint, jsonb_build_object('why', p_why));
  RETURN true;
END $function$

