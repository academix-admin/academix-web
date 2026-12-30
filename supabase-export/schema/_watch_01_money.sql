-- _watch_01_money: does the money add up? (30 Dec 2026, launch list row 5: paid games are open, and the step that moves a balance only writes a note when it fails.)
-- Every hour one read compares each balance with that person's payments, and looks for payments, entries and games that are stuck, timed jobs that failed
-- and a backup that did not come. New trouble tells the administrators. It only looks: nothing here moves money or changes a payment.
BEGIN;
CREATE TABLE public.money_watch_table (
  kind text NOT NULL CHECK (kind IN ('balance', 'payment', 'withdraw', 'books', 'entry', 'game', 'job', 'backup')),
  ref text NOT NULL,
  measure numeric NOT NULL DEFAULT 0,        -- how far out; a different amount is new trouble, even if somebody said the last one is known
  facts jsonb NOT NULL DEFAULT '{}',
  first_at timestamptz NOT NULL DEFAULT now(), last_at timestamptz NOT NULL DEFAULT now(), ended_at timestamptz,
  known_at timestamptz, known_by uuid, known_note text,
  PRIMARY KEY (kind, ref)
);
CREATE INDEX money_watch_table_open ON public.money_watch_table (first_at) WHERE ended_at IS NULL AND known_at IS NULL;
CREATE TABLE public.money_watch_run_table (one boolean PRIMARY KEY DEFAULT true CHECK (one), ran_at timestamptz NOT NULL);
-- Written by the nightly backup, after it has put the copy into an empty database and counted the rows.
CREATE TABLE public.backup_run_table (at timestamptz PRIMARY KEY DEFAULT now(), bytes bigint NOT NULL CHECK (bytes > 0), row_count bigint NOT NULL CHECK (row_count > 0));
ALTER TABLE public.money_watch_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.money_watch_run_table ENABLE ROW LEVEL SECURITY; ALTER TABLE public.backup_run_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.money_watch_table, public.money_watch_run_table, public.backup_run_table FROM PUBLIC, anon, authenticated;

ALTER TABLE public.notification_table DROP CONSTRAINT notification_table_kind_check, ADD CONSTRAINT notification_table_kind_check CHECK (kind IN
  ('game_result', 'game_cancelled', 'top_up', 'withdraw', 'play_credit', 'friend_request', 'friend_accepted', 'friend_joined', 'tonight', 'verified', 'verify_no', 'seal_off', 'quiz_checked', 'quiz_not_checked',
   'pin_reset', 'team_answer', 'desk_waiting', 'games_open', 'password_changed', 'pin_changed', 'grow', 'money_watch'));

CREATE FUNCTION public._backup_done(p_bytes bigint, p_rows bigint) RETURNS void LANGUAGE sql SECURITY DEFINER SET search_path TO 'public' AS $f$
  INSERT INTO backup_run_table (bytes, row_count) VALUES (p_bytes, p_rows) $f$;

