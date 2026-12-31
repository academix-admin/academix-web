-- Player 1 (2,000 coins) tries, as make_payment would ask for them, to take money that is not theirs. Player 2 has 5,000. ad09 is the house.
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
INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id, payment_profile_receiver) VALUES
  ('00000000-0000-0000-0000-00000000ad03', pg_temp.u(2), '00000000-0000-0000-0000-00000000ab01', false), ('00000000-0000-0000-0000-00000000ad09', NULL, '00000000-0000-0000-0000-00000000ab01', true);
INSERT INTO personal.users_balance_table (users_id, users_balance_amount) VALUES (pg_temp.u(2), 5000) ON CONFLICT (users_id) DO UPDATE SET users_balance_amount = 5000;
SET session_replication_role = origin;
DO $t$
DECLARE r jsonb; x record; b1 numeric; b2 numeric;
  mine uuid := '00000000-0000-0000-0000-00000000ad01'; bank uuid := '00000000-0000-0000-0000-00000000ad02'; theirs uuid := '00000000-0000-0000-0000-00000000ad03'; house uuid := '00000000-0000-0000-0000-00000000ad09';
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true), set_config('request.path', '/rpc/handle_user_payment', true);
  FOR x IN SELECT * FROM (VALUES
    ('a prize from the house', 'participation', house, mine, 1000::numeric), ('a prize from themselves', 'participation', mine, mine, 1000), ('an entry', 'quiz', mine, house, 100),
    ('a withdrawal from somebody else', 'withdraw', theirs, bank, 1000), ('a withdrawal from the house', 'withdraw', house, bank, 1000),
    ('money in to somebody else', 'top_up', bank, theirs, 1000), ('money in to the house', 'buy_in', bank, house, 1000),
    ('not a number', 'withdraw', mine, bank, 'NaN'), ('endless', 'withdraw', mine, bank, 'Infinity'), ('nothing', 'withdraw', mine, bank, NULL), ('less than nothing', 'withdraw', mine, bank, -5), ('not a number, in', 'top_up', bank, mine, 'NaN')) v(what, kind, s, t, n)
  LOOP
    r := handle_user_payment(pg_temp.u(1), x.s, x.t, x.n, 'TransactionType.' || x.kind, 'en', 'ng', 'm', '30', 's');
    ASSERT r ->> 'status' IN ('Payment.not_allowed', 'Payment.invalid_amount'), x.what || ' went through: ' || (r ->> 'status');
  END LOOP;
  SELECT max(users_balance_amount) FILTER (WHERE users_id = pg_temp.u(1)), max(users_balance_amount) FILTER (WHERE users_id = pg_temp.u(2)) INTO b1, b2 FROM personal.users_balance_table;
  ASSERT b1 = 2000 AND b2 = 5000 AND NOT EXISTS (SELECT 1 FROM transaction_table), 'nothing moved: ' || b1 || ', ' || b2;
  -- What the website and the app do still works.
  r := handle_user_payment(pg_temp.u(1), bank, mine, 1000, 'TransactionType.top_up', 'en', 'ng', 'm', '30', 's'); ASSERT r ->> 'status' = 'Payment.success', 'money in: ' || r::text;
  r := handle_user_payment(pg_temp.u(1), mine, bank, 1000, 'TransactionType.withdraw', 'en', 'ng', 'm', '30', 's'); ASSERT r ->> 'status' = 'Payment.success', 'money out: ' || r::text;
  -- And what our own functions do, inside other calls.
  PERFORM set_config('request.path', '/rpc/update_pool_status', true);
  r := handle_user_payment(pg_temp.u(1), house, mine, 300, 'TransactionType.participation', 'en', '', '', '', ''); ASSERT r ->> 'status' = 'Payment.success', 'a prize: ' || r::text;
  r := handle_user_payment(pg_temp.u(1), mine, house, 200, 'TransactionType.quiz', 'en', '', '', '', ''); ASSERT r ->> 'status' = 'Payment.success', 'an entry: ' || r::text;
END $t$;
