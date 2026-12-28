DO $t$
DECLARE coin uuid := gen_random_uuid(); bank uuid := gen_random_uuid(); m uuid := gen_random_uuid(); wal uuid; said text; k record;
BEGIN
  SET LOCAL session_replication_role = replica;
  -- The copy has no currencies: one made here, with only what this rule reads.
  FOR k IN SELECT c.table_name, c.column_name FROM information_schema.columns c WHERE c.table_schema = 'public' AND c.table_name IN ('payment_wallet_table', 'payment_method_table') AND c.is_nullable = 'NO' AND c.column_name NOT IN ('payment_wallet_id', 'payment_method_id') LOOP
    EXECUTE format('ALTER TABLE public.%I ALTER %I DROP NOT NULL', k.table_name, k.column_name);
  END LOOP;
  INSERT INTO payment_wallet_table (payment_wallet_id, payment_wallet_buy_min, payment_wallet_sell_min) VALUES (gen_random_uuid(), 100, 200) RETURNING payment_wallet_id INTO wal;
  INSERT INTO payment_method_table (payment_method_id, payment_wallet_id) VALUES (m, wal);
  INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES (coin, pg_temp.u(1), gen_random_uuid()), (bank, pg_temp.u(1), m);
  SET LOCAL session_replication_role = origin;
  FOR k IN SELECT * FROM (VALUES ('TransactionType.top_up', 99, true, '100'), ('TransactionType.top_up', 100, false, NULL), ('TransactionType.buy_in', 1, true, '100'), ('TransactionType.withdraw', 199, true, '200'), ('TransactionType.withdraw', 200, false, NULL), ('TransactionType.quiz', 1, false, NULL)) v(kind, amount, refused, least) LOOP
    said := NULL;
    BEGIN
      INSERT INTO transaction_table (transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
      VALUES (CASE WHEN k.kind LIKE '%withdraw' THEN -k.amount ELSE k.amount END, 1, CASE WHEN k.kind LIKE '%withdraw' THEN coin ELSE bank END, CASE WHEN k.kind LIKE '%withdraw' THEN bank ELSE coin END, k.kind, k.amount, 0, 1, 0, 0);
    EXCEPTION WHEN OTHERS THEN said := SQLERRM; END;
    IF k.refused <> (coalesce(said, '') LIKE 'amount_too_small:' || coalesce(k.least, '') || '%') THEN RAISE EXCEPTION 'TEST % %: %', k.kind, k.amount, said; END IF;
  END LOOP;
END $t$;
