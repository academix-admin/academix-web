-- Players 1-4 (dryrun/seed.sql). Player 4 is the examiner and the Academix account.
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Admin"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(4);
UPDATE users_table SET users_dob = (current_date - interval '15 years')::date::text WHERE users_id = pg_temp.u(3);
INSERT INTO feed_topic_table (feed_topic, names, position) VALUES ('football', '{"en":"Football"}', 1) ON CONFLICT DO NOTHING;   -- the mirror has no rows
INSERT INTO feed_setting_table (official) VALUES (pg_temp.u(4)) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
SET session_replication_role = origin;
DO $$ DECLARE c text; BEGIN   -- the made-up players speak a language the seed has no row for
  FOR c IN SELECT conname FROM pg_constraint WHERE conrelid = 'users_table'::regclass AND contype = 'f' LOOP EXECUTE format('ALTER TABLE users_table DROP CONSTRAINT %I', c); END LOOP;
END $$;
DO $t$
DECLARE r jsonb; v_req uuid; v_quiz uuid; l text;
  v_q jsonb := '[{"body":"Who won?","note":"Because","options":[{"body":"Yes","correct":true},{"body":"No"}]}]';
BEGIN
  -- Asking
  PERFORM pg_temp.as_user(1);
  r := verify_status();
  ASSERT r ->> 'seal' IS NULL AND r ->> 'request' IS NULL AND r ->> 'adult' = 'true' AND r ->> 'code' ~ '^academix-[0-9a-f]{8}$', 'nothing yet: ' || r::text;
  FOREACH l IN ARRAY ARRAY['', 'not a page', 'javascript:alert(1)', 'https://user:pass@site.com/x', 'https://site.com:8080/x', 'https://localhost/x', 'https://site.com/<script>', 'https://site.com/' || repeat('a', 200)] LOOP
    ASSERT verify_send('person', l) ->> 'status' = 'Verify.bad_link', 'bad link let in: ' || l;
  END LOOP;
  ASSERT verify_send('robot', 'instagram.com/x') ->> 'status' = 'Verify.bad_kind' AND verify_send(NULL, 'instagram.com/x') ->> 'status' = 'Verify.bad_kind', 'kind';
  ASSERT verify_send('business', 'https://shop.ng', 'hello') ->> 'status' = 'Verify.bad_number' AND verify_send('business', 'https://shop.ng') ->> 'status' = 'Verify.bad_number', 'a business has a number';
  ASSERT verify_send('person', ' instagram.com/player.one ') ->> 'status' = 'Verify.ok', 'sent';
  ASSERT verify_send('person', 'https://x.com/player1') ->> 'status' = 'Verify.waiting', 'one at a time';
  r := verify_status(); ASSERT r -> 'request' ->> 'status' = 'waiting' AND r -> 'request' ->> 'link' = 'https://instagram.com/player.one', 'waiting: ' || r::text;
  PERFORM verify_withdraw(); ASSERT verify_status() ->> 'request' IS NULL, 'taken back';
  PERFORM verify_send('person', 'https://instagram.com/player.one');
  ASSERT verify_queue() ->> 'status' = 'Verify.not_allowed' AND verify_decide(gen_random_uuid(), true) ->> 'status' = 'Verify.not_allowed' AND verify_remove(pg_temp.u(2)) ->> 'status' = 'Verify.not_allowed'
     AND feed_ask_queue() ->> 'status' = 'Feed.not_allowed' AND feed_ask_decide(gen_random_uuid(), true) ->> 'status' = 'Feed.not_allowed', 'examiners only';
  PERFORM pg_temp.as_user(3); ASSERT verify_send('person', 'https://instagram.com/young') ->> 'status' = 'Verify.adults_only', 'under 18';

  -- Deciding
  PERFORM pg_temp.as_user(4);
  r := verify_queue(); v_req := (r -> 'items' -> 0 ->> 'id')::uuid;
  ASSERT (r ->> 'waiting')::int = 1 AND r -> 'items' -> 0 ->> 'name' = 'Player1 Test' AND r -> 'items' -> 0 ->> 'code' ~ '^academix-' AND r::text NOT LIKE '%test.invalid%', 'the queue: ' || r::text;
  ASSERT verify_decide(v_req, false) ->> 'status' = 'Verify.reason_needed' AND verify_decide(v_req, NULL) ->> 'status' = 'Verify.reason_needed', 'a no says why';
  ASSERT verify_decide(v_req, false, 'link') ->> 'status' = 'Verify.ok' AND verify_decide(v_req, true) ->> 'status' = 'Verify.gone', 'decided once';
  ASSERT EXISTS (SELECT 1 FROM notification_table WHERE users_id = pg_temp.u(1) AND kind = 'verify_no' AND facts ->> 'reason' = 'link'), 'told why';
  PERFORM pg_temp.as_user(1);
  ASSERT verify_status() -> 'request' ->> 'reason' = 'link' AND verify_status() ->> 'seal' IS NULL, 'sees why';
  PERFORM verify_send('business', 'https://playerone.ng', 'rc 1234567');
  PERFORM pg_temp.as_user(4); v_req := (verify_queue() -> 'items' -> 0 ->> 'id')::uuid;
  ASSERT verify_queue() -> 'items' -> 0 ->> 'number' = 'RC1234567' AND (verify_queue() -> 'items' -> 0 ->> 'declined')::int = 1, 'number tidied, past no shown';
  PERFORM verify_decide(v_req, true);
  PERFORM pg_temp.as_user(1);
  ASSERT verify_status() ->> 'seal' = 'business' AND verify_status() ->> 'request' IS NULL AND verify_send('person', 'https://x.com/a') ->> 'status' = 'Verify.already', 'sealed';

  -- Seen where people look
  v_quiz := (feed_make('Final day', v_q, 'football', 'football', 'football') ->> 'quiz_id')::uuid;
  PERFORM pg_temp.as_user(2);
  ASSERT feed_next('en') -> 'cards' -> 0 -> 'maker' ->> 'seal' = 'business' AND feed_next('en') -> 'cards' -> 0 ->> 'asked' IS NULL, 'on the question';
  ASSERT host_page('en', pg_temp.u(1)) ->> 'seal' = 'business' AND host_page('en', pg_temp.u(2)) ->> 'seal' IS NULL AND host_page('en', pg_temp.u(4)) ->> 'seal' = 'business', 'on their page';
  ASSERT feed_search('en', 'player1') -> 'people' -> 0 ->> 'seal' = 'business', 'in search: ' || feed_search('en', 'player1')::text;
  ASSERT share_get_quiz((SELECT share_quiz_code FROM share_quiz_table WHERE share_quiz_id = v_quiz)) -> 'owner' ->> 'seal' = 'business', 'on a shared link';

  -- The shield
  ASSERT feed_ask_check(v_quiz) ->> 'status' = 'Feed.gone', 'only its maker asks';
  PERFORM pg_temp.as_user(1);
  ASSERT feed_ask_check(v_quiz) ->> 'status' = 'Feed.ok' AND feed_ask_check(v_quiz) ->> 'status' = 'Feed.ok', 'asked, twice is the same';
  ASSERT feed_open(v_quiz) -> 'quiz' ->> 'asked' = 'waiting', 'the maker sees it is waiting';
  PERFORM pg_temp.as_user(4);
  r := feed_ask_queue(); ASSERT jsonb_array_length(r -> 'items') = 1 AND r -> 'items' -> 0 -> 'questions' -> 0 -> 'options' -> 0 ->> 'correct' = 'true' AND r -> 'items' -> 0 ->> 'seal' = 'business', 'with its answers: ' || r::text;
  ASSERT feed_ask_decide(v_quiz, NULL) ->> 'status' = 'Feed.gone' AND feed_ask_decide(v_quiz, true) ->> 'status' = 'Feed.ok' AND feed_ask_decide(v_quiz, false) ->> 'status' = 'Feed.gone', 'decided once';
  ASSERT (SELECT checked_at IS NOT NULL AND checked_by = pg_temp.u(4) FROM feed_quiz_table WHERE share_quiz_id = v_quiz) AND EXISTS (SELECT 1 FROM notification_table WHERE kind = 'quiz_checked' AND facts ->> 'title' = 'Final day'), 'shield and a note';
  PERFORM pg_temp.as_user(1); v_quiz := (feed_make('Second', v_q, 'football', 'football', 'football') ->> 'quiz_id')::uuid; PERFORM feed_ask_check(v_quiz);
  PERFORM pg_temp.as_user(4); PERFORM feed_ask_decide(v_quiz, false);
  PERFORM pg_temp.as_user(1); ASSERT feed_open(v_quiz) -> 'quiz' ->> 'asked' = 'no' AND feed_open(v_quiz) -> 'quiz' ->> 'checked' = 'false', 'a no leaves it in the feed';

  -- A new name ends it; capitals and spaces do not
  UPDATE users_table SET users_names = 'PLAYER1  test', users_image = 'x.png' WHERE users_id = pg_temp.u(1);
  ASSERT verify_status() ->> 'seal' = 'business', 'the same name';
  UPDATE users_table SET users_names = 'Burna Boy' WHERE users_id = pg_temp.u(1);
  ASSERT verify_status() ->> 'seal' IS NULL AND verify_status() ->> 'ended' = 'name' AND EXISTS (SELECT 1 FROM notification_table WHERE users_id = pg_temp.u(1) AND kind = 'seal_off'), 'a new name, no seal';
  PERFORM verify_send('person', 'https://instagram.com/burna'); UPDATE users_table SET users_username = '@burnaboy' WHERE users_id = pg_temp.u(1);
  ASSERT verify_status() ->> 'request' IS NULL, 'a rename takes the waiting one back';
  PERFORM verify_send('person', 'https://instagram.com/burna');
  PERFORM pg_temp.as_user(4); PERFORM verify_decide((verify_queue() -> 'items' -> 0 ->> 'id')::uuid, true);
  ASSERT _seal(pg_temp.u(1)) = 'person' AND verify_remove(pg_temp.u(1)) ->> 'status' = 'Verify.ok', 'taken away';
  ASSERT _seal(pg_temp.u(1)) IS NULL AND verify_remove(pg_temp.u(1)) ->> 'status' = 'Verify.gone', 'and taken away';
  PERFORM pg_temp.as_user(1); ASSERT verify_send('person', 'https://instagram.com/burna') ->> 'status' = 'Verify.too_many', 'five in thirty days';
  ASSERT NOT has_table_privilege('authenticated', 'public.verified_table', 'select,insert,update,delete') AND NOT has_function_privilege('anon', 'public.verify_status()', 'execute')
     AND NOT has_function_privilege('authenticated', 'public._seal_end(uuid,text)', 'execute') AND NOT has_function_privilege('authenticated', 'public._seal(uuid)', 'execute'), 'nobody gives themselves a seal';
END $t$;
