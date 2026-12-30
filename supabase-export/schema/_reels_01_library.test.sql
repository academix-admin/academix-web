-- Player 1 is an administrator, 2 is anybody.
SET LOCAL session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 2) i ON CONFLICT DO NOTHING;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Administrator"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(1);
SET LOCAL session_replication_role = origin;
-- Six questions of ours in two topics: one too long, one with two answers only, one not checked.
INSERT INTO feed_topic_table (feed_topic, names, position) SELECT k, '{"en":"T"}', 1 FROM unnest(ARRAY['nigeria', 'science']) k ON CONFLICT DO NOTHING;
INSERT INTO feed_setting_table (official) VALUES (pg_temp.u(1)) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
CREATE FUNCTION pg_temp.ask(t text, k text, b text, o jsonb) RETURNS void LANGUAGE sql AS $$ SELECT feed_post_official(t, k, jsonb_build_array(jsonb_build_object('body', b, 'options', o)) || (SELECT jsonb_agg(jsonb_build_object('body', repeat('Too long for a picture ', 6) || i, 'options', o)) FROM generate_series(1, 4) i)) $$;
SELECT pg_temp.ask('Q one', 'nigeria', 'Short one?', '[{"body":"A","correct":true},{"body":"B"},{"body":"C"}]'), pg_temp.ask('Q two', 'nigeria', 'Short two?', '[{"body":"A","correct":true},{"body":"B"},{"body":"C"}]'), pg_temp.ask('Q three', 'science', 'Short three?', '[{"body":"A","correct":true},{"body":"B"},{"body":"C"}]'),
  pg_temp.ask('Q long', 'science', repeat('long ', 20), '[{"body":"A","correct":true},{"body":"B"},{"body":"C"}]'), pg_temp.ask('Q pair', 'science', 'True?', '[{"body":"True","correct":true},{"body":"False"}]'), pg_temp.ask('Q unread', 'science', 'Unread?', '[{"body":"A","correct":true},{"body":"B"},{"body":"C"}]');
