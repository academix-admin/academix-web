SET LOCAL session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
DELETE FROM transaction_table; DELETE FROM personal.users_balance_table; DELETE FROM money_watch_table;
INSERT INTO personal.users_balance_table (users_id, users_balance_amount) VALUES (pg_temp.u(1), 100.005666), (pg_temp.u(2), 50), (pg_temp.u(3), 7);
SET LOCAL session_replication_role = origin;
CREATE FUNCTION pg_temp.b(i int) RETURNS numeric LANGUAGE sql AS $$ SELECT users_balance_amount FROM personal.users_balance_table WHERE users_id = pg_temp.u(i) $$;
DO $t$
DECLARE v_new int;
BEGIN
  PERFORM _money_watch();
  -- One wrong amount and nobody is touched.
  BEGIN PERFORM _balance_clear(jsonb_build_array(jsonb_build_object('id', pg_temp.u(1), 'has', 100.01), jsonb_build_object('id', pg_temp.u(2), 'has', 49)), 'Test money'); RAISE EXCEPTION 'went through';
  EXCEPTION WHEN raise_exception THEN IF SQLERRM NOT LIKE 'balance_changed%' THEN RAISE; END IF; END;
  ASSERT pg_temp.b(1) = 100.005666 AND NOT EXISTS (SELECT 1 FROM balance_clear_table), 'all or nothing';
  ASSERT _balance_clear(jsonb_build_array(jsonb_build_object('id', pg_temp.u(1), 'has', 100.01), jsonb_build_object('id', pg_temp.u(2), 'has', 50)), 'Test money') = 150.005666, 'how much';
  ASSERT pg_temp.b(1) = 0 AND pg_temp.b(2) = 0 AND pg_temp.b(3) = 7, 'only those named';
  ASSERT (SELECT sum(had) FROM balance_clear_table) = 150.005666, 'kept to the last place';
  v_new := _money_watch(); ASSERT v_new = 0, 'the money check stays quiet: ' || v_new;
  UPDATE personal.users_balance_table SET users_balance_amount = 5 WHERE users_id = pg_temp.u(1);
  PERFORM _balance_unclear(balance_clear_id) FROM balance_clear_table WHERE users_id = pg_temp.u(1);
  ASSERT pg_temp.b(1) = 105.005666, 'given back on top of what came since';
  BEGIN PERFORM _balance_unclear(balance_clear_id) FROM balance_clear_table WHERE users_id = pg_temp.u(1); RAISE EXCEPTION 'twice'; EXCEPTION WHEN raise_exception THEN IF SQLERRM <> 'nothing to give back' THEN RAISE; END IF; END;
END $t$;
-- With payments behind it: the gap is made on purpose, and the check knows it.
DO $t$
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO payment_profile_table (users_id, payment_method_id, payment_profile_id) VALUES (pg_temp.u(3), gen_random_uuid(), '00000000-0000-0000-0000-0000000d0003');
  INSERT INTO transaction_table (transaction_type, transaction_sender_amount, transaction_receiver_amount, transaction_sender_rate, transaction_receiver_rate, transaction_fee, payment_profile_sender_id, payment_profile_receiver_id, users_balance_old_amount, users_balance_new_amount, transaction_sender_status, transaction_receiver_status)
    VALUES ('TransactionType.top_up', 7, 7, 1, 1, 0, '00000000-0000-0000-0000-0000000d0003', '00000000-0000-0000-0000-0000000d0003', 0, 7, 'TransactionStatus.success', 'TransactionStatus.success');
  SET LOCAL session_replication_role = origin;
  PERFORM _balance_clear(jsonb_build_array(jsonb_build_object('id', pg_temp.u(3), 'has', 7)), 'Test money');
  ASSERT (SELECT known_note FROM money_watch_table WHERE ref = pg_temp.u(3)::text AND measure = -7) = 'Test money', 'known';
  ASSERT NOT EXISTS (SELECT 1 FROM money_watch_table WHERE ref = pg_temp.u(3)::text AND known_at IS NULL), 'not new';
END $t$;
