-- Player 1 is an administrator; 2 makes a quiz that three people play; 3 has played three and made none; 4 came three days running; 5 came by a link today; 6 is a guest.
SET LOCAL session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 6) i ON CONFLICT DO NOTHING;
UPDATE auth.users SET is_anonymous = (id = pg_temp.u(6)), created_at = CASE WHEN id IN (pg_temp.u(5), pg_temp.u(6)) THEN now() ELSE now() - interval '9 days' END WHERE id IN (SELECT pg_temp.u(i) FROM generate_series(1, 6) i);
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Administrator"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(1);
DELETE FROM share_attempt_table; DELETE FROM share_quiz_table; DELETE FROM feed_seen_table;
INSERT INTO share_quiz_table (share_quiz_id, share_quiz_code, share_quiz_owner, share_quiz_title) SELECT ('00000000-0000-0000-0000-00000000cc0' || k)::uuid, 'GROW' || k, pg_temp.u(2), 'Quiz ' || k FROM generate_series(1, 3) k;
INSERT INTO share_attempt_table (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_started, share_attempt_done)
  SELECT '00000000-0000-0000-0000-00000000cc01', pg_temp.u(i), 'P', i = 6, '{}'::uuid[], now() - interval '2 days', now() - interval '2 days' FROM unnest(ARRAY[3, 5, 6]) i
  UNION ALL SELECT ('00000000-0000-0000-0000-00000000cc0' || k)::uuid, pg_temp.u(3), 'P', false, '{}'::uuid[], now() - interval '3 days', now() - interval '3 days' FROM generate_series(2, 3) k;
