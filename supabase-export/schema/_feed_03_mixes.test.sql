-- Players 1-4 (dryrun/seed.sql). Player 4 is the Academix account.
SET LOCAL session_replication_role = replica;
-- The mirror leaves this column's own numbering out.
DO $$ BEGIN IF (SELECT attidentity FROM pg_attribute WHERE attrelid = 'feed_event_table'::regclass AND attname = 'event_id') = '' THEN ALTER TABLE feed_event_table ALTER COLUMN event_id ADD GENERATED ALWAYS AS IDENTITY; END IF; END $$;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
-- The mirror has no rows of its own: one subject, and the topics used below.
INSERT INTO feed_topic_table (feed_topic, names, position) SELECT k, jsonb_build_object('en', initcap(k)), 1 FROM unnest(ARRAY['nigeria', 'money']) k ON CONFLICT DO NOTHING;
INSERT INTO subject_table (subject, feed_topic, names, words) VALUES ('Financial Accounting', 'money', 'financial accounting', 'ledger debit credit'), ('Physics', 'nigeria', 'physics', 'force') ON CONFLICT DO NOTHING;
INSERT INTO feed_topic_table (feed_topic, names, position) SELECT DISTINCT ON (feed_topic) feed_topic, jsonb_build_object('en', initcap(feed_topic), 'fr', initcap(feed_topic)), 1 FROM subject_table ON CONFLICT DO NOTHING;
INSERT INTO feed_setting_table (official) VALUES (pg_temp.u(4)) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
-- Accounting has a practice topic with 3 free questions; Physics has a topic and nothing to practise.
INSERT INTO topics_table (topics_id, topic_category_id, topics_identity, topics_visible, approval_status, topics_created_by, country_control, language_control, age_control, gender_control)
SELECT x.id::uuid, t.topic_category_id, jsonb_build_object('en', x.n), true, t.approval_status, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control
  FROM topics_table t, (VALUES ('00000000-0000-0000-0000-0000000000f5', 'Financial Accounting'), ('00000000-0000-0000-0000-0000000000f6', 'Physics')) x(id, n) WHERE t.topics_id = '00000000-0000-0000-0000-0000000000f1';
