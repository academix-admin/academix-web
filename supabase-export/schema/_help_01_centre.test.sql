-- Players 1-4 (dryrun/seed.sql). Player 4 is an administrator, player 3 becomes an agent.
SET session_replication_role = replica;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Admin"}', 9) ON CONFLICT DO NOTHING;
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(4);
INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES ('00000000-0000-0000-0000-0000000000b1', pg_temp.u(1), gen_random_uuid()), ('00000000-0000-0000-0000-0000000000b2', pg_temp.u(2), gen_random_uuid());
INSERT INTO transaction_table (transaction_id, transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount, sort_created_id)
SELECT ('00000000-0000-0000-0000-0000000000c' || i)::uuid, 500, 1, p, p, 'TransactionType.top_up', 500, 0, 1, 0, 0, 's' || i FROM (VALUES (1, '00000000-0000-0000-0000-0000000000b1'::uuid), (2, '00000000-0000-0000-0000-0000000000b2'::uuid)) x(i, p);
SET session_replication_role = origin;
DO $t$
DECLARE r jsonb; v uuid; w uuid; i int; pic text := pg_temp.u(1) || '/' || gen_random_uuid() || '.jpg'; pic2 text := pg_temp.u(2) || '/' || gen_random_uuid() || '.jpg'; ok boolean;
BEGIN
  -- Nothing is read directly; the desk is closed to players and visitors.
  ASSERT NOT EXISTS (SELECT 1 FROM unnest(ARRAY['tell_us_table', 'tell_us_line_table', 'help_agent_table', 'help_look_table', 'help_status_table', 'help_article_table', 'help_key_table']) t, unnest(ARRAY['anon', 'authenticated']) g WHERE has_table_privilege(g, 'public.' || t, 'SELECT, INSERT, UPDATE, DELETE')), 'a table is open';
  ASSERT (SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname ~ '^(tell_|help_)' AND has_function_privilege('anon', oid, 'EXECUTE')) = 2, 'visitors may only write and read what is public';
  ASSERT NOT has_function_privilege('authenticated', '_help_call(uuid)', 'EXECUTE') AND NOT has_function_privilege('authenticated', '_tell_last(uuid, boolean)', 'EXECUTE'), 'inside functions';

  -- A player writes. Only their own payment goes with it; it has a number.
  PERFORM pg_temp.as_user(1);
  r := tell_us('money', '  I added 500 and it is not here  ', '/main', '00000000-0000-0000-0000-0000000000c1', 'Chrome Android', 'fr'); ASSERT r ->> 'status' = 'Tell.sent' AND (r ->> 'no')::int >= 1001, r::text; v := (r ->> 'id')::uuid;
  ASSERT tell_thread(v) -> 'payment' ->> 'coins' = '500' AND (tell_thread(v) ->> 'mine')::boolean AND NOT tell_thread(v) ? 'device', tell_thread(v)::text;
  r := tell_us('money', 'Somebody else''s payment', '/main', '00000000-0000-0000-0000-0000000000c2'); ASSERT tell_thread((r ->> 'id')::uuid) -> 'payment' = 'null', 'a payment that is not theirs is not attached';
  ASSERT tell_us('money', 'abc') ->> 'status' = 'Tell.short' AND tell_us('money', repeat('a', 2001)) ->> 'status' = 'Tell.long' AND tell_us('other', 'hello there') ->> 'status' = 'Tell.bad', 'what cannot be sent';
  ASSERT tell_desk() ->> 'status' = 'Tell.not_allowed' AND tell_answer(v, 'me too') ->> 'status' = 'Tell.not_allowed' AND tell_take(v) ->> 'status' = 'Tell.not_allowed' AND help_person(v) ->> 'status' = 'Tell.not_allowed' AND help_agents() ->> 'status' = 'Tell.not_allowed'
     AND help_agent_save('player1') ->> 'status' = 'Tell.not_allowed' AND help_status_save('down', 'All down now', 'Tout est en panne') ->> 'status' = 'Tell.not_allowed' AND help_duty(true) ->> 'status' = 'Tell.not_allowed', 'only the team';
  ASSERT NOT (help_me() ->> 'agent')::boolean AND help_me() -> 'waiting' = 'null' AND help_me() -> 'last' ->> 'id' IS NOT NULL, help_me()::text;

  -- Pictures: into my own folder, sent once, and only mine; nobody else sees it.
  SET LOCAL ROLE authenticated;
  INSERT INTO storage.objects (bucket_id, name) VALUES ('help', pic);
  BEGIN INSERT INTO storage.objects (bucket_id, name) VALUES ('help', pic2); ok := true; EXCEPTION WHEN insufficient_privilege THEN ok := false; END; ASSERT NOT ok, 'into somebody else''s folder';
  RESET ROLE; INSERT INTO storage.objects (bucket_id, name) VALUES ('help', pic2); PERFORM pg_temp.as_user(1);
  UPDATE tell_us_table SET waits_at = now() - interval '1 hour' WHERE tell_id = v;
  ASSERT tell_us_more(v, '', pic2) ->> 'status' = 'Tell.picture' AND tell_us_more(v, '', 'x/none.jpg') ->> 'status' = 'Tell.picture' AND tell_us_more(v, '') ->> 'status' = 'Tell.short', 'not a picture of mine';
  ASSERT tell_us_more(v, '', pic) ->> 'status' = 'Tell.sent' AND tell_us_more(v, 'ok', pic) ->> 'status' = 'Tell.picture', 'my receipt, once';
  PERFORM pg_temp.as_user(2); SET LOCAL ROLE authenticated; ASSERT NOT EXISTS (SELECT 1 FROM storage.objects WHERE name = pic), 'another player sees no receipt'; RESET ROLE;
  ASSERT tell_thread(v) ->> 'status' = 'Tell.not_found' AND tell_us_more(v, 'not mine') ->> 'status' = 'Tell.not_found' AND tell_us_sorted(v) ->> 'status' = 'Tell.not_found' AND jsonb_array_length(tell_us_mine() -> 'items') = 0, 'somebody else''s message';

  -- A visitor: an email only if it is one, no picture, 5 a day from one address.
  PERFORM set_config('request.jwt.claims', '{"role": "anon"}', true); PERFORM set_config('request.headers', '{"cf-connecting-ip": "1.2.3.4"}', true); SET LOCAL ROLE anon;
  ASSERT tell_us('broken', 'The page is blank', '/play', NULL, '', 'en', 'nonsense') ->> 'status' = 'Tell.email' AND tell_us('broken', 'The page is blank', p_picture => pic2) ->> 'status' = 'Tell.picture', 'a bad email, a picture';
  FOR i IN 1..5 LOOP r := tell_us('broken', 'The page is blank', '/play', NULL, '', 'en', 'Ada@Example.com'); ASSERT r ->> 'status' = 'Tell.sent', r::text; END LOOP;
  w := (r ->> 'id')::uuid; ASSERT tell_us('broken', 'The page is blank') ->> 'status' = 'Tell.too_many', 'the sixth';
  ASSERT jsonb_array_length(help_public('fr') -> 'articles') >= 15 AND help_public('fr') -> 'articles' -> 0 ->> 'title' LIKE 'J’ai%' AND help_public() -> 'status' = '[]' AND help_public() -> 'minutes' = 'null', 'what everyone sees';
  RESET ROLE;

  -- With no agents the administrators hear of it, once an hour. An administrator chooses an agent.
  ASSERT (SELECT count(*) FROM notification_table WHERE kind = 'desk_waiting' AND users_id = pg_temp.u(4)) = 1, 'the administrator is told once';
  PERFORM pg_temp.as_user(3); ASSERT tell_desk() ->> 'status' = 'Tell.not_allowed', 'not yet an agent';
  PERFORM pg_temp.as_user(4); ASSERT help_agent_save('nobody') ->> 'status' = 'Tell.no_person' AND help_agent_save('@Player3', 'Nedu') ->> 'status' = 'Tell.ok', 'chosen';
  ASSERT help_status_save('slow', 'Withdrawals are slow today', 'Les retraits sont lents aujourd’hui') ->> 'status' = 'Tell.ok' AND help_status_save('slow', 'x', 'y') ->> 'status' = 'Tell.short', 'the state of the service';
  ASSERT help_public('fr') -> 'status' -> 0 ->> 'words' LIKE 'Les retraits%', 'in their language';
  PERFORM help_status_save(NULL, p_id => (help_public() -> 'status' -> 0 ->> 'id')::bigint); ASSERT help_public() -> 'status' -> 0 ->> 'ended' IS NOT NULL, 'over';

  -- The agent: the queue by who has waited longest, the account only once taken, every look written down.
  PERFORM pg_temp.as_user(3);
  ASSERT help_duty(true) ->> 'status' = 'Tell.ok', 'on duty'; ASSERT (help_public() -> 'team' -> 0 ->> 'on')::boolean AND help_public() -> 'team' -> 0 ->> 'name' = 'Nedu', 'on duty with a face';
  r := tell_desk(); ASSERT (r ->> 'waiting')::int = 7 AND r -> 'items' -> 0 ->> 'id' = v::text AND r ->> 'live' LIKE 'help-desk:%', r::text; -- writing twice kept the first place
  ASSERT help_person(v) ->> 'status' = 'Tell.take_first', 'take it first';
  ASSERT tell_take(v) ->> 'status' = 'Tell.ok', 'taken'; ASSERT tell_desk('mine') -> 'items' -> 0 ->> 'id' = v::text, 'taken';
  r := help_person(v); ASSERT r ->> 'email' = 'p1***@test.invalid' AND r ->> 'phone' LIKE '*** %' AND r -> 'balance' = 'null' AND jsonb_array_length(r -> 'payments') = 1, r::text;
  ASSERT (SELECT count(*) FROM help_look_table WHERE agent_id = pg_temp.u(3) AND users_id = pg_temp.u(1) AND tell_id = v) = 1, 'the look is written down';
  SET LOCAL ROLE authenticated; ASSERT EXISTS (SELECT 1 FROM storage.objects WHERE name = pic) AND NOT EXISTS (SELECT 1 FROM storage.objects WHERE name = pic2), 'the agent sees the receipt that was sent, and no other picture'; RESET ROLE;
  ASSERT tell_answer(v, 'Bank says it is on its way', p_note => true) ->> 'status' = 'Tell.ok' AND tell_answer(v, '') ->> 'status' = 'Tell.short', 'a note';
  ASSERT tell_desk() -> 'items' -> 0 ->> 'id' = v::text, 'a note answers nobody';
  UPDATE tell_us_table SET seen_at = now() - interval '1 minute' WHERE tell_id = v;   -- the whole test is one instant
  ASSERT tell_answer(v, 'Let me look at that for you') ->> 'status' = 'Tell.ok' AND tell_answer(v, 'It has arrived') ->> 'status' = 'Tell.ok', 'answered twice';
  ASSERT (tell_desk() ->> 'waiting')::int = 6 AND (tell_desk() ->> 'mine')::int = 1 AND tell_desk('open', NULL, '#' || (tell_thread(v) ->> 'no')) -> 'items' -> 0 ->> 'state' = 'asked' AND jsonb_array_length(tell_desk('open', NULL, '@player1') -> 'items') = 2, 'it waits for the person; found by number and by username';
  ASSERT (SELECT count(*) FROM notification_table WHERE kind = 'team_answer' AND users_id = pg_temp.u(1)) = 1, 'told once until read';

  -- The person: a name on the answer, never the note; stars once it is settled; writing again opens it.
  PERFORM pg_temp.as_user(1);
  UPDATE tell_us_table SET last_at = now() - interval '1 hour' WHERE users_id = pg_temp.u(1) AND tell_id <> v;   -- one instant again: the answered one is the newest
  ASSERT (help_me() ->> 'new')::int = 1 AND help_me() -> 'last' -> 'last' ->> 'name' = 'Nedu', help_me()::text;
  r := tell_thread(v); ASSERT jsonb_array_length(r -> 'lines') = 4 AND r::text NOT LIKE '%Bank says%' AND r -> 'agent' ->> 'name' = 'Nedu' AND (r -> 'agent' ->> 'on')::boolean, r::text;
  ASSERT (help_me() ->> 'new')::int = 0 AND tell_us_sorted(v, 5) ->> 'status' = 'Tell.bad' AND tell_us_sorted(v) ->> 'status' = 'Tell.ok' AND tell_us_sorted(v, 9) ->> 'status' = 'Tell.bad' AND tell_us_sorted(v, 4) ->> 'status' = 'Tell.ok' AND tell_thread(v) ->> 'stars' = '4', 'read, settled, rated';
  ASSERT tell_us_more(v, 'No') ->> 'status' = 'Tell.sent' AND tell_thread(v) ->> 'state' = 'open', 'opened again';
  FOR i IN 1..8 LOOP ASSERT tell_us('idea', 'Idea number ' || i) ->> 'status' = 'Tell.sent', 'idea ' || i; END LOOP; ASSERT tell_us('idea', 'One too many') ->> 'status' = 'Tell.too_many', 'the eleventh';

  -- One at a time: another agent keeps off for a day; an administrator can pass it on. An agent who leaves holds nothing.
  PERFORM pg_temp.as_user(4); PERFORM help_agent_save('player2', 'Ada'); ASSERT (help_agents() -> 'items' -> 0 ->> 'name') = 'Ada' AND help_agents() -> 'items' -> 1 ->> 'holds' = '1', help_agents()::text;
  PERFORM pg_temp.as_user(2); ASSERT tell_answer(v, 'Hello again') ->> 'status' = 'Tell.taken' AND tell_take(v) ->> 'status' = 'Tell.taken' AND help_person(v) ->> 'status' = 'Tell.take_first' AND NOT help_agents() -> 'items' -> 0 ? 'stars', 'somebody has it';
  PERFORM pg_temp.as_user(3); ASSERT tell_take(v, true, pg_temp.u(2)) ->> 'status' = 'Tell.ok' AND tell_take(v, true, pg_temp.u(1)) ->> 'status' = 'Tell.bad', 'passed to another agent, never to a player';
  PERFORM pg_temp.as_user(2); ASSERT tell_answer(v, '', true) ->> 'status' = 'Tell.ok', 'settled'; ASSERT tell_desk('done') -> 'items' -> 0 ->> 'id' = v::text, 'settled without words';
  PERFORM pg_temp.as_user(1); PERFORM tell_us_more(v, 'Still not right');
  PERFORM pg_temp.as_user(4); PERFORM help_agent_save('player2', p_active => false); ASSERT tell_thread(v) -> 'agent' = 'null' AND help_person(v) ->> 'status' = 'Tell.take_first', 'nobody holds it';
  PERFORM tell_take(v); ASSERT help_person(v) ? 'balance' AND tell_thread(v)::text LIKE '%Bank says%', 'an administrator'; 
  PERFORM pg_temp.as_user(2); ASSERT tell_desk() ->> 'status' = 'Tell.not_allowed', 'no longer an agent';

  -- Long lists and long talks come in pages with nothing missed or shown twice.
  INSERT INTO tell_us_table (users_id, kind, last_at, waits_at) SELECT pg_temp.u(2), 'idea', now() - (g || ' minutes')::interval, now() - (g || ' minutes')::interval FROM generate_series(1, 45) g;
  r := tell_us_mine(); ASSERT jsonb_array_length(r -> 'items') = 20, 'first page'; r := tell_us_mine(r -> 'next'); r := tell_us_mine(r -> 'next'); ASSERT jsonb_array_length(r -> 'items') = 5 AND r -> 'next' = 'null', r::text;
  PERFORM pg_temp.as_user(3);
  DECLARE seen text[] := '{}'; nxt jsonb; BEGIN
    LOOP r := tell_desk('open', nxt); seen := seen || ARRAY(SELECT x ->> 'id' FROM jsonb_array_elements(r -> 'items') x); nxt := NULLIF(r -> 'next', 'null'); EXIT WHEN nxt IS NULL; END LOOP;
    ASSERT cardinality(seen) = (r ->> 'waiting')::int AND cardinality(seen) = (SELECT count(DISTINCT s) FROM unnest(seen) s), format('%s of %s', cardinality(seen), r ->> 'waiting');
  END;
  INSERT INTO tell_us_line_table (tell_id, team, body) SELECT v, false, 'line ' || g FROM generate_series(1, 60) g;
  r := tell_thread(v); ASSERT jsonb_array_length(r -> 'lines') = 40 AND (r ->> 'more')::boolean AND r -> 'lines' -> 39 ->> 'body' = 'line 60' AND r -> 'lines' -> 0 ->> 'body' = 'line 21', 'the last 40';
  r := tell_thread(v, (r -> 'lines' -> 0 ->> 'id')::bigint); ASSERT NOT (r ->> 'more')::boolean AND r -> 'lines' -> -1 ->> 'body' = 'line 20', 'and the ones before';
  -- What waited a week for the person is settled at night.
  UPDATE tell_us_table SET state = 'asked', last_at = now() - interval '8 days' WHERE tell_id = v; EXECUTE split_part((SELECT command FROM cron.job WHERE jobname = 'tell-us-tidy'), ';', 2);
  ASSERT (SELECT state FROM tell_us_table WHERE tell_id = v) = 'done', 'settled by itself';
END $t$;
