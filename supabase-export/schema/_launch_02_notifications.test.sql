SELECT pg_temp.as_user(1);
DO $t$
DECLARE l jsonb; v_tx uuid := gen_random_uuid(); v_pp uuid := gen_random_uuid(); v_from uuid := gen_random_uuid(); n int; v_pool uuid := '00000000-0000-0000-0000-0000000000b1';
BEGIN
  ASSERT notification_unread() = 0, 'starts empty';
  -- a finished game tells every player once, with place and prize
  SET LOCAL session_replication_role = replica;
  INSERT INTO pools_members_table (users_id, pools_id, pools_members_rank, pools_members_price) VALUES (pg_temp.u(1), v_pool, 1, 2100), (pg_temp.u(2), v_pool, 2, 0);
  INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES (v_pp, pg_temp.u(1), gen_random_uuid()), (v_from, pg_temp.u(4), gen_random_uuid());
  INSERT INTO transaction_table (transaction_id, transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
  VALUES (v_tx, 1000, 1, v_from, v_pp, 'TransactionType.top_up', 978.5, 21.5, 1, 0, 978.5);
  SET LOCAL session_replication_role = origin;
  UPDATE pools_table SET pools_completed_at = now()::text WHERE pools_id = v_pool;
  UPDATE pools_table SET pools_completed_at = NULL WHERE pools_id = v_pool;
  UPDATE pools_table SET pools_completed_at = now()::text WHERE pools_id = v_pool;
  SELECT count(*) INTO n FROM notification_table WHERE kind = 'game_result';
  ASSERT n = 2, 'one result each, told once: ' || n;
  l := notification_list('fr');
  ASSERT l->'items'->0->'facts'->>'topic' = 'Histoire du Nigeria', 'in the reader''s language: ' || l::text;
  ASSERT (l->'items'->0->'facts'->>'won')::int = 2100, 'with the prize';
  -- a top up that settles; not one that is still pending
  UPDATE transaction_table SET transaction_updated_at = now() WHERE transaction_id = v_tx;
  ASSERT NOT EXISTS (SELECT 1 FROM notification_table WHERE kind = 'top_up'), 'pending says nothing';
  ALTER TABLE transaction_table DISABLE TRIGGER detect_user_transaction_to_update_balance;
  UPDATE transaction_table SET transaction_receiver_status = 'TransactionStatus.success' WHERE transaction_id = v_tx;
  ASSERT (SELECT facts->>'ok' = 'true' AND (facts->>'amount')::numeric = 978.5 FROM notification_table WHERE kind = 'top_up' AND users_id = pg_temp.u(1)), 'a settled top up';
  -- friends
  INSERT INTO friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source) VALUES (pg_temp.u(1), pg_temp.u(2), pg_temp.u(2), 'pending', 'request');
  ASSERT (SELECT facts->>'name' = 'Player2 Test' FROM notification_table WHERE kind = 'friend_request' AND users_id = pg_temp.u(1)), 'the person asked is told who asks';
  UPDATE friend_table SET friend_status = 'active' WHERE friend_low = pg_temp.u(1);
  ASSERT EXISTS (SELECT 1 FROM notification_table WHERE kind = 'friend_accepted' AND users_id = pg_temp.u(2)), 'the asker hears yes';
  INSERT INTO friend_table (friend_low, friend_high, friend_requested_by, friend_status, friend_source) VALUES (pg_temp.u(1), pg_temp.u(3), pg_temp.u(3), 'active', 'referral');
  ASSERT EXISTS (SELECT 1 FROM notification_table WHERE kind = 'friend_joined' AND users_id = pg_temp.u(1)), 'the inviter hears a friend joined';
  -- a failure in a notice never stops the event
  ALTER TABLE notification_table ADD CONSTRAINT broken CHECK (kind <> 'game_cancelled') NOT VALID;
  UPDATE pools_table SET pools_job = 'PoolJob.cancelled' WHERE pools_id = '00000000-0000-0000-0000-0000000000b2';
  ASSERT (SELECT pools_job FROM pools_table WHERE pools_id = '00000000-0000-0000-0000-0000000000b2') = 'PoolJob.cancelled', 'the game still cancels';
  -- reading, paging, and only your own
  ASSERT notification_unread() = 4, 'four unread for player 1: ' || notification_unread();
  UPDATE notification_table SET created_at = created_at + (CASE kind WHEN 'friend_joined' THEN 3 WHEN 'friend_request' THEN 2 WHEN 'top_up' THEN 1 ELSE 0 END) * interval '1 second';
  l := notification_list('en', NULL, 3);
  ASSERT jsonb_array_length(l->'items') = 3 AND l->'items'->0->>'kind' = 'friend_joined', 'newest first';
  l := notification_list('en', l->'next', 3);
  ASSERT jsonb_array_length(l->'items') = 1 AND l->'items'->0->>'kind' = 'game_result' AND l->>'next' IS NULL, 'then the rest: ' || l::text;
  ASSERT notification_read((SELECT max(created_at) - interval '1 second' FROM notification_table WHERE users_id = pg_temp.u(1))) = 1, 'one that landed meanwhile stays unread';
  ASSERT (SELECT count(*) FROM notification_table WHERE users_id = pg_temp.u(2) AND read_at IS NULL) = 2, 'nobody else''s are touched';
  ASSERT NOT has_table_privilege('authenticated', 'public.notification_table', 'SELECT') AND NOT has_function_privilege('authenticated', 'public._notify(uuid,text,text,jsonb)', 'EXECUTE'), 'closed to the apps except through the functions';
END $t$;
