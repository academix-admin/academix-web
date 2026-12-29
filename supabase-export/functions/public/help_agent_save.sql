-- schema:   public
-- function: help_agent_save(p_username text, p_name text, p_active boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.help_agent_save(p_username text, p_name text DEFAULT NULL::text, p_active boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v uuid; v_name text;
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Tell.not_allowed"}'; END IF;
  SELECT users_id, coalesce(nullif(btrim(p_name), ''), split_part(btrim(users_names), ' ', 1)) INTO v, v_name FROM users_table WHERE lower(ltrim(users_username, '@')) = lower(btrim(p_username, ' @'));
  IF v IS NULL THEN RETURN '{"status": "Tell.no_person"}'; END IF;
  IF char_length(v_name) NOT BETWEEN 2 AND 30 THEN RETURN '{"status": "Tell.short"}'; END IF;
  INSERT INTO help_agent_table (users_id, shown_name, active, added_by) VALUES (v, v_name, p_active, auth.uid())
  ON CONFLICT (users_id) DO UPDATE SET shown_name = CASE WHEN nullif(btrim(p_name), '') IS NULL THEN help_agent_table.shown_name ELSE excluded.shown_name END, active = excluded.active, on_duty = help_agent_table.on_duty AND excluded.active;
  -- Someone who leaves holds nothing: their messages wait for the team again.
  IF NOT p_active THEN UPDATE tell_us_table SET taken_by = NULL, taken_at = NULL WHERE taken_by = v AND state <> 'done'; END IF;
  RETURN jsonb_build_object('status', 'Tell.ok', 'id', v, 'name', v_name);
END $function$

