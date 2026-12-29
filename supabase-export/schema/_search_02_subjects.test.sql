-- Players 1-4 (dryrun/seed.sql). Player 4 is the Academix account.
SET LOCAL session_replication_role = replica;
-- The mirror leaves this column's own numbering out.
DO $$ BEGIN IF (SELECT attidentity FROM pg_attribute WHERE attrelid = 'feed_event_table'::regclass AND attname = 'event_id') = '' THEN ALTER TABLE feed_event_table ALTER COLUMN event_id ADD GENERATED ALWAYS AS IDENTITY; END IF; END $$;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO feed_topic_table (feed_topic, names, position) SELECT DISTINCT ON (feed_topic) feed_topic, jsonb_build_object('en', initcap(feed_topic), 'fr', initcap(feed_topic)), 1 FROM subject_table ON CONFLICT DO NOTHING;
INSERT INTO feed_setting_table (official) VALUES (pg_temp.u(4)) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
-- Accounting has a practice topic with 3 free questions; Physics has a topic and nothing to practise.
INSERT INTO topics_table (topics_id, topic_category_id, topics_identity, topics_visible, approval_status, topics_created_by, country_control, language_control, age_control, gender_control)
SELECT x.id::uuid, t.topic_category_id, jsonb_build_object('en', x.n), true, t.approval_status, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control
  FROM topics_table t, (VALUES ('00000000-0000-0000-0000-0000000000f5', 'Financial Accounting'), ('00000000-0000-0000-0000-0000000000f6', 'Physics')) x(id, n) WHERE t.topics_id = '00000000-0000-0000-0000-0000000000f1';
