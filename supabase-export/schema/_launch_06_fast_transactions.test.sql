-- Players 1 and 2 each have a payment profile; player 3 is a stranger to both payments.
DO $t$
DECLARE a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); got text[];
BEGIN
  SET LOCAL session_replication_role = replica;
  INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES (a, pg_temp.u(1), gen_random_uuid()), (b, pg_temp.u(2), gen_random_uuid());
  INSERT INTO transaction_table (sort_created_id, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_sender_amount, transaction_receiver_amount,
      transaction_sender_rate, transaction_receiver_rate, transaction_fee, users_balance_old_amount, users_balance_new_amount)
    VALUES ('T1', a, b, 'TransactionType.one', 10, 10, 1, 1, 0, 0, 0), ('T2', b, a, 'TransactionType.two', 20, 20, 1, 1, 0, 0, 0),
           ('T3', a, a, 'TransactionType.three', 30, 30, 1, 1, 0, 0, 0), ('T4', b, b, 'TransactionType.four', 40, 40, 1, 1, 0, 0, 0);
  SET LOCAL session_replication_role = origin;

  PERFORM pg_temp.as_user(1);
  SELECT array_agg(x->>'sort_created_id') INTO got FROM fetch_user_transactions(p_locale => 'en', p_limit_by => 10) x;
  ASSERT got = '{T3,T2,T1}', 'sent, received and to myself, once each, newest first: ' || got::text;
  SELECT array_agg(x->>'sort_created_id') INTO got FROM fetch_user_transactions(p_locale => 'en', p_limit_by => 1, p_after_transactions => '{"sort_id":"T3","direction":"oldest"}') x;
  ASSERT got = '{T2}', 'the next page: ' || got::text;
  SELECT array_agg(x->>'sort_created_id') INTO got FROM fetch_user_transactions(p_locale => 'en', p_limit_by => 10, p_after_transactions => '{"sort_id":"T1","direction":"latest"}') x;
  ASSERT got = '{T2,T3}', 'newer ones, oldest first: ' || got::text;
  SELECT array_agg(x->>'sort_created_id') INTO got FROM fetch_user_transactions(p_locale => 'en', p_limit_by => 10, p_search_key => 'two') x;
  ASSERT got = '{T2}', 'search: ' || got::text;
  SELECT array_agg(x->>'sort_created_id') INTO got FROM fetch_user_transactions(p_user_id => pg_temp.u(2), p_locale => 'en', p_limit_by => 10) x;
  ASSERT got = '{T3,T2,T1}', 'asking for someone else still gives my own: ' || got::text;
  PERFORM pg_temp.as_user(3);
  ASSERT NOT EXISTS (SELECT 1 FROM fetch_user_transactions(p_locale => 'en', p_limit_by => 10)), 'a stranger sees nothing';
END $t$;
