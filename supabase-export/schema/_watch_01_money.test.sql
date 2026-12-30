-- Player 1 is an administrator; 2, 3 and 4 have accounts with money. Payments are made through the live rules (update_user_balance), then broken on purpose.
SET LOCAL session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Administrator"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(1);
DELETE FROM transaction_table; DELETE FROM personal.users_balance_table; DELETE FROM money_watch_table; DELETE FROM money_watch_run_table; DELETE FROM cron.job;
INSERT INTO payment_profile_table (users_id, payment_method_id, payment_profile_id) SELECT pg_temp.u(i), gen_random_uuid(), ('00000000-0000-0000-0000-0000000d000' || i)::uuid FROM generate_series(2, 4) i;
INSERT INTO personal.users_balance_table (users_id, users_balance_amount) VALUES (pg_temp.u(4), 500);      -- 500 nobody paid in: there before the watch
SET LOCAL session_replication_role = origin;
CREATE TABLE cron.job_run_details (jobid bigint, runid bigserial, status text, return_message text, start_time timestamptz);
CREATE FUNCTION pg_temp.come(i int) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.u(i), 'role', 'authenticated')::text, true) $$;
CREATE FUNCTION pg_temp.st(r jsonb) RETURNS text LANGUAGE sql AS $$ SELECT split_part(r ->> 'status', '.', 2) $$;
CREATE FUNCTION pg_temp.pay(i int, p_type text, n numeric, p_pool uuid, p_s text, p_r text, p_ago interval) RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO transaction_table (transaction_type, transaction_sender_amount, transaction_receiver_amount, transaction_sender_rate, transaction_receiver_rate, transaction_fee, payment_profile_sender_id, payment_profile_receiver_id,
      users_balance_old_amount, users_balance_new_amount, pools_id, transaction_sender_status, transaction_receiver_status, transaction_created_at, transaction_updated_at)
    VALUES ('TransactionType.' || p_type, n, n, 1, 1, 0, ('00000000-0000-0000-0000-0000000d000' || i)::uuid, ('00000000-0000-0000-0000-0000000d000' || i)::uuid, 0, 0, p_pool, 'TransactionStatus.' || p_s, 'TransactionStatus.' || p_r, (now() - p_ago)::text, now() - p_ago)
  RETURNING transaction_id $$;
