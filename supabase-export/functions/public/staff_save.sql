-- schema:   public
-- function: staff_save(p_username text, p_jobs text[])
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.staff_save(p_username text, p_jobs text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v users_table; v_jobs text[] := ARRAY(SELECT DISTINCT j FROM unnest(coalesce(p_jobs, '{}')) j ORDER BY 1); v_desk text[]; r jsonb;
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Staff.not_allowed"}'; END IF;
  IF NOT v_jobs <@ ARRAY['help', 'creators', 'questions', 'adverts', 'numbers'] THEN RETURN '{"status": "Staff.bad_job"}'; END IF;
  SELECT * INTO v FROM users_table WHERE lower(ltrim(users_username, '@')) = lower(btrim(p_username, ' @'));
  IF v.users_id IS NULL THEN RETURN '{"status": "Staff.no_person"}'; END IF;
  IF _is_examiner(v.users_id) THEN RETURN '{"status": "Staff.is_admin"}'; END IF;   -- they may do everything already
  IF v.users_dob::date > (now() - interval '18 years')::date AND cardinality(v_jobs) > 0 THEN RETURN '{"status": "Staff.too_young"}'; END IF;
  IF cardinality(v_jobs) > 0 AND NOT EXISTS (SELECT 1 FROM auth.users a WHERE a.id = v.users_id AND a.email ~ '@') THEN RETURN '{"status": "Staff.no_email"}'; END IF;   -- the second step is a code by email
  v_desk := array_remove(v_jobs, 'help');
  INSERT INTO staff_table (users_id, jobs, active) VALUES (v.users_id, v_desk, cardinality(v_desk) > 0) ON CONFLICT (users_id) DO UPDATE SET jobs = excluded.jobs, active = excluded.active;
  IF 'help' = ANY (v_jobs) OR EXISTS (SELECT 1 FROM help_agent_table WHERE users_id = v.users_id AND active) THEN
    r := help_agent_save(v.users_username, NULL, 'help' = ANY (v_jobs));
    IF r ->> 'status' <> 'Tell.ok' THEN RAISE EXCEPTION 'staff_help_%', r ->> 'status'; END IF;
  END IF;
  INSERT INTO staff_change_table (users_id, jobs, changed_by) VALUES (v.users_id, v_jobs, auth.uid());
  RETURN jsonb_build_object('status', 'Staff.ok', 'id', v.users_id, 'name', v.users_names);
END $function$

