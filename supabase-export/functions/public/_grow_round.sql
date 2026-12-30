-- schema:   public
-- function: _grow_round()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._grow_round()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE p grow_play_table; v_run uuid; v_n int; v_held int; x jsonb; v_made int := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('grow_round')) THEN RETURN '{"status": "Grow.busy"}'; END IF;
  DELETE FROM grow_run_table WHERE made_at < now() - interval '90 days';
  UPDATE grow_run_table SET state = 'late', decided_at = now() WHERE state = 'waiting' AND made_at < now() - interval '2 days';
  FOR p IN SELECT * FROM grow_play_table WHERE mode <> 'off' ORDER BY play LOOP
    CONTINUE WHEN EXISTS (SELECT 1 FROM grow_run_table WHERE play = p.play AND (state = 'waiting' OR made_at > now() - interval '20 hours'));
    IF p.mode = 'auto' THEN
      x := _grow_result(p.play);
      IF (x ->> 'told')::int >= 100 AND (x ->> 'held')::int >= 10 AND (x ->> 'told_back')::numeric / (x ->> 'told')::int <= (x ->> 'held_back')::numeric / (x ->> 'held')::int THEN
        UPDATE grow_play_table SET mode = 'ask', note = 'no_help', changed_by = NULL, changed_at = now() WHERE play = p.play; p.mode := 'ask';
      END IF;
    END IF;
    INSERT INTO grow_run_table (play, people, held) VALUES (p.play, 0, 0) RETURNING run_id INTO v_run;
    -- Fewer than twenty people says nothing about a difference, so nobody is left out.
    INSERT INTO grow_told_table (run_id, users_id, told, facts) SELECT v_run, w.users_id, count(*) OVER () < 20 OR row_number() OVER () % 10 <> 0, w.facts FROM _grow_who(p.play, p.per_day) w;
    SELECT count(*) FILTER (WHERE told), count(*) FILTER (WHERE NOT told) INTO v_n, v_held FROM grow_told_table WHERE run_id = v_run;
    IF v_n = 0 THEN DELETE FROM grow_run_table WHERE run_id = v_run; CONTINUE; END IF;
    UPDATE grow_run_table SET people = v_n, held = v_held WHERE run_id = v_run;
    IF p.mode = 'auto' THEN PERFORM _grow_send(v_run, NULL); END IF;
    v_made := v_made + 1;
  END LOOP;
  RETURN jsonb_build_object('status', 'Grow.ok', 'made', v_made);
END $function$

