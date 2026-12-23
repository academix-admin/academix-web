BEGIN;

ALTER TABLE public.question_bank_topic_table ADD COLUMN IF NOT EXISTS bank_topic_published_topic_id uuid;
CREATE TABLE IF NOT EXISTS public.question_bank_category_table (
  bank_group text PRIMARY KEY,
  topic_category_id uuid NOT NULL
);
ALTER TABLE public.question_bank_category_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.question_bank_category_table FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.bank_publish(p_admin uuid, p_topic uuid DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'extensions', 'personal' AS $f$
DECLARE
  v_by jsonb := jsonb_build_object('en', p_admin);
  v_cc jsonb := save_control_details('Control.country', '{}'::jsonb[], 'en');
  v_lc jsonb := save_control_details('Control.language', '{}'::jsonb[], 'en');
  v_ac jsonb := save_control_details('Control.age', '{}'::jsonb[], 'en');
  v_gc jsonb := save_control_details('Control.gender', '{}'::jsonb[], 'en');
  v_one uuid := (SELECT question_type_id FROM question_type_table WHERE question_type_local_identity = 'QuestionType.one_choice');
  v_45 uuid := (SELECT question_time_id FROM question_time_table WHERE question_time_value = 45 LIMIT 1);
  v_60 uuid := (SELECT question_time_id FROM question_time_table WHERE question_time_value = 60 LIMIT 1);
  t record; d record; v_cat uuid; v_topic uuid; v_q uuid; o jsonb; v_topics int := 0; v_questions int := 0;
BEGIN
  IF NOT public._is_examiner(p_admin) THEN RETURN jsonb_build_object('status', 'Bank.not_an_administrator'); END IF;
  IF v_one IS NULL OR v_45 IS NULL OR v_60 IS NULL THEN RETURN jsonb_build_object('status', 'Bank.no_reference_rows'); END IF;
  -- After the reset, ids published before it point at nothing: those drafts go out again.
  UPDATE question_bank_draft_table bd SET bank_draft_published_question_id = NULL
   WHERE bd.bank_draft_published_question_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM questions_table q WHERE q.questions_id = bd.bank_draft_published_question_id);

  FOR t IN SELECT * FROM question_bank_topic_table
            WHERE bank_topic_review IN ('approved', 'full') AND (p_topic IS NULL OR bank_topic_id = p_topic)
            ORDER BY bank_topic_group, bank_topic_name LOOP
    -- The group's category, made once.
    SELECT c.topic_category_id INTO v_cat FROM question_bank_category_table c
      JOIN topic_category_table tc ON tc.topic_category_id = c.topic_category_id WHERE c.bank_group = t.bank_topic_group;
    IF v_cat IS NULL THEN
      INSERT INTO topic_category_table (topic_category_identity, topic_category_visible, approval_status, visibility,
          topic_category_created_by, topic_category_reviewed_by, country_control, language_control, age_control, gender_control)
      VALUES (CASE t.bank_topic_group WHEN 'school' THEN '{"en": "School subjects", "fr": "Matières scolaires", "default": "School subjects"}'::jsonb
                                      WHEN 'nigeria' THEN '{"en": "Nigeria", "fr": "Nigeria", "default": "Nigeria"}'::jsonb
                                      ELSE '{"en": "General knowledge", "fr": "Culture générale", "default": "General knowledge"}'::jsonb END,
              true, '{"en": "Approval.approved"}', 'public', v_by, v_by, v_cc, v_lc, v_ac, v_gc)
      RETURNING topic_category_id INTO v_cat;
      INSERT INTO question_bank_category_table (bank_group, topic_category_id) VALUES (t.bank_topic_group, v_cat)
        ON CONFLICT (bank_group) DO UPDATE SET topic_category_id = EXCLUDED.topic_category_id;
    END IF;

    -- The topic, made once.
    v_topic := (SELECT topics_id FROM topics_table WHERE topics_id = t.bank_topic_published_topic_id);
    IF v_topic IS NULL THEN
      INSERT INTO topics_table (topics_identity, topic_category_id, topics_visible, approval_status, visibility,
          topics_created_by, topics_reviewed_by, country_control, language_control, age_control, gender_control)
      VALUES (jsonb_build_object('en', t.bank_topic_name, 'default', t.bank_topic_name), v_cat, true, '{"en": "Approval.approved"}', 'public',
              v_by, v_by, v_cc, v_lc, v_ac, v_gc)
      RETURNING topics_id INTO v_topic;
      UPDATE question_bank_topic_table SET bank_topic_published_topic_id = v_topic WHERE bank_topic_id = t.bank_topic_id;
      v_topics := v_topics + 1;
    END IF;

    -- Its questions not yet published.
    FOR d IN SELECT * FROM question_bank_draft_table
              WHERE bank_topic_id = t.bank_topic_id AND bank_draft_published_question_id IS NULL
                AND bank_draft_passed
                AND (CASE WHEN t.bank_topic_review = 'approved' THEN bank_draft_review IN ('waiting', 'approved', 'fixed')
                          ELSE bank_draft_review IN ('approved', 'fixed') END)
              ORDER BY bank_draft_created_at LOOP
      INSERT INTO questions_table (questions_identity, topics_id, topic_category_id, age_control, language_control, gender_control,
          country_control, questions_visible, approval_status, visibility, questions_bank, question_time_id, question_type_id,
          questions_created_by, questions_reviewed_by, questions_explanation, questions_source)
      VALUES (jsonb_build_object('en', d.bank_draft_question, 'default', d.bank_draft_question), v_topic, v_cat, v_ac, v_lc, v_gc, v_cc,
              true, '{"en": "Approval.approved"}', 'public', 'paid', CASE WHEN d.bank_draft_difficulty = 'hard' THEN v_60 ELSE v_45 END, v_one,
              v_by, v_by, CASE WHEN coalesce(d.bank_draft_explanation, '') <> '' THEN jsonb_build_object('en', d.bank_draft_explanation) ELSE '{}'::jsonb END,
              d.bank_draft_source)
      RETURNING questions_id INTO v_q;
      FOR o IN SELECT * FROM jsonb_array_elements(d.bank_draft_options) LOOP
        INSERT INTO options_table (questions_id, options_is_correct, options_identity)
        VALUES (v_q, (o->>'correct')::boolean, jsonb_build_object('en', o->>'text', 'default', o->>'text'));
      END LOOP;
      UPDATE question_bank_draft_table SET bank_draft_published_question_id = v_q WHERE bank_draft_id = d.bank_draft_id;
      v_questions := v_questions + 1;
    END LOOP;
  END LOOP;
  RETURN jsonb_build_object('status', 'Bank.ok', 'topics', v_topics, 'questions', v_questions);