CREATE FUNCTION pg_temp.kinds() RETURNS text LANGUAGE sql AS $$ SELECT coalesce(string_agg(kind, ',' ORDER BY kind, ref), '') FROM money_watch_table WHERE ended_at IS NULL AND known_at IS NULL $$;
CREATE FUNCTION pg_temp.bal(i int) RETURNS numeric LANGUAGE sql AS $$ SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = pg_temp.u(i) $$;
DO $t$
DECLARE a uuid; b uuid; c uuid; r jsonb; v_pool uuid := '00000000-0000-0000-0000-0000000000b1';
BEGIN
  -- The first look keeps what it finds as known and calls nobody.
  ASSERT _money_watch() = 0 AND pg_temp.kinds() = '', 'the first look is quiet';
  ASSERT (SELECT known_note FROM money_watch_table WHERE kind = 'balance' AND ref = pg_temp.u(4)::text) = 'There before the watch began', 'and remembers';
  ASSERT NOT EXISTS (SELECT 1 FROM notification_table WHERE kind = 'money_watch'), 'nobody called';

  -- Real payments through the live rules: money in, an entry, a prize, money out, an entry given back. The books agree all the way.
  a := pg_temp.pay(2, 'top_up', 3000, NULL, 'pending', 'pending', '0'); UPDATE transaction_table SET transaction_sender_status = 'TransactionStatus.success', transaction_receiver_status = 'TransactionStatus.success' WHERE transaction_id = a;
  ASSERT pg_temp.bal(2) = 3000, 'the money came in: ' || pg_temp.bal(2);
  b := pg_temp.pay(2, 'quiz', 700, v_pool, 'success', 'pending', '0'); PERFORM pg_temp.pay(2, 'participation', 1500, v_pool, 'success', 'success', '0');
  c := pg_temp.pay(2, 'quiz', 300, v_pool, 'success', 'pending', '0'); UPDATE transaction_table SET transaction_receiver_status = 'TransactionStatus.failed' WHERE transaction_id = c;
  ASSERT pg_temp.bal(2) = 3800, 'entry, prize and an entry given back: ' || pg_temp.bal(2);
  UPDATE transaction_table SET transaction_ledger_status = 'written' WHERE transaction_id = a;
  ASSERT _money_watch() = 0 AND pg_temp.kinds() = '', 'nothing is wrong: ' || pg_temp.kinds();

  -- A balance changed with no payment behind it, and a payment that says success and moved nothing.
  UPDATE personal.users_balance_table SET users_balance_amount = users_balance_amount + 250 WHERE users_id = pg_temp.u(2);
  SET LOCAL session_replication_role = replica; PERFORM pg_temp.pay(3, 'participation', 900, NULL, 'success', 'success', '0'); SET LOCAL session_replication_role = origin;
  ASSERT _money_watch() = 2 AND pg_temp.kinds() = 'balance,balance', 'both are found: ' || pg_temp.kinds();
  ASSERT (SELECT measure FROM money_watch_table WHERE ref = pg_temp.u(2)::text) = 250 AND (SELECT measure FROM money_watch_table WHERE ref = pg_temp.u(3)::text) = -900, 'by how much';
  ASSERT (SELECT count(*) FROM notification_table WHERE kind = 'money_watch' AND users_id = pg_temp.u(1) AND facts ->> 'n' = '2') = 1 AND (SELECT count(*) FROM notification_table WHERE kind = 'money_watch') = 1, 'the administrator is told, once, and nobody else';
  ASSERT _money_watch() = 0, 'the same trouble does not call again';

  -- Who may look, and saying why.
  PERFORM pg_temp.come(3); ASSERT pg_temp.st(money_watch_desk()) = 'not_allowed' AND pg_temp.st(money_watch_known('balance', pg_temp.u(2)::text, 250, 'why not')) = 'not_allowed', 'a player gets nothing';
  PERFORM pg_temp.come(1); r := money_watch_desk();
  ASSERT pg_temp.st(r) = 'ok' AND (r ->> 'n')::int = 2 AND NOT (r ->> 'late')::boolean AND r -> 'backup' = 'null'::jsonb, r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r -> 'open') x WHERE x #>> '{facts,who}' = 'player2' AND (x #>> '{facts,has}')::numeric = 4050 AND (x #>> '{facts,should}')::numeric = 3800), r::text;
  ASSERT pg_temp.st(money_watch_known('balance', pg_temp.u(2)::text, 250, ' ')) = 'why' AND pg_temp.st(money_watch_known('balance', pg_temp.u(2)::text, 100, 'other amount')) = 'gone', 'a reason, for the amount seen';
  ASSERT pg_temp.st(money_watch_known('balance', pg_temp.u(2)::text, 250, 'A gift by hand')) = 'ok', 'known';
  ASSERT _money_watch() = 0 AND (money_watch_desk() ->> 'n')::int = 1, 'a known one stays quiet';
  UPDATE personal.users_balance_table SET users_balance_amount = users_balance_amount + 1 WHERE users_id = pg_temp.u(2);
  ASSERT _money_watch() = 1, 'a different amount calls again';
  ASSERT (SELECT known_at FROM money_watch_table WHERE ref = pg_temp.u(2)::text) IS NULL, 'and is new trouble';
  UPDATE personal.users_balance_table SET users_balance_amount = 3800 WHERE users_id = pg_temp.u(2); INSERT INTO personal.users_balance_table (users_id, users_balance_amount) VALUES (pg_temp.u(3), 900) ON CONFLICT (users_id) DO UPDATE SET users_balance_amount = 900;
  ASSERT _money_watch() = 0 AND pg_temp.kinds() = '', 'put right, it goes away: ' || pg_temp.kinds();

  -- Things that got stuck.
  SET LOCAL session_replication_role = replica;
  DELETE FROM transaction_table WHERE transaction_id = b; PERFORM pg_temp.pay(2, 'quiz', 700, v_pool, 'success', 'success', '4 hours');   -- a game that took its entries four hours ago and paid nobody
  PERFORM pg_temp.pay(3, 'top_up', 10, NULL, 'pending', 'pending', '23 hours'); PERFORM pg_temp.pay(3, 'top_up', 10, NULL, 'pending', 'pending', '25 hours');
  PERFORM pg_temp.pay(3, 'withdraw', 100, NULL, 'success', 'pending', '5 hours'); PERFORM pg_temp.pay(3, 'withdraw', 100, NULL, 'success', 'pending', '7 hours');
  PERFORM pg_temp.pay(3, 'quiz', 100, '00000000-0000-0000-0000-0000000000b2', 'success', 'pending', '2 hours'); PERFORM pg_temp.pay(3, 'quiz', 100, gen_random_uuid(), 'success', 'pending', '2 hours');
  a := pg_temp.pay(3, 'top_up', 400, NULL, 'success', 'success', '3 hours'); UPDATE transaction_table SET transaction_ledger_status = 'failed' WHERE transaction_id = a;
  UPDATE personal.users_balance_table SET users_balance_amount = 900 WHERE users_id = pg_temp.u(3);
  INSERT INTO cron.job (jobname, schedule, command) VALUES ('good-job', '* * * * *', ''), ('bad-job', '* * * * *', '');
  INSERT INTO cron.job_run_details (jobid, status, return_message, start_time) SELECT jobid, x.s, 'boom', now() FROM cron.job, LATERAL (VALUES (CASE WHEN jobname = 'bad-job' THEN 'succeeded' ELSE 'failed' END, 1), (CASE WHEN jobname = 'bad-job' THEN 'failed' ELSE 'succeeded' END, 2)) x(s, o) ORDER BY o;
  INSERT INTO backup_run_table (at, bytes, row_count) VALUES (now() - interval '31 hours', 10, 10);
  SET LOCAL session_replication_role = origin;
  PERFORM _money_watch();
  ASSERT pg_temp.kinds() = 'backup,books,entry,game,job,payment,withdraw', 'each kind once, and what is still in time is left alone: ' || pg_temp.kinds();
  ASSERT (SELECT ref FROM money_watch_table WHERE kind = 'job' AND ended_at IS NULL) = 'bad-job', 'only the job whose last run failed';
  PERFORM _backup_done(1000, 20); PERFORM _money_watch();
  ASSERT pg_temp.kinds() NOT LIKE '%backup%' AND (money_watch_desk() #>> '{backup,bytes}')::int = 1000, 'a good backup ends it';
  UPDATE pools_table SET pools_paid_at = now()::text, pools_rewarded_at = now()::text, pools_completed_at = now()::text WHERE pools_id = v_pool; PERFORM _money_watch();
  ASSERT pg_temp.kinds() NOT LIKE '%game%', 'a finished game ends it';
END $t$;
DO $t$ BEGIN
  SET LOCAL ROLE authenticated;
  BEGIN PERFORM _money_watch(); RAISE EXCEPTION 'open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM _backup_done(1, 1); RAISE EXCEPTION 'open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM 1 FROM money_watch_table; RAISE EXCEPTION 'open'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $t$;
