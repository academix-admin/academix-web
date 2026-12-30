-- schema:   public
-- function: _money_watch()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._money_watch()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
 SET statement_timeout TO '120s'
AS $function$
DECLARE v_first boolean := NOT EXISTS (SELECT 1 FROM money_watch_run_table); v_new int; v uuid; v_at timestamptz := clock_timestamp();
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('money_watch')) THEN RETURN 0; END IF;
  CREATE TEMP TABLE found ON COMMIT DROP AS SELECT * FROM _money_found();
  -- A timed job whose last run failed.
  IF to_regclass('cron.job_run_details') IS NOT NULL THEN
    EXECUTE $q$INSERT INTO found SELECT 'job', j.jobname, 0, jsonb_build_object('at', d.start_time, 'said', left(d.return_message, 200)) FROM cron.job j
      CROSS JOIN LATERAL (SELECT start_time, status, return_message FROM cron.job_run_details r WHERE r.jobid = j.jobid AND r.start_time > now() - interval '3 days' AND r.status IN ('succeeded', 'failed') ORDER BY r.runid DESC LIMIT 1) d
      WHERE j.active AND j.jobname IS NOT NULL AND d.status = 'failed'$q$;
  END IF;
  WITH put AS (
    INSERT INTO money_watch_table AS w (kind, ref, measure, facts, first_at, last_at, known_at, known_note)
      SELECT f.kind, f.ref, f.measure, f.facts, v_at, v_at, CASE WHEN v_first THEN v_at END, CASE WHEN v_first THEN 'There before the watch began' END FROM found f
    ON CONFLICT (kind, ref) DO UPDATE SET measure = excluded.measure, facts = excluded.facts, last_at = v_at, ended_at = NULL,
      first_at   = CASE WHEN w.ended_at IS NULL AND w.measure = excluded.measure THEN w.first_at ELSE v_at END,
      known_at   = CASE WHEN w.ended_at IS NULL AND w.measure = excluded.measure THEN w.known_at END,
      known_by   = CASE WHEN w.ended_at IS NULL AND w.measure = excluded.measure THEN w.known_by END,
      known_note = CASE WHEN w.ended_at IS NULL AND w.measure = excluded.measure THEN w.known_note END
    RETURNING w.first_at = v_at AND w.known_at IS NULL AS fresh)
  SELECT count(*) FILTER (WHERE fresh) INTO v_new FROM put;
  UPDATE money_watch_table w SET ended_at = v_at WHERE w.ended_at IS NULL AND NOT EXISTS (SELECT 1 FROM found f WHERE f.kind = w.kind AND f.ref = w.ref);
  INSERT INTO money_watch_run_table (ran_at) VALUES (v_at) ON CONFLICT (one) DO UPDATE SET ran_at = excluded.ran_at;
  IF v_new > 0 THEN
    FOR v IN SELECT u.users_id FROM users_table u JOIN roles_table r USING (roles_id) WHERE r.roles_checker = 'Roles.administrator' LIMIT 20 LOOP
      PERFORM _notify(v, 'money_watch', 'watch:' || extract(epoch FROM v_at)::bigint, jsonb_build_object('n', v_new));
    END LOOP;
  END IF;
  DROP TABLE found;
  RETURN v_new;
END $function$