UPDATE feed_quiz_table SET checked_at = NULL WHERE share_quiz_id = (SELECT share_quiz_id FROM share_quiz_table WHERE share_quiz_title = 'Q unread');
INSERT INTO vault.decrypted_secrets (name, decrypted_secret) VALUES ('reel_worker_key', repeat('w', 40));
CREATE FUNCTION pg_temp.st(r jsonb) RETURNS text LANGUAGE sql AS $$ SELECT split_part(r ->> 'status', '.', 2) $$;
CREATE FUNCTION pg_temp.one(p text) RETURNS jsonb LANGUAGE sql AS $$ SELECT x FROM jsonb_array_elements(reel_desk() -> 'reels') x WHERE x ->> 'reel' = p $$;
DO $t$
DECLARE r jsonb; w text := repeat('w', 40); k text := repeat('k', 60); v uuid; n text;
BEGIN
  PERFORM pg_temp.as_user(2);
  ASSERT pg_temp.st(reel_desk()) = 'not_allowed' AND pg_temp.st(reel_save('{}')) = 'not_allowed' AND pg_temp.st(reel_post('a', 'instagram', 'now')) = 'not_allowed' AND pg_temp.st(reel_connect('12345', 'x', k)) = 'not_allowed'
     AND pg_temp.st(reel_daily(true)) = 'not_allowed' AND pg_temp.st(reel_remove('a')) = 'not_allowed', 'staff only';
  ASSERT pg_temp.st(reel_job_take('', false)) = 'not_allowed' AND pg_temp.st(reel_job_take(NULL)) = 'not_allowed' AND pg_temp.st(reel_job_take(repeat('x', 40))) = 'not_allowed' AND pg_temp.st(reel_job_say('x', gen_random_uuid())) = 'not_allowed' AND pg_temp.st(reel_job_key('x', k, 5184000)) = 'not_allowed', 'the worker proves itself';
  PERFORM pg_temp.as_user(1);
  FOREACH n IN ARRAY ARRAY['two-heads', 'my-barber', 'wrong-group'] LOOP
    ASSERT pg_temp.st(reel_save(jsonb_build_object('reel', n, 'title', initcap(n), 'kind', 'meme', 'caption', 'Words', 'goes', '/play', 'video', n || '/reel.mp4', 'seconds', 20.9, 'bytes', 5000000))) = 'ok', n;
  END LOOP;
  ASSERT pg_temp.st(reel_save('{"reel": "Bad Name", "title": "x"}')) = 'bad' AND pg_temp.st(reel_save('{"reel": "ok-name", "title": "Fine", "kind": "nonsense", "video": "v"}')) = 'bad', 'checked';
  ASSERT jsonb_array_length(reel_desk() -> 'reels') = 3, 'three';
  -- Nothing can be promised before Instagram is connected.
  ASSERT pg_temp.st(reel_post('two-heads', 'instagram', 'line')) = 'not_connected' AND pg_temp.st(reel_daily(true)) = 'not_connected', 'connect first';
  ASSERT pg_temp.st(reel_connect('abc', 'academix4u', k)) = 'bad' AND pg_temp.st(reel_connect('17841400000000000', 'academix4u', k)) = 'ok', 'connected';
  ASSERT reel_desk() ->> 'instagram' = 'academix4u' AND position(k IN reel_desk()::text) = 0, 'its key is never sent back';
  -- The line: one a day, and only with a yes.
  ASSERT pg_temp.st(reel_job_take(w, true)) = 'nothing', 'nobody said yes';
  ASSERT pg_temp.st(reel_post('two-heads', 'instagram', 'line')) = 'ok' AND pg_temp.st(reel_post('my-barber', 'instagram', 'line')) = 'ok' AND pg_temp.st(reel_post('two-heads', 'tiktok', 'line')) = 'by_hand_only', 'in line';
  UPDATE reel_post_table SET asked_at = asked_at - interval '1 hour' WHERE reel = 'two-heads';
  ASSERT pg_temp.st(reel_job_take(w, true)) = 'nothing' AND pg_temp.st(reel_daily(true)) = 'ok' AND pg_temp.st(reel_job_take(w, false)) = 'nothing', 'only the daily visit, and only when daily is on';
  r := reel_job_take(w, true); v := (r ->> 'post')::uuid;
  ASSERT pg_temp.st(r) = 'ok' AND r ->> 'video' = 'two-heads/reel.mp4' AND r ->> 'instagram_key' = k AND r ->> 'instagram_id' = '17841400000000000', r::text;
  ASSERT pg_temp.st(reel_job_take(w, true)) = 'nothing', 'not twice at once';
  ASSERT pg_temp.st(reel_job_say(w, v, '1789')) = 'ok', 'its container';
  -- The server stopped half way: taken up again, with what it had.
  UPDATE reel_post_table SET sent_at = now() - interval '5 minutes' WHERE post_id = v;
  r := reel_job_take(w, false);
  ASSERT (r ->> 'post')::uuid = v AND r ->> 'container' = '1789', 'the same one again: ' || r::text;
  ASSERT pg_temp.st(reel_job_say(w, v, NULL, 'https://www.instagram.com/reel/abc/', true)) = 'ok' AND pg_temp.one('two-heads') #>> '{posts,instagram,url}' = 'https://www.instagram.com/reel/abc/', 'posted';
  ASSERT pg_temp.st(reel_job_say(w, v, NULL, NULL, false, 'late')) = 'gone' AND pg_temp.one('two-heads') #>> '{posts,instagram,state}' = 'posted', 'posted stays posted';
  ASSERT pg_temp.st(reel_job_take(w, true)) = 'nothing' AND pg_temp.st(reel_post('two-heads', 'instagram', 'now')) = 'already', 'one a day, and never the same one again';
  -- Now means now.
  ASSERT pg_temp.st(reel_post('my-barber', 'instagram', 'now')) = 'ok', 'jump the line';
  r := reel_job_take(w, false); v := (r ->> 'post')::uuid;
  ASSERT pg_temp.st(r) = 'ok' AND pg_temp.st(reel_remove('my-barber')) = 'busy' AND pg_temp.st(reel_job_say(w, v, NULL, NULL, false, 'key')) = 'ok', 'it failed';
  ASSERT NOT (reel_desk() ->> 'daily')::boolean AND reel_desk() ->> 'note' = 'last_failed' AND pg_temp.one('my-barber') #>> '{posts,instagram,why}' = 'key', 'a dead key stops the daily one';
  ASSERT pg_temp.st(reel_post('my-barber', 'instagram', 'line')) = 'ok' AND pg_temp.st(reel_post('my-barber', 'instagram', 'out')) = 'ok', 'try again, or not';
  -- A quiet day: a question instead, another topic each time, never one twice, and only while it is switched on.
  UPDATE reel_post_table SET sent_at = now() - interval '2 days' WHERE sent_at IS NOT NULL;
  ASSERT pg_temp.st(reel_job_take(w, true)) = 'nothing', 'off until somebody says so';
  ASSERT pg_temp.st(reel_daily(NULL, true)) = 'ok', 'questions on';
  ASSERT (reel_desk() ->> 'questions')::boolean AND NOT (reel_desk() ->> 'daily')::boolean, 'one does not change the other';
  ASSERT pg_temp.st(reel_job_take(w, false)) = 'nothing', 'only on the daily visit';
  n := '';
  FOR i IN 1..3 LOOP
    r := reel_job_take(w, true); v := (r ->> 'post')::uuid;
    ASSERT pg_temp.st(r) = 'ok' AND r #>> '{picture,body}' LIKE 'Short%' AND jsonb_array_length(r #> '{picture,options}') = 3 AND r -> 'video' = 'null' AND r::text NOT LIKE '%correct%', r::text;
    ASSERT i <> 2 OR r #>> '{picture,topic}' <> n, 'another topic'; n := r #>> '{picture,topic}';
    ASSERT pg_temp.st(reel_job_say(w, v, NULL, 'https://www.instagram.com/p/x/', true)) = 'ok' AND pg_temp.st(reel_job_take(w, true)) = 'nothing', 'one a day';
    UPDATE reel_post_table SET sent_at = now() - interval '2 days', asked_at = now() - interval '2 days' + i * interval '1 minute' WHERE post_id = v;
  END LOOP;
  ASSERT pg_temp.st(reel_job_take(w, true)) = 'nothing' AND jsonb_array_length(reel_desk() -> 'pictures') = 3, 'none left, none again';
  -- By hand, and back.
  ASSERT pg_temp.st(reel_post('wrong-group', 'tiktok', 'hand', 'javascript:x')) = 'ok' AND (pg_temp.one('wrong-group') #> '{posts,tiktok,url}') = 'null'::jsonb AND pg_temp.st(reel_post('wrong-group', 'tiktok', 'hand')) = 'already' AND pg_temp.st(reel_post('wrong-group', 'tiktok', 'unhand')) = 'ok' AND NOT pg_temp.one('wrong-group') -> 'posts' ? 'tiktok', 'ticked and unticked';
  ASSERT pg_temp.st(reel_post('wrong-group', 'myspace', 'hand')) = 'bad' AND pg_temp.st(reel_post('nope', 'tiktok', 'hand')) = 'gone', 'known places, known reels';
  -- The key is renewed; disconnecting forgets it.
  ASSERT pg_temp.st(reel_job_key(w, repeat('n', 60), 5184000)) = 'ok', 'renewing';
  ASSERT (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'instagram_key') = repeat('n', 60), 'renewed';
  ASSERT pg_temp.st(reel_post('wrong-group', 'instagram', 'line')) = 'ok' AND pg_temp.st(reel_connect(NULL, NULL, NULL)) = 'ok', 'disconnect';
  ASSERT reel_desk() -> 'line' = '[]' AND (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'instagram_key') = 'none' AND pg_temp.st(reel_job_take(w, true)) = 'nothing', 'forgotten';
  ASSERT pg_temp.st(reel_remove('wrong-group')) = 'ok', 'remove';
  ASSERT jsonb_array_length(reel_desk() -> 'reels') = 2, 'taken away';
  ASSERT NOT has_table_privilege('authenticated', 'reel_table', 'select') AND NOT has_function_privilege('authenticated', '_reel_put(jsonb, uuid)', 'execute') AND NOT has_function_privilege('anon', 'reel_desk()', 'execute'), 'shut';
  -- The files: an administrator adds, nobody else, and nobody changes one.
  PERFORM set_config('role', 'authenticated', true);
  INSERT INTO storage.objects (bucket_id, name) VALUES ('reels', 'two-heads/a.mp4');
  UPDATE storage.objects SET name = 'x' WHERE bucket_id = 'reels';
  ASSERT NOT FOUND, 'never changed';
  PERFORM pg_temp.as_user(2);
  BEGIN INSERT INTO storage.objects (bucket_id, name) VALUES ('reels', 'bad.mp4'); ASSERT false, 'staff only'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  PERFORM set_config('role', 'none', true);
END $t$;
