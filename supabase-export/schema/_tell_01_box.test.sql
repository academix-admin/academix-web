-- Players 1-4 (dryrun/seed.sql). Player 4 is an administrator.
SET session_replication_role = replica;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Admin"}', 9) ON CONFLICT DO NOTHING;
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(4);
INSERT INTO payment_profile_table (payment_profile_id, users_id, payment_method_id) VALUES ('00000000-0000-0000-0000-0000000000b1', pg_temp.u(1), gen_random_uuid()), ('00000000-0000-0000-0000-0000000000b2', pg_temp.u(2), gen_random_uuid());
INSERT INTO transaction_table (transaction_id, transaction_sender_amount, transaction_sender_rate, payment_profile_sender_id, payment_profile_receiver_id, transaction_type, transaction_receiver_amount, transaction_fee, transaction_receiver_rate, users_balance_old_amount, users_balance_new_amount)
SELECT ('00000000-0000-0000-0000-0000000000c' || i)::uuid, 500, 1, p, p, 'TransactionType.top_up', 500, 0, 1, 0, 0 FROM (VALUES (1, '00000000-0000-0000-0000-0000000000b1'::uuid), (2, '00000000-0000-0000-0000-0000000000b2'::uuid)) x(i, p);
SET session_replication_role = origin;
DO $t$
DECLARE r jsonb; v uuid; w uuid; i int;
BEGIN
  -- A player writes, and reads back only their own.
  PERFORM pg_temp.as_user(1);
  r := tell_us('money', '  I added 500 and it is not here  ', '/main', '00000000-0000-0000-0000-0000000000c2', 'Chrome Android', 'fr'); ASSERT r ->> 'status' = 'Tell.sent', r::text; v := (r ->> 'id')::uuid;
  ASSERT tell_us('money', 'abc') ->> 'status' = 'Tell.short', 'too short';
  ASSERT tell_us('money', repeat('a', 2001)) ->> 'status' = 'Tell.long', 'too long';
  ASSERT tell_us('other', 'hello there') ->> 'status' = 'Tell.bad', 'unknown kind';
  r := tell_us_mine(); ASSERT jsonb_array_length(r -> 'items') = 1 AND r -> 'items' -> 0 -> 'lines' -> 0 ->> 'body' = 'I added 500 and it is not here', r::text;
  ASSERT r -> 'items' -> 0 ->> 'about' IS NULL, 'a payment that is not theirs is not attached';
  r := tell_us('money', 'This one is mine', '/main', '00000000-0000-0000-0000-0000000000c1'); ASSERT tell_us_mine() -> 'items' -> 0 ->> 'about' = '00000000-0000-0000-0000-0000000000c1' OR tell_us_mine() -> 'items' -> 1 ->> 'about' = '00000000-0000-0000-0000-0000000000c1', 'their own payment is attached';
  ASSERT tell_desk() ->> 'status' = 'Tell.not_allowed' AND tell_answer(v, 'me too') ->> 'status' = 'Tell.not_allowed' AND tell_take(v) ->> 'status' = 'Tell.not_allowed', 'only the team';
  ASSERT NOT has_table_privilege('authenticated', 'tell_us_table', 'SELECT') AND NOT has_table_privilege('anon', 'tell_us_line_table', 'SELECT') AND NOT has_function_privilege('anon', 'tell_desk(text, jsonb)', 'EXECUTE') AND NOT has_function_privilege('authenticated', '_tell_lines(uuid)', 'EXECUTE'), 'nothing is read directly';
  PERFORM pg_temp.as_user(2);
  ASSERT jsonb_array_length(tell_us_mine() -> 'items') = 0 AND tell_us_more(v, 'not mine') ->> 'status' = 'Tell.not_found', 'somebody else''s message';

  -- A visitor: an email only if it is one, 5 a day from one address.
  RESET ROLE; PERFORM set_config('request.jwt.claims', '{"role": "anon"}', true); PERFORM set_config('request.headers', '{"cf-connecting-ip": "1.2.3.4"}', true); SET LOCAL ROLE anon;
  ASSERT tell_us('broken', 'The page is blank', '/play', NULL, '', 'en', 'nonsense') ->> 'status' = 'Tell.email', 'a bad email';
  FOR i IN 1..5 LOOP r := tell_us('broken', 'The page is blank', '/play', NULL, '', 'en', 'Ada@Example.com'); ASSERT r ->> 'status' = 'Tell.sent', r::text; END LOOP;
  w := (r ->> 'id')::uuid;
  ASSERT tell_us('broken', 'The page is blank') ->> 'status' = 'Tell.too_many', 'the sixth';
  PERFORM set_config('request.headers', '{"cf-connecting-ip": "1.2.3.5"}', true);
  ASSERT tell_us('idea', 'More sports please') ->> 'status' = 'Tell.sent', 'another address';

  RESET ROLE;
  -- The team: who has waited longest first, one person at a time, the answer comes back as a notification.
  PERFORM pg_temp.as_user(4);
  r := tell_desk(); ASSERT (r ->> 'waiting')::int = 8 AND jsonb_array_length(r -> 'items') = 8, r::text;
  ASSERT EXISTS (SELECT 1 FROM jsonb_array_elements(r -> 'items') x WHERE x ->> 'email' = 'ada@example.com'), 'the email of a visitor';
  ASSERT tell_take(v) ->> 'status' = 'Tell.ok', 'taken';
  ASSERT tell_answer(v, '', false) ->> 'status' = 'Tell.short', 'an empty answer';
  ASSERT tell_answer(v, 'It has arrived, sorry for the wait', true) ->> 'status' = 'Tell.ok', 'answered';
  ASSERT tell_answer(w, '', true) ->> 'status' = 'Tell.ok', 'a visitor settled by email';
  r := tell_desk('done'); ASSERT jsonb_array_length(r -> 'items') = 2 AND (tell_desk() ->> 'waiting')::int = 6, r::text;
  RESET ROLE;
  ASSERT (SELECT count(*) FROM notification_table WHERE kind = 'team_answer' AND users_id = pg_temp.u(1) AND facts ->> 'tell' = v::text) = 1, 'the player is told once';
  -- Held by somebody else less than a day: hands off. After a day anybody may.
  UPDATE tell_us_table SET taken_by = pg_temp.u(3), taken_at = now() WHERE tell_id = v;
  PERFORM pg_temp.as_user(4); ASSERT tell_answer(v, 'Hello again', true) ->> 'status' = 'Tell.taken' AND tell_take(v) ->> 'status' = 'Tell.taken', 'somebody has it';
  RESET ROLE; UPDATE tell_us_table SET taken_at = now() - interval '2 days' WHERE tell_id = v;
  PERFORM pg_temp.as_user(4); ASSERT tell_take(v) ->> 'status' = 'Tell.ok', 'after a day';

  -- "It is still not here": back on the list; what was written stays.
  PERFORM pg_temp.as_user(1);
  ASSERT tell_us_more(v, 'It is still not here') ->> 'status' = 'Tell.sent', 'more';
  SELECT x INTO r FROM jsonb_array_elements(tell_us_mine() -> 'items') x WHERE x ->> 'id' = v::text; ASSERT r ->> 'state' = 'open' AND jsonb_array_length(r -> 'lines') = 3 AND (r -> 'lines' -> 1 ->> 'team')::boolean, r::text;
  FOR i IN 1..8 LOOP ASSERT tell_us('idea', 'Idea number ' || i) ->> 'status' = 'Tell.sent', 'idea ' || i; END LOOP;
  ASSERT tell_us('idea', 'One too many') ->> 'status' = 'Tell.too_many', 'the eleventh';

  -- Long lists come in pages with nothing missed or shown twice.
  RESET ROLE;
  INSERT INTO tell_us_table (users_id, kind, last_at) SELECT pg_temp.u(2), 'idea', now() - (g || ' minutes')::interval FROM generate_series(1, 45) g;
  PERFORM pg_temp.as_user(2);
  r := tell_us_mine(); ASSERT jsonb_array_length(r -> 'items') = 20, 'first page'; r := tell_us_mine(r -> 'next'); r := tell_us_mine(r -> 'next'); ASSERT jsonb_array_length(r -> 'items') = 5 AND r ->> 'next' IS NULL, r::text;
  PERFORM pg_temp.as_user(4);
  DECLARE seen text[] := '{}'; nxt jsonb; BEGIN
    LOOP r := tell_desk('open', nxt); seen := seen || ARRAY(SELECT x ->> 'id' FROM jsonb_array_elements(r -> 'items') x); nxt := NULLIF(r -> 'next', 'null'); EXIT WHEN nxt IS NULL; END LOOP;
    ASSERT cardinality(seen) = (r ->> 'waiting')::int AND cardinality(seen) = (SELECT count(DISTINCT s) FROM unnest(seen) s), format('%s of %s', cardinality(seen), r ->> 'waiting');
  END;
  RESET ROLE;
END $t$;
