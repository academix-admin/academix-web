-- A duel that was played to the end: player 1 paid 300 coins, player 2 paid with play credit (a 500 code: 300 spent, 200 given back
-- as change). Player 1 let every question run out, player 2 never opened it.
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO payment_method_table (payment_method_id, payment_wallet_id, payment_method_checker, payment_method_identity) VALUES ('00000000-0000-0000-0000-00000000ab01', gen_random_uuid(), 'PaymentMethod.academix_coin', '{"en":"Coins"}');
INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES ('00000000-0000-0000-0000-00000000ad01', pg_temp.u(1), '00000000-0000-0000-0000-00000000ab01');
INSERT INTO personal.users_balance_table (users_id, users_balance_amount) VALUES (pg_temp.u(1), 700), (pg_temp.u(2), 0) ON CONFLICT (users_id) DO UPDATE SET users_balance_amount = EXCLUDED.users_balance_amount;
INSERT INTO credit_treasury_table (currency, available, outstanding) VALUES ('ADC', 0, 200) ON CONFLICT (currency) DO UPDATE SET available = 0, outstanding = 200;
INSERT INTO pools_table (pools_id, topics_id, challenge_id, pools_status, pools_job, pools_job_end_at, pools_code, pools_visible) VALUES
  ('00000000-0000-0000-0000-0000000000b9', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e2', 'Pools.active', 'PoolJob.pool_period', now()::text, 'NOBODY', false),
  ('00000000-0000-0000-0000-0000000000b8', '00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000e2', 'Pools.closed', 'PoolJob.pool_ended', now()::text, 'ONEDID', false);
INSERT INTO transaction_table (transaction_id, transaction_type, transaction_sender_status, transaction_receiver_status, transaction_sender_amount, transaction_receiver_amount, payment_profile_sender_id, payment_profile_receiver_id, transaction_sender_rate, transaction_receiver_rate, transaction_fee, users_balance_old_amount, users_balance_new_amount, pools_id)
  VALUES ('00000000-0000-0000-0000-0000000000d9', 'TransactionType.quiz', 'TransactionStatus.success', 'TransactionStatus.success', -300, 300, '00000000-0000-0000-0000-00000000ad01', '00000000-0000-0000-0000-00000000ad01', 1, 1, 0, 1000, 700, '00000000-0000-0000-0000-0000000000b9');
INSERT INTO redeem_code_table (redeem_code_id, redeem_code_value, redeem_code_amount, users_id, redeem_code_backing, redeem_code_description) VALUES ('00000000-0000-0000-0000-0000000000c9', 'BIGCODE', 500, pg_temp.u(2), 'backed', 'PROMO');
INSERT INTO redeemable_table (redeemable_id, redeem_code_id, users_id, redeemable_status) VALUES ('00000000-0000-0000-0000-0000000000a9', '00000000-0000-0000-0000-0000000000c9', pg_temp.u(2), 'RedeemableStatus.success');
INSERT INTO pools_members_table (pools_id, users_id, transaction_id, redeemable_id) VALUES
  ('00000000-0000-0000-0000-0000000000b9', pg_temp.u(1), '00000000-0000-0000-0000-0000000000d9', NULL), ('00000000-0000-0000-0000-0000000000b9', pg_temp.u(2), NULL, '00000000-0000-0000-0000-0000000000a9'),
  ('00000000-0000-0000-0000-0000000000b8', pg_temp.u(1), NULL, NULL), ('00000000-0000-0000-0000-0000000000b8', pg_temp.u(2), NULL, NULL);
INSERT INTO credit_treasury_ledger_table (kind, source, amount, redeem_code_id, pools_id, users_id, available_after, outstanding_after) VALUES ('spend', 'backed', 300, '00000000-0000-0000-0000-0000000000c9', '00000000-0000-0000-0000-0000000000b9', pg_temp.u(2), 0, 200);
INSERT INTO pools_question_table (pools_question_id, pools_id, questions_id, users_id)
  SELECT ('00000000-0000-0000-0000-0000000' || p || '00' || n)::uuid, ('00000000-0000-0000-0000-0000000000' || p)::uuid, q, pg_temp.u(1)
    FROM (VALUES ('b9'), ('b8')) x(p), (SELECT questions_id AS q, row_number() OVER () AS n FROM questions_table LIMIT 3) y;
INSERT INTO options_table (questions_id, options_is_correct, options_identity) SELECT questions_id, false, '{"en":"Wrong"}' FROM questions_table LIMIT 1;
INSERT INTO question_tracker_table (users_id, pools_question_id, question_tracker_time_taken, question_tracker_question_status) SELECT pg_temp.u(1), pools_question_id, 0, 'Question.failed' FROM pools_question_table WHERE pools_id IN ('00000000-0000-0000-0000-0000000000b9', '00000000-0000-0000-0000-0000000000b8');
SET session_replication_role = origin;
DO $t$
DECLARE g uuid := '00000000-0000-0000-0000-0000000000b9'; o uuid := '00000000-0000-0000-0000-0000000000b8'; n numeric; f jsonb; t uuid;
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);
  ASSERT NOT _player_answered(g), 'questions that ran out are not answers';
  FOR i IN 1..2 LOOP PERFORM record_pool(g); END LOOP;   -- the clock may ring twice
  ASSERT (SELECT pools_job = 'PoolJob.cancelled' AND pools_status = 'Pools.closed' AND pools_rewarded_at IS NULL AND pools_paid_at IS NULL FROM pools_table WHERE pools_id = g), 'called off, nobody paid';
  SELECT users_balance_amount INTO n FROM personal.users_balance_table WHERE users_id = pg_temp.u(1); ASSERT n = 1000, 'the coins came back once: ' || n;
  ASSERT (SELECT count(*) = 1 FROM transaction_table) AND (SELECT transaction_receiver_status = 'TransactionStatus.failed' FROM transaction_table), 'no other payment was made';
  SELECT redeem_code_amount INTO n FROM redeem_code_table WHERE redeem_code_value = 'BIGCODE'; ASSERT n = 300 AND NOT EXISTS (SELECT 1 FROM redeemable_table), 'the credit is free again, less the change it gave: ' || n;
  SELECT outstanding INTO n FROM credit_treasury_table WHERE currency = 'ADC'; ASSERT n = 500, 'the credit books owe it again: ' || n;
  ASSERT (SELECT count(*) = 2 FROM pools_members_table WHERE pools_id = g), 'both seats are kept';
  ASSERT (SELECT count(*) = 2 AND bool_and(facts ->> 'why' = 'nobody') FROM notification_table WHERE kind = 'game_cancelled' AND once_key = 'game:' || g), 'both are told why, the one on play credit too';
  ASSERT NOT cancel_pool_quiz(g), 'it cannot be returned again';
  -- A game with prizes set is never undone.
  UPDATE pools_table SET pools_rewarded_at = now()::text WHERE pools_id = o; ASSERT NOT cancel_pool_quiz(o), 'a rewarded game stays'; UPDATE pools_table SET pools_rewarded_at = NULL, pools_graded_at = now()::text WHERE pools_id = o;
  -- One wrong answer beats letting every question run out, even in less time.
  INSERT INTO question_tracker_table (users_id, pools_question_id, question_tracker_time_taken, question_tracker_question_status) SELECT pg_temp.u(2), pools_question_id, 9, 'Question.failed' FROM pools_question_table WHERE pools_id = o LIMIT 1 RETURNING question_tracker_id INTO t;
  INSERT INTO option_tracker_table (question_tracker_id, options_id) VALUES (t, (SELECT options_id FROM options_table LIMIT 1));
  UPDATE pools_members_table SET pools_completed_question_tracker_time = 9 WHERE pools_id = o AND users_id = pg_temp.u(2);
  PERFORM rank_pool_quiz(o);
  ASSERT (SELECT pools_members_rank = 1 FROM pools_members_table WHERE pools_id = o AND users_id = pg_temp.u(2)), 'the one who answered is first';
  PERFORM reward_pool_quiz(o);
  ASSERT (SELECT bool_and((pools_members_points > 0) = (users_id = pg_temp.u(2))) FROM pools_members_table WHERE pools_id = o), 'points only for the one who answered';
  ASSERT NOT has_function_privilege('authenticated', '_player_answered(uuid, uuid)', 'EXECUTE'), 'only the server asks';
  PERFORM pairing_scan();
END $t$;