-- Everything that is wrong at this moment. One statement, so a payment being made while it runs is seen whole or not at all.
CREATE FUNCTION public._money_found() RETURNS TABLE (kind text, ref text, measure numeric, facts jsonb) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
  WITH pay AS (
    SELECT t.*, t.transaction_created_at::timestamptz AS made, p.users_id,
      -- The same rules as update_user_balance, read from where each payment stands now.
      CASE t.transaction_type
        WHEN 'TransactionType.top_up' THEN CASE WHEN t.transaction_sender_status = 'TransactionStatus.success' THEN abs(t.transaction_receiver_amount) ELSE 0 END
        WHEN 'TransactionType.withdraw' THEN CASE WHEN t.transaction_receiver_status = 'TransactionStatus.failed' THEN 0 ELSE -abs(t.transaction_sender_amount) END
        WHEN 'TransactionType.quiz' THEN CASE WHEN t.transaction_receiver_status = 'TransactionStatus.failed' THEN 0 ELSE -abs(t.transaction_sender_amount) END
        WHEN 'TransactionType.participation' THEN CASE WHEN t.transaction_receiver_status = 'TransactionStatus.success' THEN abs(t.transaction_receiver_amount) ELSE 0 END
        ELSE 0 END AS moves
    FROM transaction_table t
    JOIN payment_profile_table p ON p.payment_profile_id = CASE WHEN t.transaction_type = 'TransactionType.participation' THEN t.payment_profile_receiver_id ELSE t.payment_profile_sender_id END),
  owed AS (SELECT users_id, sum(moves) AS total FROM pay GROUP BY users_id),
  took AS (SELECT pools_id, max(transaction_updated_at) AS last FROM pay WHERE transaction_type = 'TransactionType.quiz' AND transaction_receiver_status = 'TransactionStatus.success' AND transaction_sender_amount <> 0 AND pools_id IS NOT NULL GROUP BY pools_id)
  SELECT 'balance', users_id::text, round(coalesce(b.users_balance_amount, 0) - coalesce(o.total, 0), 2),
         jsonb_build_object('who', u.users_username, 'has', round(coalesce(b.users_balance_amount, 0), 2), 'should', round(coalesce(o.total, 0), 2))
    FROM personal.users_balance_table b FULL JOIN owed o USING (users_id) LEFT JOIN users_table u USING (users_id)
   WHERE users_id IS NOT NULL AND abs(coalesce(b.users_balance_amount, 0) - coalesce(o.total, 0)) >= 0.01
  UNION ALL
  SELECT 'payment', transaction_id::text, 0, jsonb_build_object('amount', transaction_receiver_amount, 'at', made) FROM pay
   WHERE transaction_type IN ('TransactionType.top_up', 'TransactionType.buy_in') AND transaction_sender_status = 'TransactionStatus.pending' AND made < now() - interval '24 hours'
  UNION ALL
  SELECT 'withdraw', transaction_id::text, 0, jsonb_build_object('amount', transaction_sender_amount, 'at', made) FROM pay
   WHERE transaction_type = 'TransactionType.withdraw' AND transaction_receiver_status = 'TransactionStatus.pending' AND made < now() - interval '6 hours'
  UNION ALL
  SELECT 'books', transaction_id::text, 0, jsonb_build_object('amount', transaction_receiver_amount, 'at', made) FROM pay
   WHERE transaction_type IN ('TransactionType.top_up', 'TransactionType.withdraw') AND transaction_ledger_status IN ('pending', 'failed') AND transaction_updated_at < now() - interval '2 hours'
     AND (transaction_type = 'TransactionType.top_up' AND transaction_sender_status = 'TransactionStatus.success' OR transaction_type = 'TransactionType.withdraw' AND transaction_receiver_status = 'TransactionStatus.success')
  UNION ALL
  -- An entry held: neither taken, as when a game starts, nor given back, as when it does not.
  SELECT 'entry', y.transaction_id::text, 0, jsonb_build_object('amount', y.transaction_sender_amount, 'at', y.made) FROM pay y LEFT JOIN pools_table g ON g.pools_id = y.pools_id
   WHERE y.transaction_type = 'TransactionType.quiz' AND y.transaction_receiver_status = 'TransactionStatus.pending'
     AND (y.made < now() - interval '24 hours' OR y.made < now() - interval '1 hour' AND (g.pools_id IS NULL OR g.pools_status IN ('Pools.active', 'Pools.closed')))
  UNION ALL
  SELECT 'game', g.pools_id::text, 0, jsonb_build_object('code', g.pools_code, 'at', k.last, 'step', CASE WHEN g.pools_paid_at IS NULL THEN 'paid' WHEN g.pools_rewarded_at IS NULL THEN 'rewarded' ELSE 'finished' END)
    FROM took k JOIN pools_table g USING (pools_id) WHERE k.last < now() - interval '3 hours' AND (g.pools_paid_at IS NULL OR g.pools_rewarded_at IS NULL OR g.pools_completed_at IS NULL)
  UNION ALL
  SELECT 'backup', 'nightly', 0, jsonb_build_object('at', max(at)) FROM backup_run_table HAVING max(at) < now() - interval '30 hours' $f$;

CREATE FUNCTION public._money_watch() RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' SET statement_timeout TO '120s' AS $f$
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
END $f$;

CREATE FUNCTION public.money_watch_desk() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Watch.not_allowed"}'; END IF;
  RETURN jsonb_build_object('status', 'Watch.ok', 'ran', (SELECT ran_at FROM money_watch_run_table), 'late', NOT EXISTS (SELECT 1 FROM money_watch_run_table WHERE ran_at > now() - interval '2 hours'),
    'n', (SELECT count(*) FROM money_watch_table WHERE ended_at IS NULL AND known_at IS NULL),
    'open', coalesce((SELECT jsonb_agg(x) FROM (SELECT kind, ref, measure, facts, first_at AS since FROM money_watch_table WHERE ended_at IS NULL AND known_at IS NULL ORDER BY first_at DESC, kind, ref LIMIT 50) x), '[]'),
    'backup', (SELECT jsonb_build_object('at', at, 'bytes', bytes) FROM backup_run_table ORDER BY at DESC LIMIT 1));
END $f$;
-- "I looked, and this is why." Nothing is corrected by it; the reason and who gave it are kept.
CREATE FUNCTION public.money_watch_known(p_kind text, p_ref text, p_measure numeric, p_note text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_note text := btrim(coalesce(p_note, ''));
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN '{"status": "Watch.not_allowed"}'; END IF;
  IF char_length(v_note) NOT BETWEEN 3 AND 200 THEN RETURN '{"status": "Watch.why"}'; END IF;
  UPDATE money_watch_table SET known_at = now(), known_by = auth.uid(), known_note = v_note WHERE kind = p_kind AND ref = p_ref AND measure = p_measure AND ended_at IS NULL AND known_at IS NULL;
  RETURN CASE WHEN FOUND THEN '{"status": "Watch.ok"}'::jsonb ELSE '{"status": "Watch.gone"}'::jsonb END;
END $f$;

REVOKE ALL ON FUNCTION public._money_found(), public._money_watch(), public._backup_done(bigint, bigint) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.money_watch_desk(), public.money_watch_known(text, text, numeric, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.money_watch_desk(), public.money_watch_known(text, text, numeric, text) TO authenticated;
SELECT public._money_watch();
SELECT cron.schedule('money-watch', '7 * * * *', 'SELECT public._money_watch()');
NOTIFY pgrst, 'reload schema';
COMMIT;
