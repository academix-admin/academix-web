-- The made-up people have no logins here, so the links to them are not checked in this test.
SET LOCAL session_replication_role = replica;
DO $t$
DECLARE r jsonb; g jsonb; n int; me uuid := pg_temp.u(1); q uuid := gen_random_uuid(); fq uuid; i int; a int; b int; was text; k text;
BEGIN
  -- a visitor gets nothing
  PERFORM set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-000000000001","role":"authenticated","is_anonymous":true}', true);
  IF goals_mine()->>'status' <> 'Goals.sign_in' OR goal_collect()->>'status' <> 'Goals.sign_in' THEN RAISE EXCEPTION 'a guest was let in'; END IF;
  PERFORM pg_temp.as_user(1);
  r := goals_mine('en');
  IF r->>'status' <> 'Goals.ok' OR (r->>'stars')::int <> 0 THEN RAISE EXCEPTION 'first look: %', r; END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(r->'goals') x WHERE x->>'kind' = 'day'; IF n <> 4 THEN RAISE EXCEPTION 'today has %', n; END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(r->'goals') x WHERE x->>'kind' = 'week'; IF n <> 3 THEN RAISE EXCEPTION 'this week has %', n; END IF;
  SELECT count(*) INTO n FROM jsonb_array_elements(r->'goals') x WHERE x->>'kind' = 'start'; IF n <> 7 THEN RAISE EXCEPTION 'first steps has %', n; END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(r->'goals') x WHERE (x->>'secret')::boolean AND (x->>'title' IS NOT NULL OR x->>'line' IS NOT NULL OR x->>'picture' <> 'secret')) THEN RAISE EXCEPTION 'a secret is told'; END IF;
  IF goal_collect()->>'status' <> 'Goals.nothing' THEN RAISE EXCEPTION 'stars for nothing'; END IF;

  -- somebody else's quiz of 5, played to the end with every answer right; and two right answers in the feed
  INSERT INTO share_quiz_table (share_quiz_id, share_quiz_code, share_quiz_owner, share_quiz_title) VALUES (q, 'GOALTEST', pg_temp.u(2), 'Rivers');
  INSERT INTO share_attempt_table (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_correct, share_attempt_done)
  SELECT q, me, 'Player1', false, array_agg(gen_random_uuid()), 5, now() FROM generate_series(1, 5);
  INSERT INTO feed_quiz_table (share_quiz_id, feed_topic, locale, scene, beat, maker) VALUES (q, 'world', 'en', 'world', 'calm', pg_temp.u(2));
  IF (_goal_facts(me, NULL)->>'topics')::int <> 1 THEN RAISE EXCEPTION 'a whole quiz did not count its topic'; END IF;
  r := goals_mine('fr');
  SELECT x INTO g FROM jsonb_array_elements(r->'goals') x WHERE x->>'key' = 'b_perfect';
  IF (g->>'have')::int <> 1 OR (g->>'reached')::int <> 1 OR (g->>'got')::int <> 0 OR g->>'title' <> 'Sans faute' THEN RAISE EXCEPTION 'perfect: %', g; END IF;
  SELECT x INTO g FROM jsonb_array_elements(r->'goals') x WHERE x->>'key' = 's_round'; IF (g->>'reached')::int <> 1 THEN RAISE EXCEPTION 'round: %', g; END IF;

  -- one goal, then twice, then the rest
  r := goal_collect('s_round'); IF (r->>'added')::int <> 20 OR (r->>'stars')::int <> 20 THEN RAISE EXCEPTION 'collect one: %', r; END IF;
  r := goal_collect('s_round'); IF r->>'status' <> 'Goals.nothing' OR (r->>'stars')::int <> 20 THEN RAISE EXCEPTION 'collected twice: %', r; END IF;
  IF goal_collect('no such goal')->>'status' <> 'Goals.nothing' THEN RAISE EXCEPTION 'an unknown goal paid'; END IF;
END $t$;
DO $t$
DECLARE r jsonb; me uuid := pg_temp.u(1); a int;
BEGIN
  r := goal_collect(); a := (r->>'stars')::int; IF a <= 20 OR NOT r->'keys' ? 'b_perfect' OR NOT r->'keys' ? 's_answer' THEN RAISE EXCEPTION 'collect the rest: %', r; END IF;
  IF (SELECT sum(stars) FROM goal_done_table WHERE users_id = me) <> a THEN RAISE EXCEPTION 'the sum is wrong'; END IF;
END $t$;
DO $t$
DECLARE r jsonb; g jsonb; me uuid := pg_temp.u(1);
BEGIN
  -- a quiz of my own never counts as one played; what I made does
  INSERT INTO share_quiz_table (share_quiz_id, share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_plays) VALUES (pg_temp.u(9), 'GOALMINE', me, 'Mine', 120);
  INSERT INTO share_attempt_table (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_correct, share_attempt_done)
  SELECT pg_temp.u(9), me, 'Player1', false, array_agg(gen_random_uuid()), 5, now() FROM generate_series(1, 5);
  r := goals_mine('en');
  SELECT x INTO g FROM jsonb_array_elements(r->'goals') x WHERE x->>'key' = 'b_rounds'; IF (g->>'have')::int <> 1 THEN RAISE EXCEPTION 'my own quiz counted: %', g; END IF;
  SELECT x INTO g FROM jsonb_array_elements(r->'goals') x WHERE x->>'key' = 'b_plays'; IF (g->>'have')::int <> 120 OR (g->>'reached')::int <> 2 THEN RAISE EXCEPTION 'plays: %', g; END IF;
END $t$;
DO $t$
DECLARE r jsonb;
BEGIN
  -- two medals at once: bronze and silver together
  r := goal_collect('b_plays'); IF (r->>'added')::int <> 70 THEN RAISE EXCEPTION 'two medals: %', r; END IF;
  -- paid games shut: their medals go; a person under 18 never sees them
  UPDATE users_table SET users_dob = (current_date - interval '15 years')::date::text WHERE users_id = pg_temp.u(3);
  PERFORM pg_temp.as_user(3);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(goals_mine()->'goals') x WHERE x->>'go' = 'games') THEN RAISE EXCEPTION 'paid games shown under 18'; END IF;
END $t$;
DO $t$
DECLARE bad int;
BEGIN
  -- the turning: over 60 days, never the same mission two days running
  SELECT count(*) INTO bad FROM (SELECT x.slot, x.day % x.many AS i, lag(x.day % x.many) OVER (PARTITION BY x.slot ORDER BY x.day) AS was FROM (SELECT s.slot, s.many, y AS day FROM (SELECT slot, count(*)::int AS many FROM goal_table WHERE kind = 'day' AND slot < 4 GROUP BY slot) s, generate_series(1, 60) y) x) z WHERE i = was;
  IF bad > 0 THEN RAISE EXCEPTION '% repeats', bad; END IF;
  -- closed to everyone but through the two functions
  IF has_table_privilege('authenticated', 'goal_done_table', 'SELECT') OR has_table_privilege('anon', 'goal_table', 'SELECT') OR has_function_privilege('authenticated', '_goals_now(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'goal_collect(text)', 'EXECUTE') OR NOT has_function_privilege('authenticated', 'goals_mine(text)', 'EXECUTE') THEN RAISE EXCEPTION 'doors'; END IF;
END $t$;
