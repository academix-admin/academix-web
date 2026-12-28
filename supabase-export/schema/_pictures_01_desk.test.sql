-- Players 1-4 (dryrun/seed.sql). Player 4 is the examiner.
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Admin"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(4);
INSERT INTO feed_topic_table (feed_topic, names, position) VALUES ('football', '{"en":"Football"}', 1) ON CONFLICT DO NOTHING;
SET session_replication_role = origin;
DO $$ DECLARE c text; BEGIN   -- the made-up players speak a language the seed has no row for
  FOR c IN SELECT conname FROM pg_constraint WHERE conrelid = 'users_table'::regclass AND contype = 'f' LOOP EXECUTE format('ALTER TABLE users_table DROP CONSTRAINT %I', c); END LOOP;
END $$;
DO $t$
DECLARE r jsonb; a text[]; v text; i int;
  q jsonb := '[{"body":"Who won?","options":[{"body":"Yes","correct":true},{"body":"No"}]}]';
  pic text := 'https://iewqfmkngcgayxbbnpiz.supabase.co/storage/v1/object/public/pictures/' || pg_temp.u(4) || '/11111111-2222-4333-8444-555555555555.jpg';
BEGIN
  -- Posting: the same picture asked for again is dressed another way, for this maker and for others.
  PERFORM pg_temp.as_user(1);
  FOR i IN 1..3 LOOP PERFORM feed_make('Quiz ' || i, q, 'football', 'trophy-1r', 'music-0c'); END LOOP;
  PERFORM pg_temp.as_user(2);
  PERFORM feed_make('Quiz 4', q, 'football', 'trophy-1r', 'music-0c');
  PERFORM feed_make('Quiz 5', q, 'football', 'football', 'football');   -- a phone that hasn't updated
  RESET ROLE;
  SELECT array_agg(scene ORDER BY scene) INTO a FROM feed_quiz_table f WHERE scene LIKE 'trophy%';
  ASSERT a = ARRAY['trophy-00', 'trophy-01', 'trophy-02', 'trophy-1r'], 'each its own: ' || a::text;
  ASSERT (SELECT count(*) FROM feed_quiz_table WHERE scene = 'football' AND beat = 'football') = 1, 'the old way still posts';
  -- A picture used by somebody else more than a month ago is free again; the maker's own never is.
  UPDATE feed_quiz_table SET published_at = now() - interval '40 days';
  ASSERT _feed_free_scene(pg_temp.u(3), 'trophy-1r') = 'trophy-1r' AND _feed_free_scene(pg_temp.u(1), 'trophy-1r') <> 'trophy-1r', 'a month';
  ASSERT _feed_free_scene(pg_temp.u(3), 'football') = 'football', 'no code, no change';
  PERFORM pg_temp.as_user(1);
  FOREACH v IN ARRAY ARRAY['trophy-', 'trophy-1', 'trophy-1rr', 'Trophy-1r', 'trophy_1r', '<svg>', 'x'] LOOP
    BEGIN PERFORM feed_make('Quiz', q, 'football', v, 'music-0c'); ASSERT false, 'bad picture let in: ' || v; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'feed_picture_needed', SQLERRM; END;
  END LOOP;
  BEGIN PERFORM feed_make('Quiz', q, 'football', 'trophy-1r', 'music-0'); ASSERT false, 'bad beat'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'feed_beat_needed', SQLERRM; END;

  -- The desk: staff only.
  ASSERT picture_desk() ->> 'status' = 'Pictures.not_allowed' AND picture_desk_set('place', 'roles', 'trophy-1r') ->> 'status' = 'Pictures.not_allowed', 'not staff';
  ASSERT NOT has_table_privilege('authenticated', 'picture_desk_table', 'SELECT') AND NOT has_table_privilege('anon', 'picture_desk_table', 'INSERT') AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'picture_desk_table'::regclass), 'the table is closed';
  PERFORM pg_temp.as_user(4);
  r := picture_desk(); ASSERT r ->> 'status' = 'Pictures.ok' AND jsonb_array_length(r -> 'quizzes') = 5 AND r -> 'chosen' = '[]', 'the desk: ' || left(r::text, 300);
  ASSERT picture_desk_public() = '{"places": {}, "words": []}', 'nothing chosen: ' || picture_desk_public()::text;
  ASSERT picture_desk_set('place', 'guide_play', 'trophy-1r') = '{"status": "Pictures.ok", "was": {"picture": null, "beat": null}}', 'first';
  ASSERT picture_desk_set('place', 'guide_play', pic) -> 'was' ->> 'picture' = 'trophy-1r', 'says what was there';
  ASSERT picture_desk_set('word', '  Premier League ', 'jersey-0a', 'football-03') ->> 'status' = 'Pictures.ok', 'a word';
  r := picture_desk_public();
  ASSERT r -> 'places' ->> 'guide_play' = pic AND r -> 'words' = '[{"b": "football-03", "p": "jersey-0a", "w": "premier league"}]', 'the newest counts: ' || r::text;
  ASSERT picture_desk() -> 'chosen' -> 0 ->> 'key' = 'premier league' AND picture_desk() -> 'chosen' -> 0 ->> 'by' IS NOT NULL, 'who and what';
  PERFORM picture_desk_set('place', 'guide_play', 'trophy-1r'); PERFORM picture_desk_set('place', 'guide_play', 'trophy-1r');
  PERFORM picture_desk_set('word', 'premier league');
  r := picture_desk_public(); ASSERT r -> 'places' ->> 'guide_play' = 'trophy-1r' AND r -> 'words' = '[]', 'undone and put back: ' || r::text;
  FOREACH v IN ARRAY ARRAY['javascript:alert(1)', 'https://evil.com/a.jpg', 'http://iewqfmkngcgayxbbnpiz.supabase.co/x.jpg', pic || '?x=1', '<svg onload=1>', 'trophy-1'] LOOP
    ASSERT picture_desk_set('place', 'roles', v) ->> 'status' = 'Pictures.bad', 'let in: ' || v;
  END LOOP;
  ASSERT picture_desk_set('page', 'roles', 'trophy-1r') ->> 'status' = 'Pictures.bad' AND picture_desk_set('place', 'x', 'trophy-1r') ->> 'status' = 'Pictures.bad' AND picture_desk_set(NULL, NULL) ->> 'status' = 'Pictures.bad', 'bad asks';
  RESET ROLE;
  ASSERT (SELECT count(*) FROM picture_desk_table WHERE key = 'guide_play') = 3, 'nothing twice, nothing lost';
  ASSERT NOT has_function_privilege('anon', 'picture_desk(text)', 'EXECUTE') AND NOT has_function_privilege('authenticated', '_feed_free_scene(uuid, text)', 'EXECUTE') AND has_function_privilege('anon', 'picture_desk_public()', 'EXECUTE'), 'who may ask';
END $t$;
