-- schema:   public
-- function: tell_us_more(p_tell uuid, p_body text, p_picture text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.tell_us_more(p_tell uuid, p_body text, p_picture text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_me uuid := auth.uid(); v tell_us_table; v_body text := btrim(coalesce(p_body, '')); v_wrong text := _tell_wrong(v_body, p_picture, v_me);
BEGIN
  SELECT * INTO v FROM tell_us_table WHERE tell_id = p_tell AND users_id = v_me FOR UPDATE;
  IF NOT FOUND THEN RETURN '{"status": "Tell.not_found"}'; END IF;
  IF v_wrong IS NOT NULL THEN RETURN jsonb_build_object('status', v_wrong); END IF;
  IF (SELECT count(*) FROM tell_us_line_table WHERE written_by = v_me AND NOT team AND created_at > now() - interval '1 day') >= 200 THEN RETURN '{"status": "Tell.too_many"}'; END IF;
  INSERT INTO tell_us_line_table (tell_id, team, written_by, body, picture) VALUES (p_tell, false, v_me, v_body, p_picture);
  UPDATE tell_us_table SET state = 'open', waits_at = CASE WHEN v.state = 'open' THEN v.waits_at ELSE now() END, last_at = now(), seen_at = now() WHERE tell_id = p_tell;
  PERFORM _help_call(p_tell);
  RETURN jsonb_build_object('status', 'Tell.sent', 'id', p_tell);
END $function$

