-- Player 4 is the Academix account. Five free questions in a part whose whole title is over 72 letters.
SET LOCAL session_replication_role = replica;
INSERT INTO auth.users (id) SELECT pg_temp.u(i) FROM generate_series(1, 4) i ON CONFLICT DO NOTHING;
INSERT INTO feed_topic_table (feed_topic, names, position) VALUES ('nigeria', '{"en":"Nigeria","fr":"Nigeria"}', 1) ON CONFLICT DO NOTHING;
INSERT INTO subject_table (subject, feed_topic, names, words) VALUES ('Nigerian Government and Constitution', 'nigeria', '{"en":"Nigerian Government and Constitution"}', 'constitution') ON CONFLICT DO NOTHING;
INSERT INTO feed_setting_table (official) VALUES (pg_temp.u(4)) ON CONFLICT (one) DO UPDATE SET official = excluded.official;
INSERT INTO question_type_table (question_type_id, question_type_identity, question_type_local_identity) VALUES ('00000000-0000-0000-0000-0000000000d7', '{"en":"One choice"}', 'QuestionType.one_choice');
INSERT INTO questions_table (questions_id, sort_created_id, sort_updated_id, topics_id, question_time_id, question_type_id, topic_category_id, questions_identity, questions_visible, questions_bank, approval_status, questions_created_by, questions_reviewed_by, country_control, language_control, age_control, gender_control)
SELECT ('00000000-0000-0000-0000-0000000003' || lpad(i::text, 2, '0'))::uuid, 's' || i, 's' || i, t.topics_id, gen_random_uuid(), '00000000-0000-0000-0000-0000000000d7', t.topic_category_id, jsonb_build_object('en', 'Law ' || i), true, 'practice',
       t.approval_status, t.topics_created_by, t.topics_created_by, t.country_control, t.language_control, t.age_control, t.gender_control FROM topics_table t, generate_series(1, 5) i WHERE t.topics_id = '00000000-0000-0000-0000-0000000000f1';
INSERT INTO question_bank_topic_table (bank_topic_id, bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('00000000-0000-0000-0000-0000000000fd', 'Nigerian Government and Constitution', 'school', 'all', 'approved');
INSERT INTO question_bank_draft_table (bank_draft_id, bank_topic_id, bank_draft_subtopic, bank_draft_question, bank_draft_options, bank_draft_explanation, bank_draft_passed, bank_draft_sample, bank_draft_published_question_id)
SELECT ('00000000-0000-0000-0000-0000000004' || lpad(i::text, 2, '0'))::uuid, '00000000-0000-0000-0000-0000000000fd', 'Constitutional Amendments in Nigeria', 'Law draft ' || i,
       '[{"text":"Yes","correct":true},{"text":"No","correct":false}]', 'Why', true, false, ('00000000-0000-0000-0000-0000000003' || lpad(i::text, 2, '0'))::uuid FROM generate_series(1, 5) i;
SET LOCAL session_replication_role = origin;

DO $t$
DECLARE v uuid; r jsonb;
BEGIN
  ASSERT _feed_title('Physics', 'Physics') = 'Physics' AND _feed_title('Physics', 'Waves') = 'Physics: Waves'
     AND _feed_title('Nigerian Government and Constitution', 'Constitutional Amendments in Nigeria') = 'Constitutional Amendments in Nigeria'
     AND _feed_title('X', repeat('word ', 20) || 'end') !~ '(wor|wo|w)$' AND char_length(_feed_title('X', repeat('word ', 20))) <= 72, 'whole words';
  r := _feed_fill(8);
  SELECT share_quiz_id INTO v FROM feed_quiz_table WHERE subject = 'Nigerian Government and Constitution';
  ASSERT (r ->> 'made')::int = 1 AND (SELECT share_quiz_title FROM share_quiz_table WHERE share_quiz_id = v) = 'Constitutional Amendments in Nigeria', 'a new one: ' || r::text;
  ASSERT (SELECT search_text LIKE '%nigerian government%' FROM feed_search_table WHERE share_quiz_id = v), 'found by its subject too';
  -- As it was made live: cut.
  UPDATE share_quiz_table SET share_quiz_title = 'Nigerian Government and Constitution: Constitutional Amendments in Niger' WHERE share_quiz_id = v;
END $t$;
WITH parts AS (
  SELECT DISTINCT x.subject, btrim(d.bank_draft_subtopic) AS part FROM question_bank_draft_table d JOIN question_bank_topic_table b USING (bank_topic_id) JOIN subject_table x ON x.subject = b.bank_topic_name
   WHERE d.bank_draft_feed = 'used' AND char_length(x.subject || ': ' || btrim(d.bank_draft_subtopic)) > 72
), named AS (
  SELECT q.share_quiz_id, min(_feed_title(p.subject, p.part)) || substr(q.share_quiz_title, 73) AS title
    FROM feed_quiz_table f JOIN share_quiz_table q USING (share_quiz_id) JOIN parts p ON p.subject = f.subject AND left(p.subject || ': ' || p.part, 72) = left(q.share_quiz_title, 72)
   WHERE f.maker = (SELECT official FROM feed_setting_table)
   GROUP BY q.share_quiz_id, q.share_quiz_title HAVING count(*) = 1
), renamed AS (
  UPDATE share_quiz_table q SET share_quiz_title = n.title FROM named n WHERE q.share_quiz_id = n.share_quiz_id RETURNING q.share_quiz_id, n.title
)
UPDATE feed_search_table s SET search_text = left(_feed_plain(r.title) || ' ' || s.search_text, 4000) FROM renamed r WHERE s.share_quiz_id = r.share_quiz_id;
DO $t$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM share_quiz_table WHERE share_quiz_title = 'Constitutional Amendments in Nigeria') AND NOT EXISTS (SELECT 1 FROM share_quiz_table WHERE share_quiz_title LIKE '% Niger'), 'the cut one is whole again';
  ASSERT has_function_privilege('authenticated', 'get_topic_exists(text,uuid,uuid,boolean,text)', 'execute') AND has_function_privilege('authenticated', 'get_category_exists(text,uuid,boolean,text)', 'execute')
     AND NOT has_function_privilege('anon', 'get_topic_exists(text,uuid,uuid,boolean,text)', 'execute') AND NOT has_function_privilege('anon', 'get_category_exists(text,uuid,boolean,text)', 'execute')
     AND NOT has_function_privilege('authenticated', '_feed_title(text,text)', 'execute'), 'who may call what';
END $t$;
