-- schema:   public
-- function: tell_answer(p_tell uuid, p_body text, p_done boolean, p_picture text, p_note boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_answer(p_tell uuid, p_body text, p_done boolean DEFAULT false, p_picture text DEFAULT NULL::text, p_note boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_body text := btrim(coalesce(p_body, '')); v_wrong text := _tell_wrong(v_body, p_picture, v_me); v_empty boolean := v_body = '' AND p_picture IS NULL;
BEGIN
  IF NOT _is_help_agent(v_me) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v.taken_by <> v_me AND v.taken_at > now() - interval '1 day' AND NOT p_note THEN RETURN '{"status": "Tell.taken"}'; END IF;
  IF v_wrong IS NOT NULL AND NOT (v_empty AND p_done) THEN RETURN jsonb_build_object('status', v_wrong); END IF;
  IF NOT v_empty THEN
    INSERT INTO tell_us_line_table (tell_id, team, note, written_by, body, picture) VALUES (p_tell, true, p_note, v_me, v_body, p_picture);
    -- One notification until they have read it, not one for each line.
    IF NOT p_note THEN PERFORM _notify(v.users_id, 'team_answer', 'tell:' || p_tell || ':' || extract(epoch FROM v.seen_at)::bigint, jsonb_build_object('tell', p_tell, 'no', v.tell_no)); END IF;
  END IF;
  IF NOT p_note THEN UPDATE tell_us_table SET state = CASE WHEN p_done THEN 'done' ELSE 'asked' END, taken_by = v_me, taken_at = now(), last_at = now() WHERE tell_id = p_tell; END IF;
  PERFORM _help_nudge('tell:' || p_tell); PERFORM _help_nudge((SELECT topic FROM help_key_table));
  RETURN '{"status": "Tell.ok"}';
END $function$