INSERT INTO feed_seen_table (users_id, share_question_id, share_quiz_id, seen_at, answered_at) SELECT pg_temp.u(4), gen_random_uuid(), '00000000-0000-0000-0000-00000000cc01', now() - make_interval(days => d), now() - make_interval(days => d) FROM generate_series(4, 6) d;
SET LOCAL session_replication_role = origin;
CREATE FUNCTION pg_temp.come(i int) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.u(i), 'role', 'authenticated')::text, true) $$;
CREATE FUNCTION pg_temp.st(r jsonb) RETURNS text LANGUAGE sql AS $$ SELECT split_part(r ->> 'status', '.', 2) $$;
CREATE FUNCTION pg_temp.play(p text) RETURNS jsonb LANGUAGE sql AS $$ SELECT x FROM jsonb_array_elements(grow_desk() -> 'plays') x WHERE x ->> 'play' = p $$;
DO $t$
DECLARE r jsonb; v uuid; b boolean;
BEGIN
  -- Only an administrator decides anything.
  PERFORM pg_temp.come(3);
  ASSERT pg_temp.st(grow_desk()) = 'not_allowed' AND pg_temp.st(grow_mode('make_one', 'auto')) = 'not_allowed' AND pg_temp.st(grow_decide(gen_random_uuid(), true)) = 'not_allowed' AND pg_temp.st(grow_link_save('ab', 'Ab', '/')) = 'not_allowed', 'a player gets nothing';
  PERFORM pg_temp.come(1);
  -- Links.
  ASSERT pg_temp.st(grow_link_save('Traps-IG ', 'Three capitals, Instagram', '/play')) = 'ok' AND pg_temp.st(grow_link_save('traps-ig', 'Again', '/play')) = 'taken', 'one name, once';
  ASSERT pg_temp.st(grow_link_save('a b', 'Bad', '/play')) = 'bad_slug' AND pg_temp.st(grow_link_save('evil', 'Bad', 'https://evil.com')) = 'bad_link', 'only our own pages';
  PERFORM grow_open('TRAPS-ig'); PERFORM grow_open('traps-ig'); PERFORM grow_open('made-up');
  PERFORM pg_temp.come(5); PERFORM grow_came('traps-ig'); PERFORM grow_came('traps-ig');
  PERFORM pg_temp.come(6); PERFORM grow_came('traps-ig');
  PERFORM pg_temp.come(3); PERFORM grow_came('traps-ig');        -- nine days old: not brought by it
  PERFORM pg_temp.come(1); r := grow_desk() -> 'links' -> 0;
  ASSERT (r ->> 'opens')::int = 2 AND (r ->> 'people')::int = 2 AND (r ->> 'accounts')::int = 1 AND (r ->> 'back')::int = 0, 'the link: ' || r::text;
  UPDATE grow_from_table SET came_at = now() - interval '4 days';
  r := grow_desk() -> 'links' -> 0; ASSERT (r ->> 'played')::int = 2 AND (r ->> 'back')::int = 2, 'played and back a day later: ' || r::text;
  -- The day's round only proposes: nobody hears anything yet.
  r := _grow_round(); ASSERT (r ->> 'made')::int = 3, 'three proposals: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM notification_table WHERE kind = 'grow'), 'nothing is sent without a yes';
  ASSERT (_grow_round() ->> 'made')::int = 0, 'a second round the same day makes none';
  SELECT array_agg(users_id ORDER BY users_id) = ARRAY[pg_temp.u(2)] INTO b FROM grow_told_table JOIN grow_run_table USING (run_id) WHERE play = 'share_again'; ASSERT b, 'the maker of a played quiz';
  ASSERT (SELECT array_agg(users_id) = ARRAY[pg_temp.u(3)] FROM grow_told_table JOIN grow_run_table USING (run_id) WHERE play = 'make_one'), 'played three, made none; never a guest';
  ASSERT (SELECT array_agg(users_id) = ARRAY[pg_temp.u(4)] FROM grow_told_table JOIN grow_run_table USING (run_id) WHERE play = 'how_is_it'), 'here three days';
  -- Yes sends it once; no sends nothing.
  v := (pg_temp.play('share_again') -> 'waiting' ->> 'run')::uuid;
  ASSERT pg_temp.st(grow_decide(v, true)) = 'ok' AND pg_temp.st(grow_decide(v, true)) = 'gone', 'yes, once';
  ASSERT (SELECT facts @> '{"play": "share_again", "code": "GROW1", "n": 3}' FROM notification_table WHERE kind = 'grow' AND users_id = pg_temp.u(2)), 'the notice says which quiz';
  v := (pg_temp.play('make_one') -> 'waiting' ->> 'run')::uuid; ASSERT pg_temp.st(grow_decide(v, false)) = 'ok', 'no';
  ASSERT (SELECT count(*) FROM notification_table WHERE kind = 'grow') = 1, 'only the yes went out';
  -- Off takes back what was waiting.
  ASSERT pg_temp.st(grow_mode('how_is_it', 'off')) = 'ok' AND pg_temp.play('how_is_it') -> 'waiting' = 'null', 'off'; ASSERT pg_temp.st(grow_mode('how_is_it', 'loud')) = 'bad_mode' AND pg_temp.st(grow_mode('cash', 'ask')) = 'gone', 'bad words';
  -- By itself, the next day: sent without a yes, and marked so. One thing a week: player 2 is not told again.
  UPDATE grow_run_table SET made_at = made_at - interval '1 day'; PERFORM grow_mode('make_one', 'auto'); PERFORM grow_mode('share_again', 'auto');
  r := _grow_round(); ASSERT (r ->> 'made')::int = 1, 'only one has somebody to tell: ' || r::text;
  ASSERT (pg_temp.play('make_one') -> 'last' ->> 'by_itself')::boolean AND EXISTS (SELECT 1 FROM notification_table WHERE kind = 'grow' AND users_id = pg_temp.u(3)), 'sent by itself';
  -- What it did: told four days ago, back or not within three.
  UPDATE grow_run_table SET decided_at = now() - interval '4 days' WHERE play = 'share_again' AND state = 'sent';
  ASSERT _grow_result('share_again') = '{"told": 1, "told_back": 0, "held": 0, "held_back": 0}', 'not back: ' || _grow_result('share_again')::text;
  INSERT INTO share_quiz_table (share_quiz_code, share_quiz_owner, share_quiz_title, share_quiz_created_at) VALUES ('GROW9', pg_temp.u(2), 'New', now() - interval '3 days 1 hour');
  ASSERT _grow_result('share_again') ->> 'told_back' = '1', 'back';
  -- A proposal nobody answers goes away after two days.
  PERFORM grow_mode('how_is_it', 'ask'); UPDATE grow_run_table SET made_at = made_at - interval '1 day'; PERFORM _grow_round();
  ASSERT pg_temp.play('how_is_it') -> 'waiting' ->> 'people' = '1', 'asked again: ' || pg_temp.play('how_is_it')::text;
  UPDATE grow_run_table SET made_at = now() - interval '49 hours' WHERE state = 'waiting'; PERFORM grow_mode('make_one', 'off'); PERFORM grow_mode('share_again', 'off'); PERFORM _grow_round();
  ASSERT EXISTS (SELECT 1 FROM grow_run_table WHERE play = 'how_is_it' AND state = 'late'), 'too late';
END $t$;
-- A play that does nothing goes back to asking: 200 people told, 20 left out, nobody back.
DO $t$
DECLARE v uuid;
BEGIN
  PERFORM pg_temp.come(1); PERFORM grow_mode('make_one', 'auto');
  INSERT INTO grow_run_table (play, state, people, held, made_at, decided_at) VALUES ('make_one', 'sent', 200, 20, now() - interval '10 days', now() - interval '10 days') RETURNING run_id INTO v;
  SET LOCAL session_replication_role = replica;
  INSERT INTO grow_told_table (run_id, users_id, told) SELECT v, gen_random_uuid(), k <= 200 FROM generate_series(1, 220) k;
  SET LOCAL session_replication_role = origin;
  PERFORM _grow_round();
  ASSERT pg_temp.play('make_one') ->> 'mode' = 'ask' AND pg_temp.play('make_one') ->> 'note' = 'no_help', 'the brake: ' || pg_temp.play('make_one')::text;
  ASSERT NOT has_function_privilege('authenticated', '_grow_round()', 'execute') AND NOT has_function_privilege('anon', 'grow_desk()', 'execute') AND has_function_privilege('anon', 'grow_open(text)', 'execute')
     AND NOT has_table_privilege('authenticated', 'grow_from_table', 'select') AND NOT has_function_privilege('authenticated', '_grow_who(text, int)', 'execute'), 'the doors';
END $t$;
