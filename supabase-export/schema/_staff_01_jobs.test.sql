-- Player 1 becomes an administrator, player 2 joins the team, player 3 is nobody, player 4 is fifteen.
SET LOCAL session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
UPDATE auth.users SET email = 'p' || substr(id::text, 30) || '@example.com' WHERE id IN (pg_temp.u(2), pg_temp.u(4));
UPDATE users_table SET users_username = '@player' || i FROM generate_series(1, 4) i WHERE users_id = pg_temp.u(i);
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Administrator"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(1);
UPDATE users_table SET users_dob = (now() - interval '15 years')::date::text::date WHERE users_id = pg_temp.u(4);
INSERT INTO verify_request_table (users_id, kind, link, status) VALUES (pg_temp.u(3), 'person', 'x.com/player3', 'waiting');
SET LOCAL session_replication_role = origin;
CREATE FUNCTION pg_temp.come(i int, how text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claims', jsonb_build_object('sub', pg_temp.u(i), 'role', 'authenticated', 'amr', jsonb_build_array(jsonb_build_object('method', how, 'timestamp', 1)))::text, true) $$;
CREATE FUNCTION pg_temp.st(r jsonb) RETURNS text LANGUAGE sql AS $$ SELECT split_part(r ->> 'status', '.', 2) $$;
DO $t$
DECLARE r jsonb; v uuid;
BEGIN
  -- Only an administrator builds the team.
  PERFORM pg_temp.come(2, 'otp');
  ASSERT pg_temp.st(staff_save('player2', ARRAY['creators'])) = 'not_allowed' AND pg_temp.st(staff_list()) = 'not_allowed' AND pg_temp.st(staff_find('player1')) = 'not_allowed' AND pg_temp.st(staff_step()) = 'not_allowed' AND pg_temp.st(verify_queue()) = 'not_allowed', 'nobody starts with nothing';
  PERFORM pg_temp.come(1, 'password');
  ASSERT pg_temp.st(staff_save('nobody-here', ARRAY['help'])) = 'no_person' AND pg_temp.st(staff_save('player2', ARRAY['money'])) = 'bad_job' AND pg_temp.st(staff_save('player1', ARRAY['help'])) = 'is_admin' AND pg_temp.st(staff_save('player4', ARRAY['help'])) = 'too_young', 'who cannot join: ' || concat_ws(', ', staff_save('nobody-here', ARRAY['help']), staff_save('player2', ARRAY['money']), staff_save('player1', ARRAY['help']), staff_save('player4', ARRAY['help']));
  ASSERT pg_temp.st(staff_save('player3', ARRAY['adverts'])) = 'no_email' AND staff_find('Player2') ->> 'username' = '@player2' AND pg_temp.st(staff_find('zz')) = 'no_person', 'found by username; a code needs an email';
  ASSERT pg_temp.st(staff_save(' @Player2 ', ARRAY['creators', 'help', 'creators'])) = 'ok', 'added by username';
  r := staff_list();
  ASSERT jsonb_array_length(r -> 'items') = 2 AND (r -> 'items' -> 0 ->> 'admin')::boolean AND r -> 'items' -> 1 -> 'jobs' = '["creators", "help"]', 'the team: ' || r::text;
  ASSERT pg_temp.st(verify_queue()) = 'ok' AND pg_temp.st(growth_stats(7)) = 'ok' AND pg_temp.st(advert_review_queue()) IS DISTINCT FROM 'not_allowed' AND pg_temp.st(answer_reports('en')) = 'list', 'an administrator still does everything, signed in as before';
  -- Two steps: the code alone, or the password alone, opens nothing.
  PERFORM pg_temp.come(2, 'otp'); ASSERT pg_temp.st(verify_queue()) = 'not_allowed' AND pg_temp.st(staff_step()) = 'password_needed', 'a code without the password';
  PERFORM pg_temp.come(2, 'password'); ASSERT pg_temp.st(staff_step()) = 'ok' AND pg_temp.st(verify_queue()) = 'not_allowed', 'the password without the code';
  PERFORM pg_temp.come(2, 'otp');
  r := verify_queue(); ASSERT pg_temp.st(r) = 'ok' AND jsonb_array_length(r -> 'items') = 1, 'both: ' || r::text;
  ASSERT help_me() -> 'jobs' = '["creators"]' AND (help_me() ->> 'agent')::boolean AND NOT (help_me() ->> 'admin')::boolean, 'what the app is told: ' || help_me()::text;
  -- Only their own jobs.
  ASSERT pg_temp.st(feed_ask_queue()) = 'ok' AND pg_temp.st(answer_reports('en')) = 'not_allowed' AND pg_temp.st(answer_report_decide('en', gen_random_uuid(), 'dismiss')) = 'not_allowed' AND pg_temp.st(advert_review_queue()) = 'not_allowed' AND pg_temp.st(advert_review(gen_random_uuid(), 'approved')) = 'not_allowed'
     AND pg_temp.st(growth_stats(7)) = 'not_allowed' AND pg_temp.st(bank_overview()) = 'not_allowed' AND pg_temp.st(integrity_holds('en')) = 'not_allowed' AND pg_temp.st(staff_save('player3', ARRAY['help'])) = 'not_allowed', 'nothing else opens';
  v := (r -> 'items' -> 0 ->> 'id')::uuid;
  r := verify_decide(v, true); ASSERT pg_temp.st(r) = 'ok', 'they can decide: ' || r::text;
  ASSERT (SELECT verified_by FROM verified_table WHERE users_id = pg_temp.u(3)) = pg_temp.u(2), 'and they can decide, under their own name';
  -- Twelve hours later the password is asked again.
  UPDATE staff_pass_table SET password_at = now() - interval '13 hours'; ASSERT pg_temp.st(verify_queue()) = 'not_allowed', 'a day later';
  UPDATE staff_pass_table SET password_at = now(); ASSERT pg_temp.st(verify_queue()) = 'ok', 'back';
  -- Taken off the team: at once, and the record stays.
  PERFORM pg_temp.come(1, 'password'); r := staff_save('player2', '{}'); ASSERT pg_temp.st(r) = 'ok', 'taken off: ' || r::text; ASSERT jsonb_array_length(staff_list() -> 'items') = 1, 'gone';
  PERFORM pg_temp.come(2, 'otp'); ASSERT pg_temp.st(verify_queue()) = 'not_allowed' AND NOT (help_me() ->> 'agent')::boolean AND help_me() -> 'jobs' = '[]', 'and out';
  ASSERT (SELECT count(*) FROM staff_change_table) = 2, 'both changes are kept';
  ASSERT NOT has_function_privilege('authenticated', '_may(text)', 'execute') AND NOT has_table_privilege('authenticated', 'staff_table', 'select') AND NOT has_function_privilege('anon', 'staff_step()', 'execute') AND has_function_privilege('authenticated', 'verify_queue(int)', 'execute'), 'who may call what';
END $t$;