UPDATE subject_table s SET topics_id = t.topics_id FROM topics_table t WHERE t.topics_identity ->> 'en' = s.subject;
INSERT INTO question_type_table (question_type_id, question_type_identity, question_type_local_identity) VALUES ('00000000-0000-0000-0000-0000000000d7', '{"en":"One choice"}', 'QuestionType.one_choice');
INSERT INTO questions_table (questions_id, sort_created_id, sort_updated_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
SELECT ('00000000-0000-0000-0000-0000000003' || lpad(i::text, 2, '0'))::uuid, 's' || i, 's' || i, t.topics_id, gen_random_uuid(), '00000000-0000-0000-0000-0000000000d7', t.topic_category_id, jsonb_build_object('en', 'Ledger ' || i), true, CASE WHEN i = 12 THEN 'paid' ELSE 'practice' END,
       t.approval_status, t.topics_created_by, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control FROM topics_table t, generate_series(1, 12) i WHERE t.topics_id = '00000000-0000-0000-0000-0000000000f5';
INSERT INTO options_table (questions_id, options_identity) SELECT questions_id, '{"en":"Debit"}' FROM questions_table WHERE topics_id = '00000000-0000-0000-0000-0000000000f5';
UPDATE questions_table SET questions_pulled_at = now() WHERE questions_id = '00000000-0000-0000-0000-000000000311';
-- Twelve drafts, one published paid (12), one withdrawn (11), one too long for a card (10): nine left, so one quiz of five.
INSERT INTO question_bank_topic_table (bank_topic_id, bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('00000000-0000-0000-0000-0000000000fd', 'Financial Accounting', 'school', 'all', 'approved');
INSERT INTO question_bank_draft_table (bank_draft_id, bank_topic_id, bank_draft_subtopic, bank_draft_question, bank_draft_options, bank_draft_explanation, bank_draft_passed, bank_draft_sample, bank_draft_published_question_id)
SELECT ('00000000-0000-0000-0000-0000000004' || lpad(i::text, 2, '0'))::uuid, '00000000-0000-0000-0000-0000000000fd', 'Ledgers', CASE WHEN i = 10 THEN repeat('long ', 30) ELSE 'Ledger draft ' || i END,
       '[{"text":"Debit","correct":true},{"text":"Credit","correct":false}]', 'Why', true, false, ('00000000-0000-0000-0000-0000000003' || lpad(i::text, 2, '0'))::uuid FROM generate_series(1, 12) i;
SET LOCAL session_replication_role = origin;
CREATE FUNCTION pg_temp.quiz(p_title text, p_family text, n int, p_owner int DEFAULT 4) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v jsonb; BEGIN
  v := _share_insert_quiz(pg_temp.u(p_owner), p_title, (SELECT jsonb_agg(jsonb_build_object('body', p_title || ' q' || i, 'options', '[{"body":"Yes","correct":true},{"body":"No"}]'::jsonb)) FROM generate_series(1, n) i), 20, NULL, 1);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, pg_temp.u(p_owner), p_family, p_family, p_family, 'en', NULL);
  UPDATE feed_quiz_table SET checked_at = now() WHERE share_quiz_id = (v ->> 'quiz_id')::uuid; RETURN (v ->> 'quiz_id')::uuid; END $$;
CREATE FUNCTION pg_temp.found(p text) RETURNS text LANGUAGE sql AS $$ SELECT subject FROM _find_subjects(p) LIMIT 1 $$;

DO $t$
DECLARE r jsonb; c jsonb; v_acc uuid; v_eco uuid; v_have uuid[] := '{}'; v_last text; n int; k text; v_mine int := 0; v_total int := 0; v_twice int := 0; v_newer int := 0;
BEGIN
  ASSERT (SELECT count(*) FROM subject_table) = 50 AND NOT EXISTS (SELECT 1 FROM subject_table WHERE feed_topic IS DISTINCT FROM _feed_topic_of(subject)), 'fifty subjects, each in the family the feed gives it: ' || (SELECT string_agg(subject, ', ') FROM subject_table WHERE feed_topic IS DISTINCT FROM _feed_topic_of(subject));
  -- What people type.
  FOREACH k IN ARRAY ARRAY['accounting', 'accountant', 'Acounting', 'accountants', 'ICAN', 'book keeping ledger', 'waec accounting', 'accounting past questions', 'comptabilité'] LOOP ASSERT pg_temp.found(k) = 'Financial Accounting', k || ' => ' || coalesce(pg_temp.found(k), 'nothing'); END LOOP;
  ASSERT pg_temp.found('math') = 'Mathematics' AND pg_temp.found('maths') = 'Mathematics' AND pg_temp.found('phisics') = 'Physics' AND pg_temp.found('chem') = 'Chemistry', 'school subjects: ' || concat_ws(', ', coalesce(pg_temp.found('phisics'), 'nothing'), pg_temp.found('math'), pg_temp.found('maths'), pg_temp.found('phisics'), pg_temp.found('chem'));
  ASSERT pg_temp.found('afrobeats') = 'Nigerian Music' AND pg_temp.found('premier league') = 'World Football' AND pg_temp.found('super eagles') = 'Nigerian Football' AND pg_temp.found('coding') = 'Technology and Computing' AND pg_temp.found('nurse') IN ('Biology', 'The Human Body and Health'), 'everyday words';
  ASSERT pg_temp.found('chemestry') = 'Chemistry' AND pg_temp.found('goverment') = 'Government' AND pg_temp.found('litrature') IN ('Literature in English', 'Nigerian Literature and Writers') AND pg_temp.found('economiks') = 'Economics', 'misspelled: ' || concat_ws(', ', pg_temp.found('chemestry'), pg_temp.found('goverment'), pg_temp.found('litrature'), pg_temp.found('economiks'));
  ASSERT pg_temp.found('volcanoes of iceland zzz') IS NULL AND pg_temp.found('') IS NULL AND pg_temp.found('the past questions') IS NULL, 'nothing means nothing';
  ASSERT (SELECT count(*) FROM _find_subjects('waec')) >= 10, 'waec is every school subject';
  -- What a quiz is about.
  ASSERT _subject_of('Financial Accounting: Ledgers 2', 'money') = 'Financial Accounting' AND _subject_of('Accounting for beginners', 'money') = 'Financial Accounting' AND _subject_of('How well do you know Ada', 'world') IS NULL, 'titles';

  -- Filling: only read, short, free ones; never twice.
  r := _feed_fill(8);
  ASSERT (r ->> 'made')::int = 1 AND (SELECT count(*) FROM question_bank_draft_table WHERE bank_draft_feed = 'used') = 5 AND NOT EXISTS (SELECT 1 FROM question_bank_draft_table WHERE bank_draft_feed = 'used' AND right(bank_draft_id::text, 2) IN ('10', '11', '12')), 'one quiz of five: ' || r::text;
  SELECT share_quiz_id INTO v_acc FROM feed_quiz_table WHERE subject = 'Financial Accounting';
  ASSERT (SELECT checked_at IS NOT NULL AND feed_topic = 'money' FROM feed_quiz_table WHERE share_quiz_id = v_acc) AND (SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = v_acc) = 'Financial Accounting: Ledgers', 'its title: ' || (SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = v_acc);
  ASSERT (_feed_fill(8) ->> 'made')::int = 0, 'four left are not a quiz';

  FOR n IN 1..6 LOOP PERFORM pg_temp.quiz('Financial Accounting ' || n, 'money', 5); PERFORM pg_temp.quiz('Physics ' || n, 'science', 5); PERFORM pg_temp.quiz('Nollywood ' || n, 'nigeria', 5); PERFORM pg_temp.quiz('Marketing ' || n, 'money', 5); PERFORM pg_temp.quiz('World Football ' || n, 'football', 5); END LOOP;
  -- Searching.
  PERFORM pg_temp.as_user(2);
  FOREACH k IN ARRAY ARRAY['accountant', 'acounting', 'accounting'] LOOP
    r := feed_search('en', k);
    ASSERT r -> 'quizzes' -> 0 ->> 'subject' = 'Financial Accounting' AND jsonb_array_length(r -> 'quizzes') = 7 AND r -> 'topics' -> 0 ->> 'name' = 'Financial Accounting' AND r -> 'topics' -> 0 ->> 'id' = '00000000-0000-0000-0000-0000000000f5', k || ' => ' || left(r::text, 300);
  END LOOP;
  ASSERT feed_search('en', 'physics') -> 'topics' = '[]'::jsonb, 'a topic with nothing to practise is not offered';
  ASSERT feed_search('en', '') -> 'topics' = '[]'::jsonb AND (feed_search('en', '') ->> 'rising')::boolean, 'nothing typed: what is rising';
  PERFORM set_config('request.jwt.claims', '{"role":"anon"}', true);
  r := practice_public_topics('en', 'accountant');
  ASSERT jsonb_array_length(r -> 'topics') = 1 AND (r -> 'topics' -> 0 ->> 'questions')::int = 10, 'practice finds it for a visitor: ' || r::text;
  ASSERT jsonb_array_length(practice_public_topics('en', 'ACCOUNT') -> 'topics') = 1 AND jsonb_array_length(practice_public_topics('en', 'zzzz') -> 'topics') = 0 AND jsonb_array_length(practice_public_topics('en') -> 'topics') >= 1, 'by part of its name, nothing, and the whole list';
  -- Nothing in French yet: practice comes in English under French names, and a person's own round too.
  ASSERT jsonb_array_length(practice_public_topics('fr') -> 'topics') >= 1 AND practice_public_round('fr', '00000000-0000-0000-0000-0000000000f5') ->> 'status' = 'Practice.ready' AND practice_public_round('fr', '00000000-0000-0000-0000-0000000000f6') ->> 'status' = 'Practice.not_enough', 'French readers can practise';
  -- A shared question opens on itself; a wrong one, or none, on the first.
  SELECT s.share_quiz_code INTO k FROM share_quiz_table s WHERE s.share_quiz_id = (SELECT share_quiz_id FROM feed_quiz_table WHERE subject = 'Physics' LIMIT 1);
  ASSERT feed_public_quiz(k, 'en', left((SELECT q.share_question_id::text FROM share_question_table q JOIN share_quiz_table s USING (share_quiz_id) WHERE s.share_quiz_code = k AND q.share_question_body LIKE '% q3'), 8)) -> 'card' -> 'question' ->> 'body' LIKE '% q3', 'it opens on the third';
  ASSERT feed_public_quiz(k) -> 'card' -> 'question' ->> 'body' LIKE '% q1' AND feed_public_quiz(k, 'en', 'zzzz') -> 'card' = feed_public_quiz(k) -> 'card' AND feed_public_quiz(k, 'en', '00000000') -> 'card' = feed_public_quiz(k) -> 'card', 'and otherwise on the first';
  -- The visitor's feed can be asked for one subject.
  r := feed_public('en', 0, 'Financial Accounting');
  ASSERT jsonb_array_length(r -> 'cards') = 20 AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r -> 'cards') x WHERE x ->> 'subject' <> 'Financial Accounting'), 'one subject';
  ASSERT jsonb_array_length(feed_public('en', 0) -> 'cards') = 20 AND jsonb_array_length(feed_public(p_locale => 'en', p_page => 0) -> 'cards') = 20 AND jsonb_array_length(feed_public('en', 0, 'No such subject') -> 'cards') = 0, 'and everything, as before';

  -- Learning: practising accounting and answering it brings accounting, not the rest of "money".
  PERFORM pg_temp.as_user(2);
  INSERT INTO practice_round_table (users_id, topics_id, questions, locale) VALUES (pg_temp.u(2), '00000000-0000-0000-0000-0000000000f5', '{}', 'en');
  ASSERT (SELECT weight FROM feed_subject_taste_table WHERE users_id = pg_temp.u(2) AND subject = 'Financial Accounting') = 2, 'practice is an interest';
  FOR n IN 1..5 LOOP
    r := feed_next('en', 'you', v_have, '[]', NULL, 6);
    FOR c IN SELECT * FROM jsonb_array_elements(r -> 'cards') LOOP
      v_total := v_total + 1; v_have := v_have || (c -> 'question' ->> 'id')::uuid;
      IF c ->> 'subject' = 'Financial Accounting' THEN v_mine := v_mine + 1; END IF;
      IF c ->> 'subject' = v_last THEN v_twice := v_twice + 1; END IF;
      v_last := c ->> 'subject';
      PERFORM feed_sync(jsonb_build_array(jsonb_build_object('q', c -> 'question' ->> 'id', 'k', CASE WHEN c ->> 'subject' = 'Financial Accounting' THEN 'answer' ELSE 'skip' END, 'o', c -> 'question' ->> 'correct')));
    END LOOP;
  END LOOP;
  ASSERT v_total = 30 AND v_twice = 0, 'thirty cards, never the same subject twice running: ' || v_total || ', ' || v_twice;
  ASSERT v_mine BETWEEN 11 AND 15, 'about every other card is accounting: ' || v_mine;
  ASSERT (SELECT weight FROM feed_subject_taste_table WHERE users_id = pg_temp.u(2) AND subject = 'Marketing') < 0 AND (SELECT weight FROM feed_subject_taste_table WHERE users_id = pg_temp.u(2) AND subject = 'Financial Accounting') > 5, 'marketing is not accounting';
  -- Passed over: not again for three days after the LAST time, however long ago the first was. A quiz played whole stays away.
  UPDATE feed_seen_table SET seen_at = now() - interval '9 days' WHERE users_id = pg_temp.u(2);
  PERFORM feed_sync((SELECT jsonb_agg(jsonb_build_object('q', share_question_id, 'k', 'show')) FROM feed_seen_table WHERE users_id = pg_temp.u(2) AND answered_at IS NULL));
  ASSERT NOT EXISTS (SELECT 1 FROM feed_seen_table WHERE users_id = pg_temp.u(2) AND answered_at IS NULL AND seen_at < now() - interval '1 day'), 'seen again counts from now';
  SELECT share_quiz_id INTO v_eco FROM feed_quiz_table WHERE subject = 'Nollywood' LIMIT 1;
  INSERT INTO share_attempt_table (share_quiz_id, share_attempt_player, share_attempt_name, share_attempt_guest, share_attempt_order, share_attempt_done) VALUES (v_eco, pg_temp.u(2), 'Two', false, '{}', now());
  FOR n IN 1..3 LOOP ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(feed_next('en', 'you', '{}', '[]', NULL, 12) -> 'cards') x WHERE x ->> 'id' = v_eco::text), 'played whole'; END LOOP;
  -- Somebody who has told us nothing sees a mix.
  PERFORM pg_temp.as_user(3); SELECT count(DISTINCT x ->> 'subject') INTO n FROM jsonb_array_elements(feed_next('en') -> 'cards') x; ASSERT n >= 3, 'a mix: ' || n;
  -- Nothing private opens.
  ASSERT NOT has_table_privilege('authenticated', 'feed_subject_taste_table', 'select') AND NOT has_table_privilege('anon', 'subject_table', 'select') AND NOT has_function_privilege('authenticated', '_feed_fill(int)', 'execute')
     AND NOT has_function_privilege('anon', '_find_subjects(text)', 'execute') AND has_function_privilege('anon', 'feed_public(text,int,text)', 'execute') AND has_function_privilege('anon', 'feed_public_quiz(text,text,text)', 'execute') AND has_function_privilege('authenticated', 'feed_next(text,text,uuid[],jsonb,uuid,int)', 'execute'), 'who may call what';
END $t$;
