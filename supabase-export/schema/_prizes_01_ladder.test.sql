DO $t$
DECLARE c record; n int; z numeric[]; was numeric[]; keep numeric; i int; p uuid := gen_random_uuid(); old uuid := gen_random_uuid(); q uuid; E1 uuid := '00000000-0000-0000-0000-0000000000e1'; T uuid := '00000000-0000-0000-0000-0000000000f1'; x jsonb;
BEGIN
  SET LOCAL session_replication_role = replica;
  -- Every game we have, at sizes from the smallest to the largest.
  FOR c IN SELECT * FROM (VALUES (700, 30, 6, 1000), (980, 35, 10, 300), (980, 50, 20, 500), (1200, 55, 20, 200), (1200, 70, 30, 100), (1400, 75, 30, 50)) v(price, part, least, most) LOOP
    was := NULL;
    FOREACH n IN ARRAY (SELECT array_agg(s ORDER BY s) FROM (SELECT DISTINCT least(c.most, s) s FROM (SELECT generate_series(c.least, 60) UNION SELECT generate_series(60, 1000, 47) UNION SELECT c.most) a(s) WHERE s >= c.least) b) LOOP
      keep := CASE n WHEN 6 THEN 10 WHEN 7 THEN 13 WHEN 8 THEN 16 WHEN 9 THEN 18 ELSE 20 END;
      SELECT array_agg(amount ORDER BY place) INTO z FROM _prize_ladder(n, c.price, c.part, keep);
      IF (SELECT sum(a) FROM unnest(z) a) > n * c.price * (1 - keep / 100) THEN RAISE EXCEPTION 'TEST % players at % pay out more than came in', n, c.price; END IF;
      IF (SELECT sum(a) FROM unnest(z) a) < n * c.price * (1 - keep / 100) - n THEN RAISE EXCEPTION 'TEST % players at %: too much left over', n, c.price; END IF;
      IF z[n] < c.price * 0.1 THEN RAISE EXCEPTION 'TEST the last of % at % gets %', n, c.price, z[n]; END IF;
      FOR i IN 2..n LOOP IF z[i] > z[i - 1] OR (n <= 60 AND z[i] = z[i - 1]) THEN RAISE EXCEPTION 'TEST place % of % at % wins as much as the one above', i, n, c.price; END IF; END LOOP;
      IF was IS NOT NULL AND z[1] < was[1] - 1 THEN RAISE EXCEPTION 'TEST more players, a smaller first prize: % at %: % after %', n, c.price, z[1], was[1]; END IF;
      was := z;
    END LOOP;
  END LOOP;

  -- A list shows the least the three can be; a duel is as it was. The way back knows what they were.
  SELECT * INTO c FROM challenge_table WHERE challenge_id = E1;
  IF c.challenge_ladder <> 30 OR c.challenge_prizes_before <> '{"top":50,"mid":30,"bot":20}' OR c.challenge_top_share NOT BETWEEN 1150 AND 1200 OR c.challenge_mid_share >= c.challenge_top_share OR c.challenge_bot_share >= c.challenge_mid_share THEN RAISE EXCEPTION 'TEST the list: %', to_jsonb(c); END IF;

  -- A real game of ten is paid by it; one made before is paid as promised.
  UPDATE challenge_table SET challenge_top_share = 1400, challenge_mid_share = 1200, challenge_bot_share = 1000 WHERE challenge_id = E1;
  INSERT INTO pools_table (pools_id, topics_id, challenge_id, pools_status, pools_ranked_at, pools_created_at) VALUES (p, T, E1, 'Pools.closed', now()::text, clock_timestamp()::text), (old, T, E1, 'Pools.closed', now()::text, (now() - interval '1 day')::text);
  FOR i IN 1..10 LOOP
    INSERT INTO pools_members_table SELECT * FROM jsonb_populate_record(NULL::pools_members_table, (SELECT coalesce(jsonb_object_agg(column_name, CASE WHEN data_type IN ('text') THEN '""'::jsonb WHEN data_type IN ('bigint','integer','numeric') THEN '0' WHEN data_type = 'boolean' THEN 'false' ELSE 'null' END), '{}') FROM information_schema.columns WHERE table_name = 'pools_members_table' AND is_nullable = 'NO')
      || jsonb_build_object('pools_members_id', gen_random_uuid(), 'pools_id', p, 'users_id', gen_random_uuid(), 'pools_members_rank', i));
  END LOOP;
  INSERT INTO pools_members_table SELECT * FROM jsonb_populate_recordset(NULL::pools_members_table, (SELECT jsonb_agg(to_jsonb(m) || jsonb_build_object('pools_members_id', gen_random_uuid(), 'pools_id', old)) FROM pools_members_table m WHERE m.pools_id = p));
  PERFORM reward_pool_quiz(p); PERFORM reward_pool_quiz(old);
  SELECT array_agg(pools_members_price ORDER BY pools_members_rank) INTO z FROM pools_members_table WHERE pools_id = p;
  IF z[1] NOT BETWEEN 1200 AND 1260 OR z[2] >= z[1] OR z[10] < 70 OR (SELECT sum(a) FROM unnest(z) a) NOT BETWEEN 5590 AND 5600 THEN RAISE EXCEPTION 'TEST the game paid %', z; END IF;
  SELECT array_agg(pools_members_price ORDER BY pools_members_rank) INTO z FROM pools_members_table WHERE pools_id = old;
  IF z[1] <> 1400 OR z[2] <> 1200 OR z[3] <> 1000 THEN RAISE EXCEPTION 'TEST a game from before was paid %', z; END IF;

  -- The writer (user 4, a creator's 12%) and the checker (user 2, two thirds of 13%), of what was kept: 1,400 less 10 questions x 4 = 1,360, over 10.
  UPDATE challenge_table SET challenge_creator_share = 2, challenge_reviewer_share = 2 WHERE challenge_id = E1;
  CREATE OR REPLACE FUNCTION public.create_or_get_academix_profile(p_target_user uuid DEFAULT NULL::uuid, p_locale text DEFAULT NULL::text) RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''payment_profile_id'', gen_random_uuid())';
  CREATE OR REPLACE FUNCTION public.create_or_get_wallet_profile(p_user_id uuid, p_locale text, p_country text, p_gender text, p_age text) RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''payment_profile_id'', gen_random_uuid())';
  CREATE OR REPLACE FUNCTION public.handle_user_payment(p_user_id uuid, p_sender_profile_id uuid, p_receiver_profile_id uuid, p_amount numeric, p_type text, p_locale text, p_country text, p_gender text, p_age text, p_payment_session_id text) RETURNS jsonb LANGUAGE sql AS 'SELECT jsonb_build_object(''status'', ''Payment.success'', ''transaction_details'', jsonb_build_object(''transaction_id'', gen_random_uuid()))';
  CREATE OR REPLACE FUNCTION public.get_user_fields(p_user_id uuid, p_fields text[], p_locale text DEFAULT 'en'::text, p_transform text[] DEFAULT NULL::text[], p_translate text[] DEFAULT NULL::text[]) RETURNS jsonb LANGUAGE sql AS $f$ SELECT jsonb_build_object('roles_tables', jsonb_build_object('roles_levels', CASE WHEN p_user_id = '00000000-0000-0000-0000-000000000002' THEN 'Roles.reviewer' ELSE 'Roles.creator' END)) $f$;
  UPDATE questions_table SET questions_created_by = jsonb_build_object('en', pg_temp.u(4)), questions_reviewed_by = jsonb_build_object('en', pg_temp.u(2)) WHERE topics_id = T;
  INSERT INTO pools_question_table (pools_id, questions_id, users_id) SELECT p, questions_id, pg_temp.u(3) FROM questions_table WHERE topics_id = T ORDER BY questions_id LIMIT 10;
  UPDATE pools_table SET pools_completed_at = now()::text, pools_members_paid = 5590 WHERE pools_id = p;
  PERFORM pay_pool_quiz(p); PERFORM pay_pool_quiz(p);
  SELECT jsonb_object_agg(right(users_id::text, 1), round(amount, 1)) INTO x FROM contributor_earning_table WHERE pools_id = p;
  IF x <> '{"4": 183.2, "2": 137.9}' THEN RAISE EXCEPTION 'TEST the makers got %', x; END IF;
  IF (SELECT pools_platform_kept FROM pools_table WHERE pools_id = p) NOT BETWEEN 1050 AND 1100 THEN RAISE EXCEPTION 'TEST kept %', (SELECT pools_platform_kept FROM pools_table WHERE pools_id = p); END IF;
  IF (SELECT max(v::numeric) FROM challenge_table, jsonb_each_text(challenge_maker_percent) e(k, v)) * (1 + 2 / 3.0) > 50 THEN RAISE EXCEPTION 'TEST the makers take most of it'; END IF;
  IF has_function_privilege('anon', '_prize_ladder(int, numeric, numeric, numeric)', 'execute') THEN RAISE EXCEPTION 'TEST open to everyone'; END IF;
END $t$;
