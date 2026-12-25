-- Players 1 to 4 (seed.sql). Player 2 was invited by player 1.
DO $t$
DECLARE r jsonb; v_starter uuid; v_pool uuid; n int; paid numeric; s2 uuid := gen_random_uuid();
BEGIN
  -- The made-up players point at languages the seed does not have (rolled back with the test).
  ALTER TABLE users_table DROP CONSTRAINT users_table_language_id_fkey;
  SELECT challenge_id INTO v_starter FROM challenge_table WHERE challenge_identity->>'en' = 'STARTER' AND challenge_price = 200 AND NOT challenge_visible;
  ASSERT v_starter IS NOT NULL, 'STARTER is there, hidden';
  UPDATE users_table SET users_referred_id = pg_temp.u(1) WHERE users_id = pg_temp.u(2);
  INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;

  -- Off: nothing changes for anyone.
  PERFORM pg_temp.as_user(1);
  ASSERT first_game_offer()->>'status' = 'First.none' AND first_game_claim()->>'status' = 'First.none', 'off by default';
  ASSERT (_invite_rules()->>'first_quiz_each')::int = 50 AND (_invite_rules()->>'first_quiz_friend')::int = 50, 'invites as before';

  UPDATE platform_config_table SET config_value = 'on' WHERE config_key = 'first_game';
  ASSERT (_invite_rules()->>'first_quiz_each')::int = 100 AND (_invite_rules()->>'first_quiz_friend')::int = 0, 'invites with it on';
  ASSERT first_game_offer()->>'status' = 'First.later', 'an empty pot gives nothing';
  PERFORM _treasury_post('fund', 1000, 'owner', NULL, NULL, NULL, 'test', 'promo');

  -- Came alone: half. Once.
  r := first_game_claim();
  ASSERT r->>'status' = 'First.given' AND r->>'kind' = 'half' AND (r->>'amount')::int = 100, 'half: ' || r::text;
  ASSERT (SELECT sum(remaining) FROM _play_credit_lots(pg_temp.u(1)) WHERE live) = 100, 'it is ordinary play credit';
  ASSERT first_game_claim()->>'status' = 'First.none', 'once each';
  ASSERT (SELECT balance FROM credit_pot_table WHERE pot = 'promo') = 900, 'paid by the pot';

  -- Invited: free, unless it is the same phone number, or the same device as someone who had it.
  PERFORM pg_temp.as_user(2);
  r := first_game_offer(); ASSERT r->>'kind' = 'free' AND (r->>'amount')::int = 200, 'free: ' || r::text;
  UPDATE first_game_table SET phone = (SELECT regexp_replace(users_phone, '\D', '', 'g') FROM users_table WHERE users_id = pg_temp.u(2));
  ASSERT first_game_offer()->>'status' = 'First.none', 'one per phone number';
  UPDATE first_game_table SET phone = '1', ip = '10.0.0.9', user_agent = 'UA';
  INSERT INTO auth.sessions (id, user_id, ip, user_agent) VALUES (s2, pg_temp.u(2), '10.0.0.9', 'UA');
  PERFORM set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.u(2), 'role', 'authenticated', 'session_id', s2)::text, true);
  ASSERT first_game_offer()->>'kind' = 'half', 'the same device: half';
  UPDATE auth.sessions SET ip = '10.0.0.10' WHERE id = s2;
  UPDATE platform_config_table SET config_value = '1' WHERE config_key = 'first_game_daily';
  ASSERT first_game_claim()->>'status' = 'First.later', 'the daily number holds';
  UPDATE platform_config_table SET config_value = '30' WHERE config_key = 'first_game_daily';
  ASSERT first_game_claim()->>'amount' = '200', 'free, claimed';
  ASSERT (SELECT user_agent = 'UA' AND ip = '10.0.0.10' FROM first_game_table WHERE users_id = pg_temp.u(2)), 'the device is kept';

  -- Not for under 18s, people with no phone number, or people who already play.
  PERFORM pg_temp.as_user(3);
  UPDATE users_table SET users_dob = (now() - interval '15 years')::date::text WHERE users_id = pg_temp.u(3);
  ASSERT first_game_offer()->>'status' = 'First.none', 'adults only';
  UPDATE users_table SET users_dob = '1995-01-01', users_phone = '' WHERE users_id = pg_temp.u(3);
  ASSERT first_game_offer()->>'status' = 'First.phone_needed', 'a phone number first';
  UPDATE users_table SET users_phone = '+2348000000003' WHERE users_id = pg_temp.u(3);
  ASSERT first_game_offer()->>'status' = 'First.ok', 'then yes';
  SET LOCAL session_replication_role = replica;
  INSERT INTO pools_members_table (users_id, pools_id) VALUES (pg_temp.u(3), '00000000-0000-0000-0000-0000000000b1');
  SET LOCAL session_replication_role = origin;
  ASSERT first_game_offer()->>'status' = 'First.none', 'not for someone who has played';
  ASSERT first_game_report()->>'status' = 'First.not_allowed', 'the report is for administrators';

  -- Not used in time: the money goes back.
  UPDATE redeem_code_table SET redeem_code_expires = now() - interval '1 minute' WHERE users_id = pg_temp.u(1) AND redeem_code_source = 'FIRST';
  PERFORM _treasury_expire();
  ASSERT (SELECT balance FROM credit_pot_table WHERE pot = 'promo') = 800, 'the unused 100 is back in the pot';

  -- The report: of those who had it 14 days ago and played, how many then paid themselves.
  UPDATE first_game_table SET claimed_at = now() - interval '20 days';
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);
  ASSERT first_game_report()->'groups'->'free'->>'people' = '1' AND first_game_report()->'groups'->'free'->>'played' = '0', 'report: ' || first_game_report()::text;

  -- The real prize function, STARTER, at sizes where the number of winners changes: never more than the entries bring.
  SET LOCAL session_replication_role = replica;
  FOREACH n IN ARRAY ARRAY[6, 7, 8, 9, 10, 11, 14, 17, 21, 30, 101] LOOP
    v_pool := gen_random_uuid();
    INSERT INTO pools_table (pools_id, topics_id, challenge_id, pools_status, pools_ranked_at) VALUES (v_pool, '00000000-0000-0000-0000-0000000000f1', v_starter, 'Pools.closed', clock_timestamp());
    INSERT INTO pools_members_table (users_id, pools_id, pools_members_rank) SELECT gen_random_uuid(), v_pool, i FROM generate_series(1, n) i;
    PERFORM reward_pool_quiz(v_pool);
    SELECT sum(pools_members_price) INTO paid FROM pools_members_table WHERE pools_id = v_pool;
    ASSERT paid > 0 AND paid <= (SELECT pools_total_amount - pools_dev_charge + 0.01 FROM pools_table WHERE pools_id = v_pool), n || ' players: ' || paid;
    ASSERT (SELECT pools_members_price FROM pools_members_table WHERE pools_id = v_pool AND pools_members_rank = 1) = 400, 'first prize';
  END LOOP;

  -- An invite pays when the friend plays with their own coins, not with credit. (Player 1 made a minor: no cash share to set up.)
  UPDATE users_table SET users_dob = (now() - interval '15 years')::date::text WHERE users_id = pg_temp.u(1);
  PERFORM _treasury_post('fund', 1000, 'owner', NULL, NULL, NULL, 'test', 'invite');
  v_pool := gen_random_uuid();
  INSERT INTO pools_table (pools_id, topics_id, challenge_id, pools_status, pools_paid_at, pools_dev_charge) VALUES (v_pool, '00000000-0000-0000-0000-0000000000f1', v_starter, 'Pools.closed', clock_timestamp(), 240);
  INSERT INTO pools_members_table (users_id, pools_id, redeemable_id) VALUES (pg_temp.u(2), v_pool, gen_random_uuid());
  SET LOCAL session_replication_role = origin;
  PERFORM apply_invite_progress(v_pool);
  ASSERT NOT EXISTS (SELECT 1 FROM invite_bonus_table WHERE friend = pg_temp.u(2)), 'a free game does not pay the inviter';
  SET LOCAL session_replication_role = replica;
  UPDATE pools_members_table SET redeemable_id = NULL, transaction_id = gen_random_uuid() WHERE pools_id = v_pool;
  SET LOCAL session_replication_role = origin;
  PERFORM apply_invite_progress(v_pool); PERFORM apply_invite_progress(v_pool);
  ASSERT (SELECT array_agg(beneficiary || ':' || amount::int) FROM invite_bonus_table WHERE friend = pg_temp.u(2)) = ARRAY[pg_temp.u(1) || ':100'], 'the inviter gets 100, once';
END $t$;