UPDATE subject_table s SET topics_id = t.topics_id FROM topics_table t WHERE t.topics_identity ->> 'en' = s.subject;
INSERT INTO question_type_table (question_type_id, question_type_identity, question_type_local_identity) VALUES ('00000000-0000-0000-0000-0000000000d7', '{"en":"One choice"}', 'QuestionType.one_choice');
INSERT INTO questions_table (questions_id, sort_created_id, sort_updated_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
SELECT ('00000000-0000-0000-0000-0000000003' || lpad(i::text, 2, '0'))::uuid, 's' || i, 's' || i, t.topics_id, gen_random_uuid(), '00000000-0000-0000-0000-0000000000d7', t.topic_category_id, jsonb_build_object('en', 'Ledger ' || i), true, CASE WHEN i IN (12, 13) THEN 'paid' ELSE 'practice' END,
       t.approval_status, t.topics_created_by, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control FROM topics_table t, generate_series(1, 40) i WHERE t.topics_id = '00000000-0000-0000-0000-0000000000f5';
INSERT INTO options_table (questions_id, options_identity) SELECT questions_id, '{"en":"Debit"}' FROM questions_table WHERE topics_id = '00000000-0000-0000-0000-0000000000f5';
UPDATE questions_table SET questions_pulled_at = now() WHERE questions_id = '00000000-0000-0000-0000-000000000311';
-- Twelve drafts, one published paid (12), one withdrawn (11), one too long for a card (10): nine left, so one quiz of five.
INSERT INTO question_bank_topic_table (bank_topic_id, bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('00000000-0000-0000-0000-0000000000fd', 'Financial Accounting', 'school', 'all', 'approved');
INSERT INTO question_bank_draft_table (bank_draft_id, bank_topic_id, bank_draft_subtopic, bank_draft_question, bank_draft_options, bank_draft_explanation, bank_draft_passed, bank_draft_sample, bank_draft_published_question_id)
SELECT ('00000000-0000-0000-0000-0000000004' || lpad(i::text, 2, '0'))::uuid, '00000000-0000-0000-0000-0000000000fd', 'Ledgers', CASE WHEN i = 10 THEN repeat('long ', 30) ELSE 'Ledger draft ' || i END,
       '[{"text":"Debit","correct":true},{"text":"Credit","correct":false}]', 'Why', true, false, ('00000000-0000-0000-0000-0000000003' || lpad(i::text, 2, '0'))::uuid FROM generate_series(1, 40) i;
UPDATE question_bank_draft_table SET bank_draft_difficulty = CASE WHEN right(bank_draft_id::text, 2)::int < 10 THEN 'easy' WHEN right(bank_draft_id::text, 2)::int < 28 THEN 'medium' ELSE 'hard' END;
SET LOCAL session_replication_role = origin;

CREATE FUNCTION pg_temp.hardness(p uuid) RETURNS text LANGUAGE sql AS $$ SELECT string_agg(left(d.bank_draft_difficulty, 1), '' ORDER BY q.share_question_position) FROM share_question_table q JOIN question_bank_draft_table d ON d.bank_draft_question = q.share_question_body WHERE q.share_quiz_id = p $$;
DO $t$
DECLARE r jsonb; v_climb uuid; v_blind uuid; v_code text; v_q jsonb; v_seen text := ''; v_total int; i int; v_first uuid; v_opt uuid;
BEGIN
  r := _feed_mix(1);
  ASSERT (r ->> 'made')::int = 2, 'a climb and a no peeking: ' || r::text;
  SELECT share_quiz_id INTO v_climb FROM feed_quiz_table WHERE style = 'climb'; SELECT share_quiz_id INTO v_blind FROM feed_quiz_table WHERE style = 'blind';
  ASSERT pg_temp.hardness(v_climb) = 'eeemmmmhhh', 'easy first, hard last: ' || pg_temp.hardness(v_climb);
  ASSERT (SELECT count(*) FROM share_question_table WHERE share_quiz_id = v_blind) = 7 AND (SELECT share_quiz_seconds FROM share_quiz_table WHERE share_quiz_id = v_climb) = 25, 'sizes and clocks';
  ASSERT (SELECT count(*) FROM question_bank_draft_table WHERE bank_draft_feed = 'used') = 17 AND NOT EXISTS (SELECT 1 FROM question_bank_draft_table WHERE bank_draft_feed = 'used' AND right(bank_draft_id::text, 2) IN ('10', '11', '12', '13')), 'never a paid, withdrawn or too long one';
  ASSERT (_feed_mix(1) ->> 'made')::int = 0, 'running it again makes nothing';
  ASSERT (_feed_mix(2) ->> 'made')::int = 2, 'a second of each';
  ASSERT (SELECT count(*) = count(DISTINCT share_question_body) FROM share_question_table q JOIN feed_quiz_table f USING (share_quiz_id) WHERE f.style <> 'quick'), 'no question twice';
  ASSERT (SELECT count(DISTINCT share_quiz_title) FROM share_quiz_table WHERE share_quiz_title LIKE 'Financial Accounting:%') = 4, 'four names';
  -- Written ones: true or false.
  r := feed_post_official('True or false: Nigeria', 'nigeria', (SELECT jsonb_agg(jsonb_build_object('body', 'Fact ' || n, 'options', '[{"body":"True","correct":true},{"body":"False"}]'::jsonb)) FROM generate_series(1, 10) n), 'en', 'fire');
  ASSERT r ->> 'status' = 'Feed.ok' AND (SELECT s.share_quiz_seconds = 10 AND f.style = 'fire' AND f.checked_at IS NOT NULL FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) WHERE share_quiz_id = (r ->> 'quiz')::uuid), 'ten seconds each';
  ASSERT feed_post_official('True or false: Nigeria', 'nigeria', '[]', 'en', 'fire') ->> 'status' = 'Feed.already', 'once';
  -- The phone is told how to play it, a visitor too, and the kinds take turns.
  FOR i IN 1..12 LOOP PERFORM feed_post_official('Quick ' || i, 'nigeria', (SELECT jsonb_agg(jsonb_build_object('body', 'Quick ' || i || ' ' || n, 'options', '[{"body":"A","correct":true},{"body":"B"}]'::jsonb)) FROM generate_series(1, 5) n)); END LOOP;
  r := feed_public('en', 0);
  ASSERT jsonb_array_length(r -> 'cards') = 20 AND (SELECT count(DISTINCT c ->> 'style') FROM jsonb_array_elements(r -> 'cards') WITH ORDINALITY x (c, n) WHERE n <= 10) = 4, 'every kind within ten cards: ' || (SELECT string_agg(c ->> 'style', ' ') FROM jsonb_array_elements(r -> 'cards') c);
  ASSERT NOT EXISTS (SELECT 1 FROM (SELECT c ->> 'style' AS a, lead(c ->> 'style') OVER (ORDER BY n) AS b FROM jsonb_array_elements(r -> 'cards') WITH ORDINALITY x (c, n) WHERE n <= 10) y WHERE a = b AND a <> 'quick'), 'two climbs never follow each other: ' || (SELECT string_agg(c ->> 'style', ' ') FROM jsonb_array_elements(r -> 'cards') c);
  -- A climb is played from the bottom up, whichever question was answered in the feed.
  PERFORM pg_temp.as_user(2);
  SELECT share_quiz_code INTO v_code FROM share_quiz_table WHERE share_quiz_id = v_climb;
  SELECT q.share_question_id, o.share_option_id INTO v_first, v_opt FROM share_question_table q JOIN share_option_table o USING (share_question_id) WHERE q.share_quiz_id = v_climb AND q.share_question_position = 6 AND o.share_option_is_correct;
  r := share_start(v_code, NULL, jsonb_build_object('q', v_first, 'o', v_opt, 'ms', 1200));
  ASSERT (SELECT array_agg(q.share_question_position ORDER BY x.n) FROM share_attempt_table a, unnest(a.share_attempt_order) WITH ORDINALITY x (id, n) JOIN share_question_table q ON q.share_question_id = x.id WHERE a.share_quiz_id = v_climb AND a.share_attempt_player = pg_temp.u(2)) = ARRAY[6, 1, 2, 3, 4, 5, 7, 8, 9, 10]::smallint[], 'the one they had, then up';
  ASSERT feed_next('en', 'you') -> 'cards' -> 0 ? 'style', 'members too';
  ASSERT NOT has_function_privilege('authenticated', '_feed_mix(int)', 'execute') AND NOT has_function_privilege('anon', 'feed_post_official(text, text, jsonb, text, text)', 'execute'), 'nobody else makes them';
END $t$;
