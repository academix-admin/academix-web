-- Player 4 is the examiner and the Academix account (dryrun/seed.sql).
SET session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO roles_table (roles_id, roles_checker, roles_identity, roles_level) VALUES ('00000000-0000-0000-0000-0000000000a9', 'Roles.administrator', '{"en":"Admin"}', 9);
UPDATE users_table SET roles_id = '00000000-0000-0000-0000-0000000000a9' WHERE users_id = pg_temp.u(4);
INSERT INTO question_bank_topic_table (bank_topic_id, bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('00000000-0000-0000-0000-0000000000fe', 'Nigerian Football', 'school', 'all', 'approved');
INSERT INTO question_bank_draft_table (bank_draft_id, bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_explanation, bank_draft_passed, bank_draft_sample, bank_draft_published_question_id)
SELECT ('00000000-0000-0000-0000-0000000001' || lpad(i::text, 2, '0'))::uuid, '00000000-0000-0000-0000-0000000000fe', 'Draft ' || i, '[{"text":"A","correct":true},{"text":"B","correct":false}]', 'Why', true, false,
       CASE WHEN i <= 8 THEN ('00000000-0000-0000-0000-0000000002' || lpad(i::text, 2, '0'))::uuid END FROM generate_series(1, 10) i;
DO $$ DECLARE c text; BEGIN   -- only the two columns that matter here
  FOR c IN SELECT column_name FROM information_schema.columns WHERE table_schema = 'public' AND table_name = 'questions_table' AND is_nullable = 'NO' AND column_default IS NULL AND column_name <> 'questions_id' LOOP
    EXECUTE format('ALTER TABLE questions_table ALTER COLUMN %I DROP NOT NULL', c);
  END LOOP;
END $$;
INSERT INTO questions_table (questions_id, questions_bank, questions_pulled_at)
SELECT ('00000000-0000-0000-0000-0000000002' || lpad(i::text, 2, '0'))::uuid, CASE WHEN i <= 5 THEN 'practice' ELSE 'paid' END, CASE WHEN i = 5 THEN now() END FROM generate_series(1, 8) i;
INSERT INTO feed_topic_table (feed_topic, names, position) VALUES ('football', '{"en":"Football"}', 1), ('music', '{"en":"Music"}', 2) ON CONFLICT DO NOTHING;   -- the mirror has no rows
INSERT INTO feed_setting_table (official) VALUES (NULL) ON CONFLICT DO NOTHING;
SET session_replication_role = origin;
DO $t$
DECLARE r jsonb; v_q jsonb := (SELECT jsonb_agg(jsonb_build_object('body', 'Q' || i || '?', 'note', 'Because', 'options', '[{"body":"Yes","correct":true},{"body":"No","correct":false}]'::jsonb)) FROM generate_series(1, 5) i);
BEGIN
  ASSERT _feed_topic_of('Nigerian Football') = 'football' AND _feed_topic_of('Nigerian Food') = 'food' AND _feed_topic_of('Nigerian Geography') = 'nigeria' AND _feed_topic_of('Nigerian Literature and Writers') = 'words'
     AND _feed_topic_of('World History') = 'world' AND _feed_topic_of('Biology') = 'science', 'each subject to its topic';
  PERFORM pg_temp.as_user(4);
  r := feed_check_queue('football');
  -- 1 to 4: free practice. 5: pulled. 6 to 8: paid. 9, 10: not in the bank yet.
  ASSERT (SELECT array_agg(x ->> 'question' ORDER BY x ->> 'question') FROM jsonb_array_elements(r -> 'items') x) = ARRAY['Draft 1', 'Draft 10', 'Draft 2', 'Draft 3', 'Draft 4', 'Draft 9'], 'never a paid or pulled one: ' || r::text;
  ASSERT feed_post_official('Test quiz', 'football', v_q) ->> 'status' = 'Feed.no_official', 'no account yet';
  UPDATE feed_setting_table SET official = pg_temp.u(4);
  ASSERT feed_check_decide('00000000-0000-0000-0000-000000000106', true) ->> 'status' = 'Feed.gone', 'a paid one is refused by id too';
  FOR i IN 1..4 LOOP ASSERT feed_check_decide(('00000000-0000-0000-0000-00000000010' || i)::uuid, true) ->> 'posted' = 'false', 'good'; END LOOP;
  ASSERT feed_check_decide('00000000-0000-0000-0000-000000000109', true) ->> 'posted' = 'true', 'five make a quiz';
  ASSERT (SELECT feed_topic = 'football' AND checked_at IS NOT NULL FROM feed_quiz_table), 'in its own topic, with the shield';

  r := feed_post_official('Test quiz', 'music', v_q);
  ASSERT r ->> 'status' = 'Feed.ok' AND (SELECT checked_at IS NOT NULL AND maker = pg_temp.u(4) AND scene = 'music' FROM feed_quiz_table WHERE share_quiz_id = (r ->> 'quiz')::uuid), 'posted: ' || r::text;
  ASSERT feed_post_official(' Test quiz ', 'music', v_q) ->> 'status' = 'Feed.already', 'never twice';
  BEGIN PERFORM feed_post_official('Four', 'music', v_q - 0); ASSERT false, 'four'; EXCEPTION WHEN raise_exception THEN ASSERT SQLERRM = 'share_invalid_quiz', SQLERRM; END;
  ASSERT NOT has_function_privilege('authenticated', 'public.feed_post_official(text,text,jsonb,text)', 'execute') AND NOT has_function_privilege('anon', 'public.feed_post_official(text,text,jsonb,text)', 'execute'), 'nobody posts as Academix';
  PERFORM pg_temp.as_user(1);
  ASSERT feed_check_queue() ->> 'status' = 'Feed.not_allowed', 'examiners only';
END $t$;
