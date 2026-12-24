BEGIN;
DROP FUNCTION IF EXISTS public.bank_publish(uuid, uuid);
CREATE OR REPLACE FUNCTION public.bank_publish(p_admin uuid, p_topic uuid DEFAULT NULL::uuid, p_skip_review boolean DEFAULT false, p_practice_share numeric DEFAULT 0.2)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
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
            WHERE (p_skip_review OR bank_topic_review IN ('approved', 'full')) AND (p_topic IS NULL OR bank_topic_id = p_topic)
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
                AND (CASE WHEN p_skip_review OR t.bank_topic_review = 'approved' THEN bank_draft_review IN ('waiting', 'approved', 'fixed')
                          ELSE bank_draft_review IN ('approved', 'fixed') END)
              ORDER BY bank_draft_created_at LOOP
      INSERT INTO questions_table (questions_identity, topics_id, topic_category_id, age_control, language_control, gender_control,
          country_control, questions_visible, approval_status, visibility, questions_bank, question_time_id, question_type_id,
          questions_created_by, questions_reviewed_by, questions_explanation, questions_source)
      VALUES (jsonb_build_object('en', d.bank_draft_question, 'default', d.bank_draft_question), v_topic, v_cat, v_ac, v_lc, v_gc, v_cc,
              true, '{"en": "Approval.approved"}', 'public',
              -- _bank_03: a share goes to free practice, chosen by the draft's id (the same split after a republish)
              CASE WHEN (('x' || substr(md5(d.bank_draft_id::text), 1, 8))::bit(32)::bigint % 1000) < GREATEST(0, LEAST(1, coalesce(p_practice_share, 0))) * 1000 THEN 'practice' ELSE 'paid' END,
              CASE WHEN d.bank_draft_difficulty = 'hard' THEN v_60 ELSE v_45 END, v_one,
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
END $function$;
REVOKE ALL ON FUNCTION public.bank_publish(uuid, uuid, boolean, numeric) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.bank_publish(uuid, uuid, boolean, numeric) TO service_role;

DO $t$ DECLARE v_admin uuid; v_t uuid; k int; r jsonb; v_prac int; v_paid int;
BEGIN
  SELECT users_id INTO v_admin FROM users_table WHERE public._is_examiner(users_id) LIMIT 1;
  INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience) VALUES ('AAA split test', 'general', 'adults') RETURNING bank_topic_id INTO v_t;
  FOR k IN 1..400 LOOP
    INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_passed)
    VALUES (v_t, 'Split question ' || k || '?', '[{"text":"Right","correct":true},{"text":"W1","correct":false},{"text":"W2","correct":false},{"text":"W3","correct":false}]', k % 10 <> 0);
  END LOOP;
  -- on its sample, the topic publishes nothing unless review is skipped
  IF (bank_publish(v_admin, v_t)->>'questions')::int <> 0 THEN RAISE EXCEPTION 'TEST a topic on its sample published'; END IF;
  r := bank_publish(v_admin, v_t, true);
  IF (r->>'questions')::int <> 360 THEN RAISE EXCEPTION 'TEST skip review published %', r; END IF;
  SELECT count(*) FILTER (WHERE q.questions_bank = 'practice'), count(*) FILTER (WHERE q.questions_bank = 'paid') INTO v_prac, v_paid
    FROM question_bank_draft_table d JOIN questions_table q ON q.questions_id = d.bank_draft_published_question_id WHERE d.bank_topic_id = v_t;
  IF v_prac NOT BETWEEN 45 AND 100 THEN RAISE EXCEPTION 'TEST practice share % of 360', v_prac; END IF;
  RAISE EXCEPTION 'DRYRUN_OK skip review publishes; practice % / paid % of 360 (20%% target)', v_prac, v_paid;
END $t$;
ROLLBACK;
