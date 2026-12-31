-- Player 1 withdraws ₦1,000 at 0.72 coins with a 1.4% fee: 720 coins and 10.08 more leave the balance, and come back if the bank says no.
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO payment_wallet_table (payment_wallet_id, payment_wallet_currency, payment_wallet_identity, payment_wallet_buy_rate, payment_wallet_sell_rate, payment_wallet_buy_min, payment_wallet_sell_min, payment_wallet_buy_max, payment_wallet_sell_max, payment_wallet_sell_rate_type, payment_wallet_sell_fee) VALUES
  ('00000000-0000-0000-0000-00000000aa01', 'ADC', 'ADC', 1, 1, 0, 0, 1e9, 1e9, 'RateType.FEE', 0), ('00000000-0000-0000-0000-00000000aa02', 'NGN', 'Naira', 0.72, 0.72, 100, 100, 1e9, 1e9, 'RateType.PERCENT', 1.4);
INSERT INTO payment_method_table (payment_method_id, payment_wallet_id, payment_method_checker, payment_method_identity) VALUES
  ('00000000-0000-0000-0000-00000000ab01', '00000000-0000-0000-0000-00000000aa01', 'PaymentMethod.academix_coin', '{"en":"Coins"}'), ('00000000-0000-0000-0000-00000000ab02', '00000000-0000-0000-0000-00000000aa02', 'PaymentMethod.bank_transfer', '{"en":"Bank account"}');
INSERT INTO payment_details_table (payment_details_id, phone, fullname, bank_name, account_number) VALUES
  ('00000000-0000-0000-0000-00000000ac01', '1', 'PLAYER1 TEST', 'Wema Bank', '0123450273'), ('00000000-0000-0000-0000-00000000ac02', '2', 'SOMEONE ELSE', 'Other Bank', '9999999999');
INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id, payment_details_id) VALUES
  ('00000000-0000-0000-0000-00000000ad01', pg_temp.u(1), '00000000-0000-0000-0000-00000000ab01', NULL), ('00000000-0000-0000-0000-00000000ad02', pg_temp.u(1), '00000000-0000-0000-0000-00000000ab02', '00000000-0000-0000-0000-00000000ac01');
INSERT INTO personal.users_balance_table (users_id, users_balance_amount) VALUES (pg_temp.u(1), 2000) ON CONFLICT (users_id) DO UPDATE SET users_balance_amount = 2000;
SET session_replication_role = origin;
DO $t$
DECLARE r jsonb; v_ref text; v_id uuid; b numeric;
BEGIN
  PERFORM pg_temp.as_user(1);
  FOR i IN 1..2 LOOP
    r := handle_user_payment(pg_temp.u(1), '00000000-0000-0000-0000-00000000ad01', '00000000-0000-0000-0000-00000000ad02', 1000, 'TransactionType.withdraw', 'en', 'ng', 'm', '30', 's');
    ASSERT r ->> 'status' = 'Payment.success', 'withdrawal ' || i || ': ' || r::text;
    v_id := (r #>> '{transaction_details,transaction_id}')::uuid; v_ref := r #>> '{transaction_details,transaction_sender_reference}';
    ASSERT (r #>> '{transaction_details,transaction_fee}')::numeric = 10.08, 'the fee: ' || (r #>> '{transaction_details,transaction_fee}');
    SELECT users_balance_amount INTO b FROM personal.users_balance_table WHERE users_id = pg_temp.u(1);
    ASSERT b = 2000 - 730.08, 'the coins and the fee leave: ' || b;
    ASSERT b = (SELECT users_balance_new_amount FROM transaction_table WHERE transaction_id = v_id), 'as the payment said they would';
    IF i = 1 THEN
      PERFORM update_user_payment('transfer', 1000, 'NGN', 'FAILED', (SELECT transaction_receiver_reference FROM transaction_table WHERE transaction_id = v_id));
      SELECT users_balance_amount INTO b FROM personal.users_balance_table WHERE users_id = pg_temp.u(1);
      ASSERT b = 2000, 'and all of it comes back when the bank says no: ' || b;
    END IF;
  END LOOP;
  -- The books: what left the person's coins is what the coin wallet paid out, and the fee is said once.
  UPDATE transaction_table SET transaction_receiver_status = 'TransactionStatus.success', transaction_sender_status = 'TransactionStatus.success' WHERE transaction_id = v_id;
  ASSERT (SELECT sum(principal_amount) FROM wallet_ledger_table WHERE transaction_id = v_id AND currency = 'ADC') = -730.08, 'the books: ' || (SELECT coalesce(string_agg(transaction_type || ' ' || currency || ' ' || principal_amount, ', '), 'none') FROM wallet_ledger_table WHERE transaction_id = v_id);
  SELECT users_balance_amount INTO b FROM personal.users_balance_table WHERE users_id = pg_temp.u(1);
  ASSERT b = 2000 - 730.08, 'success takes nothing more: ' || b;
  -- The money check knows the fee: it finds nothing about this person but the 2,000 the test handed them.
  ASSERT (SELECT measure FROM _money_found() WHERE kind = 'balance' AND ref = pg_temp.u(1)::text) = 2000, 'the money check: ' || coalesce((SELECT facts::text FROM _money_found() WHERE kind = 'balance' AND ref = pg_temp.u(1)::text), 'nothing');
  -- One payment read by id says which account it went to, and only to its owner.
  r := fetch_user_transaction_by_id(p_locale => 'en', p_transaction_id => v_id);
  ASSERT r #>> '{payment_profile_receiver_details,users_details,payment_details,account_number}' = '0123450273', 'the account: ' || coalesce(r #>> '{payment_profile_receiver_details,users_details,payment_details}', 'none');
  PERFORM pg_temp.as_user(3);
  ASSERT fetch_user_transaction_by_id(p_locale => 'en', p_transaction_id => v_id) IS NULL, 'a stranger reads nothing';
END $t$;