END $f$;
REVOKE ALL ON FUNCTION public.bank_publish(uuid, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.bank_publish(uuid, uuid) TO service_role;

DO $t$ DECLARE v_admin uuid; v_t uuid; v_t2 uuid; r jsonb; r2 jsonb; v_q uuid; v_n int; i int;
BEGIN
  SELECT users_id INTO v_admin FROM users_table WHERE public._is_examiner(users_id) LIMIT 1;
  INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('TEST publish', 'general', 'adults', 'approved') RETURNING bank_topic_id INTO v_t;
  INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience, bank_topic_review) VALUES ('TEST full', 'general', 'adults', 'full') RETURNING bank_topic_id INTO v_t2;
  FOR i IN 1..4 LOOP
    INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_explanation, bank_draft_difficulty, bank_draft_passed, bank_draft_review)
    VALUES (v_t, 'Publish test question ' || i || '?', '[{"text":"Right","correct":true},{"text":"W1","correct":false},{"text":"W2","correct":false},{"text":"W3","correct":false}]', 'Because.', CASE WHEN i = 1 THEN 'hard' ELSE 'easy' END,
            i <> 4, CASE WHEN i = 3 THEN 'rejected' ELSE 'waiting' END);
    INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_passed, bank_draft_review)
    VALUES (v_t2, 'Full check question ' || i || '?', '[{"text":"Right","correct":true},{"text":"W1","correct":false},{"text":"W2","correct":false},{"text":"W3","correct":false}]', true, CASE WHEN i <= 2 THEN 'approved' ELSE 'waiting' END);
  END LOOP;
  IF bank_publish(gen_random_uuid(), v_t)->>'status' <> 'Bank.not_an_administrator' THEN RAISE EXCEPTION 'TEST a non-administrator published'; END IF;
  r := bank_publish(v_admin, v_t);
  -- approved topic: drafts 1 and 2 (3 rejected, 4 did not pass)
  IF (r->>'questions')::int <> 2 OR (r->>'topics')::int <> 1 THEN RAISE EXCEPTION 'TEST approved topic published: %', r; END IF;
  r2 := bank_publish(v_admin, v_t);
  IF (r2->>'questions')::int <> 0 OR (r2->>'topics')::int <> 0 THEN RAISE EXCEPTION 'TEST published twice: %', r2; END IF;
  r := bank_publish(v_admin, v_t2);
  IF (r->>'questions')::int <> 2 THEN RAISE EXCEPTION 'TEST full-check topic should publish only the approved 2: %', r; END IF;
  -- the published question looks like a hand-made one
  SELECT bank_draft_published_question_id INTO v_q FROM question_bank_draft_table WHERE bank_topic_id = v_t AND bank_draft_question = 'Publish test question 1?';
  IF NOT EXISTS (SELECT 1 FROM questions_table q JOIN topics_table tt ON tt.topics_id = q.topics_id
                  WHERE q.questions_id = v_q AND q.questions_bank = 'paid' AND q.approval_status->>'en' = 'Approval.approved' AND q.visibility = 'public'
                    AND q.question_time_id = (SELECT question_time_id FROM question_time_table WHERE question_time_value = 60 LIMIT 1)
                    AND q.questions_explanation->>'en' = 'Because.' AND tt.topics_identity->>'en' = 'TEST publish'
                    AND q.country_control ? 'en' AND (q.questions_created_by->>'en')::uuid = v_admin) THEN
    RAISE EXCEPTION 'TEST the published question is not shaped like a normal one'; END IF;
  SELECT count(*) INTO v_n FROM options_table WHERE questions_id = v_q;
  IF v_n <> 4 OR (SELECT count(*) FROM options_table WHERE questions_id = v_q AND options_is_correct) <> 1 THEN RAISE EXCEPTION 'TEST options: %', v_n; END IF;
  -- both test topics share one General knowledge category
  IF (SELECT count(DISTINCT topic_category_id) FROM topics_table WHERE topics_identity->>'en' IN ('TEST publish', 'TEST full')) <> 1 THEN RAISE EXCEPTION 'TEST one category per group'; END IF;
  -- the reset deletes published questions: publishing again puts them back
  DELETE FROM options_table WHERE questions_id IN (SELECT bank_draft_published_question_id FROM question_bank_draft_table WHERE bank_topic_id = v_t);
  DELETE FROM questions_table WHERE questions_id IN (SELECT bank_draft_published_question_id FROM question_bank_draft_table WHERE bank_topic_id = v_t);
  DELETE FROM topics_table WHERE topics_identity->>'en' = 'TEST publish';
  r := bank_publish(v_admin, v_t);
  IF (r->>'questions')::int <> 2 OR (r->>'topics')::int <> 1 THEN RAISE EXCEPTION 'TEST after a reset: %', r; END IF;
  RAISE EXCEPTION 'DRYRUN_OK approved and full-check topics published as normal questions; republished after a reset; twice publishes nothing';
END $t$;
ROLLBACK;
