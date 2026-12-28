-- schema:   public
-- function: tell_take(p_tell uuid, p_on boolean, p_to uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_take(p_tell uuid, p_on boolean DEFAULT true, p_to uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v tell_us_table;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  IF p_to IS NOT NULL AND NOT _is_help_agent(p_to) THEN RETURN '{"status": "Tell.bad"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by <> v_me AND v.taken_at > now() - interval '1 day' AND NOT _is_examiner(v_me) THEN RETURN '{"status": "Tell.taken"}'; END IF;
  UPDATE tell_us_table SET taken_by = CASE WHEN p_on THEN coalesce(p_to, v_me) END, taken_at = CASE WHEN p_on THEN now() END WHERE tell_id = p_tell;
  IF p_to <> v_me THEN PERFORM _notify(p_to, 'desk_waiting', 'desk:' || p_tell || extract(epoch FROM now())::bigint, '{}'); END IF;
  PERFORM _help_nudge('tell:' || p_tell); PERFORM _help_nudge((SELECT topic FROM help_key_table));
  RETURN '{"status": "Tell.ok"}';
END $function$

