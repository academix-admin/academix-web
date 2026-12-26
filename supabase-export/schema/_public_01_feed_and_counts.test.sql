-- Players 1-4 (dryrun/seed.sql). Player 4 wrote the 12 questions and is the Academix account.
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO feed_topic_table (feed_topic, names, position) VALUES ('football', '{"en":"Football","fr":"Football"}', 1), ('music', '{"en":"Music"}', 2) ON CONFLICT DO NOTHING;
INSERT INTO feed_setting_table (official) VALUES (pg_temp.u(4)) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
SET session_replication_role = origin;
DO $$ DECLARE c text; BEGIN
  FOR c IN SELECT conname FROM pg_constraint WHERE conrelid = 'users_table'::regclass AND contype = 'f' LOOP EXECUTE format('ALTER TABLE users_table DROP CONSTRAINT %I', c); END LOOP;
END $$;
DO $t$
DECLARE r jsonb; p jsonb; v_ids uuid[]; v_quiz uuid; v_code text; i int; v_seen text;
  v_q jsonb := '[{"body":"First one?","note":"Because","options":[{"body":"Yes","correct":true},{"body":"No"}]},{"body":"Second one?","options":[{"body":"Up"},{"body":"Down","correct":true}]}]';
BEGIN
  -- The kept counts, against counting the bank
  ASSERT (SELECT (n, good, practice) = (12, 12, 0) FROM topic_count_table), 'topic counts: ' || coalesce((SELECT k::text FROM topic_count_table k), 'none');
  ASSERT (SELECT approved FROM maker_count_table WHERE users_id = pg_temp.u(4)) = 12, 'maker count';
  PERFORM pg_temp.as_user(1);
  r := host_page('en', pg_temp.u(4));
  ASSERT (r ->> 'approved_questions')::int = 12 AND r -> 'topics' -> 0 ->> 'questions' = '12' AND r -> 'badges' ? 'Badge.ten_questions' AND NOT r -> 'badges' ? 'Badge.hundred_plays', 'maker page: ' || r::text;
  ASSERT host_page('en', pg_temp.u(2)) ->> 'approved_questions' = '0' AND host_page('en', pg_temp.u(2)) ->> 'followers' = '0', 'someone who made nothing';
  INSERT INTO users_followers_table (users_id, users_creator_id) VALUES (pg_temp.u(1), pg_temp.u(4)), (pg_temp.u(2), pg_temp.u(4));
  ASSERT host_page('en', pg_temp.u(4)) ->> 'followers' = '2', 'a follow counts at once';
  SET LOCAL session_replication_role = replica;
  UPDATE questions_table SET approval_status = '{"en":"Approval.declined"}' WHERE questions_identity ->> 'en' = 'Question 1';
  SET LOCAL session_replication_role = origin;
  PERFORM _count_roll(true);
  ASSERT (SELECT (n, good) = (12, 11) FROM topic_count_table) AND (SELECT (approved, followers) = (11, 2) FROM maker_count_table WHERE users_id = pg_temp.u(4)), 'counted again';
  SET LOCAL session_replication_role = replica;
  UPDATE questions_table SET approval_status = '{"en":"Approval.declined"}'; SET LOCAL session_replication_role = origin; PERFORM _count_roll(true);
  ASSERT (SELECT approved FROM maker_count_table WHERE users_id = pg_temp.u(4)) = 0, 'down to nothing';
  SELECT seen INTO v_seen FROM count_roll_table;
  ASSERT v_seen IS NOT NULL, 'remembers where it was';

  -- The feed without an account
  ASSERT feed_public('en') = '{"status":"Feed.ok","cards":[],"more":false}', 'nothing yet: ' || feed_public('en')::text;
  FOR i IN 1..3 LOOP
    PERFORM pg_temp.as_user(CASE WHEN i = 3 THEN 1 ELSE 4 END);
    v_ids := v_ids || (feed_make('Quiz ' || i, v_q, CASE WHEN i = 2 THEN 'music' ELSE 'football' END, 'football', 'football') ->> 'quiz_id')::uuid;
  END LOOP;
  UPDATE feed_quiz_table SET checked_at = now() WHERE share_quiz_id = ANY (v_ids[1:2]);
  UPDATE feed_quiz_table SET checked_at = NULL WHERE share_quiz_id = v_ids[3];
  PERFORM set_config('request.jwt.claims', '', false);                       -- nobody signed in
  r := feed_public('en');
  ASSERT jsonb_array_length(r -> 'cards') = 4 AND r ->> 'more' = 'false' AND NOT r::text ~ v_ids[3]::text, 'two checked quizzes, two questions each, not the new one: ' || jsonb_array_length(r -> 'cards');
  ASSERT (SELECT count(DISTINCT c -> 'question' ->> 'id') FROM jsonb_array_elements(r -> 'cards') c) = 4, 'never the same question twice';
  ASSERT r -> 'cards' -> 0 ->> 'topic' <> r -> 'cards' -> 1 ->> 'topic', 'subjects take turns';
  p := r -> 'cards' -> 0;
  ASSERT p ->> 'liked' = 'false' AND p -> 'maker' ->> 'me' = 'false' AND p -> 'maker' ->> 'following' = 'false' AND p ->> 'played' = 'false' AND p ->> 'asked' IS NULL AND p ->> 'code' IS NOT NULL, 'about nobody: ' || p::text;
  ASSERT (SELECT count(*) FROM jsonb_array_elements(p -> 'question' -> 'options') o WHERE o ->> 'id' = p -> 'question' ->> 'correct') = 1 AND NOT r::text ILIKE '%test.invalid%', 'can be marked, tells nothing private';
  ASSERT feed_public('en') = r AND feed_public('fr') -> 'cards' -> 0 ->> 'id' = p ->> 'id', 'the same for everyone; French falls back';
  ASSERT feed_public('en', -5) = r AND feed_public(NULL, NULL) = r AND jsonb_array_length(feed_public('en', 9999) -> 'cards') = 0, 'odd pages';
  UPDATE feed_quiz_table SET shows = 30 WHERE share_quiz_id = v_ids[3];
  ASSERT feed_public('en')::text ~ v_ids[3]::text, 'a person''s quiz once 30 have seen it';
  INSERT INTO feed_mark_table (users_id, share_quiz_id, kind) VALUES (pg_temp.u(2), v_ids[3], 'report');
  ASSERT NOT feed_public('en')::text ~ v_ids[3]::text, 'not while someone reports it';

  -- One quiz by its link
  SELECT share_quiz_code INTO v_code FROM share_quiz_table WHERE share_quiz_id = v_ids[3];
  r := feed_public_quiz(' ' || upper(v_code) || ' ');
  ASSERT r ->> 'status' = 'Feed.ok' AND r -> 'card' -> 'question' ->> 'body' = 'First one?' AND jsonb_array_length(r -> 'answers') = 2 AND r -> 'answers' -> 1 ->> 'words' = 'Down', 'opened: ' || r::text;
  UPDATE feed_quiz_table SET hidden_at = now() WHERE share_quiz_id = ANY (v_ids);
  ASSERT feed_public_quiz(v_code) ->> 'status' = 'Feed.gone' AND feed_public_quiz(NULL) ->> 'status' = 'Feed.gone' AND jsonb_array_length(feed_public('en') -> 'cards') = 0, 'hidden is gone';
  ASSERT has_function_privilege('anon', 'feed_public(text,int)', 'EXECUTE') AND NOT has_function_privilege('anon', '_feed_public_card(uuid,int,int,text)', 'EXECUTE')
     AND NOT has_function_privilege('authenticated', '_count_roll(boolean)', 'EXECUTE') AND NOT has_table_privilege('authenticated', 'maker_count_table', 'SELECT'), 'who may ask';
END $t$;
