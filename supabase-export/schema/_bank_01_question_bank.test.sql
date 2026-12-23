BEGIN;

CREATE TABLE IF NOT EXISTS public.question_bank_topic_table (
  bank_topic_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bank_topic_name text NOT NULL UNIQUE,
  bank_topic_group text NOT NULL CHECK (bank_topic_group IN ('school', 'nigeria', 'general')),
  bank_topic_audience text NOT NULL,
  bank_topic_subtopics text[] NOT NULL DEFAULT '{}',
  bank_topic_target integer NOT NULL DEFAULT 500,
  bank_topic_review text NOT NULL DEFAULT 'sample' CHECK (bank_topic_review IN ('sample', 'full', 'approved')),
  bank_topic_created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.question_bank_draft_table (
  bank_draft_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bank_topic_id uuid NOT NULL REFERENCES public.question_bank_topic_table (bank_topic_id) ON DELETE CASCADE,
  bank_draft_subtopic text,
  bank_draft_question text NOT NULL,
  bank_draft_options jsonb NOT NULL,          -- [{"text": "...", "correct": true|false}] x4, shuffled
  bank_draft_explanation text,
  bank_draft_difficulty text,
  bank_draft_judges jsonb,                    -- the two blind verdicts
  bank_draft_passed boolean NOT NULL,
  bank_draft_sample boolean NOT NULL DEFAULT false,
  bank_draft_review text NOT NULL DEFAULT 'waiting' CHECK (bank_draft_review IN ('waiting', 'approved', 'fixed', 'rejected')),
  bank_draft_source text,
  bank_draft_reviewed_by uuid,
  bank_draft_reviewed_at timestamptz,
  bank_draft_published_question_id uuid,
  bank_draft_created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS question_bank_draft_unique_q ON public.question_bank_draft_table (bank_topic_id, lower(bank_draft_question));
CREATE INDEX IF NOT EXISTS question_bank_draft_queue ON public.question_bank_draft_table (bank_topic_id, bank_draft_passed, bank_draft_sample, bank_draft_review);

ALTER TABLE public.question_bank_topic_table ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.question_bank_draft_table ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.question_bank_topic_table, public.question_bank_draft_table FROM anon, authenticated;

-- One in ten passed drafts is drawn for the spot-check, as each draft arrives.
CREATE OR REPLACE FUNCTION public._bank_draw_sample()
 RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF TG_OP = 'INSERT' THEN NEW.bank_draft_sample := NEW.bank_draft_passed AND random() < 0.1; END IF;
  RETURN NEW;
END $f$;
DROP TRIGGER IF EXISTS bank_draw_sample ON public.question_bank_draft_table;
CREATE TRIGGER bank_draw_sample BEFORE INSERT ON public.question_bank_draft_table FOR EACH ROW EXECUTE FUNCTION public._bank_draw_sample();

-- Every topic: drafted, passed, its sample and how far the person has got, its review state.
CREATE OR REPLACE FUNCTION public.bank_overview()
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Bank.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Bank.ok', 'topics', coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', t.bank_topic_id, 'name', t.bank_topic_name, 'group', t.bank_topic_group, 'target', t.bank_topic_target,
      'review', t.bank_topic_review,
      'drafted', (SELECT count(*) FROM question_bank_draft_table d WHERE d.bank_topic_id = t.bank_topic_id),
      'passed', (SELECT count(*) FROM question_bank_draft_table d WHERE d.bank_topic_id = t.bank_topic_id AND d.bank_draft_passed AND d.bank_draft_review <> 'rejected'),
      'sample', (SELECT count(*) FROM question_bank_draft_table d WHERE d.bank_topic_id = t.bank_topic_id AND d.bank_draft_sample),
      'to_review', (SELECT count(*) FROM question_bank_draft_table d WHERE d.bank_topic_id = t.bank_topic_id AND d.bank_draft_passed AND d.bank_draft_review = 'waiting'
                      AND (d.bank_draft_sample OR t.bank_topic_review = 'full')),
      'rejected', (SELECT count(*) FROM question_bank_draft_table d WHERE d.bank_topic_id = t.bank_topic_id AND d.bank_draft_review = 'rejected'))
      ORDER BY t.bank_topic_group, t.bank_topic_name)
    FROM question_bank_topic_table t), '[]'::jsonb));
END $f$;

-- What the person checks next in a topic: its sample, or every passed draft once the topic needs a full check.
CREATE OR REPLACE FUNCTION public.bank_review_queue(p_topic uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_mode text;
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Bank.not_allowed'); END IF;
  SELECT bank_topic_review INTO v_mode FROM question_bank_topic_table WHERE bank_topic_id = p_topic;
  IF v_mode IS NULL THEN RETURN jsonb_build_object('status', 'Bank.no_topic'); END IF;
  RETURN jsonb_build_object('status', 'Bank.ok', 'mode', v_mode, 'items', coalesce((
    SELECT jsonb_agg(jsonb_build_object('id', d.bank_draft_id, 'subtopic', d.bank_draft_subtopic, 'question', d.bank_draft_question,
             'options', d.bank_draft_options, 'explanation', d.bank_draft_explanation, 'difficulty', d.bank_draft_difficulty))
      FROM (SELECT * FROM question_bank_draft_table d
             WHERE d.bank_topic_id = p_topic AND d.bank_draft_passed AND d.bank_draft_review = 'waiting'
               AND (d.bank_draft_sample OR v_mode = 'full')
             ORDER BY d.bank_draft_sample DESC, d.bank_draft_created_at
             LIMIT LEAST(GREATEST(coalesce(p_limit, 20), 1), 100)) d), '[]'::jsonb));
END $f$;

-- approve | fix (edited text, then approved) | reject. The source is the person's. Then the topic's state.
CREATE OR REPLACE FUNCTION public.bank_review_decide(p_draft uuid, p_decision text, p_question text DEFAULT NULL,
    p_options jsonb DEFAULT NULL, p_explanation text DEFAULT NULL, p_source text DEFAULT NULL)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_topic uuid; v_sample boolean;
BEGIN
  IF NOT public._is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Bank.not_allowed'); END IF;
  IF p_decision NOT IN ('approve', 'fix', 'reject') THEN RETURN jsonb_build_object('status', 'Bank.bad_decision'); END IF;
  IF p_decision = 'fix' AND (p_options IS NULL OR jsonb_array_length(p_options) <> 4
       OR (SELECT count(*) FROM jsonb_array_elements(p_options) o WHERE (o->>'correct')::boolean) <> 1
       OR length(trim(coalesce(p_question, ''))) < 10) THEN
    RETURN jsonb_build_object('status', 'Bank.bad_fix');
  END IF;
  UPDATE question_bank_draft_table SET
      bank_draft_review = CASE p_decision WHEN 'approve' THEN 'approved' WHEN 'fix' THEN 'fixed' ELSE 'rejected' END,
      bank_draft_question = CASE WHEN p_decision = 'fix' THEN trim(p_question) ELSE bank_draft_question END,
      bank_draft_options = CASE WHEN p_decision = 'fix' THEN p_options ELSE bank_draft_options END,
      bank_draft_explanation = CASE WHEN p_decision = 'fix' AND p_explanation IS NOT NULL THEN p_explanation ELSE bank_draft_explanation END,
      bank_draft_source = coalesce(nullif(trim(p_source), ''), bank_draft_source),
      bank_draft_reviewed_by = auth.uid(), bank_draft_reviewed_at = now()
    WHERE bank_draft_id = p_draft AND bank_draft_review = 'waiting'
    RETURNING bank_topic_id, bank_draft_sample INTO v_topic, v_sample;
  IF v_topic IS NULL THEN RETURN jsonb_build_object('status', 'Bank.not_waiting'); END IF;
  -- A rejection in the sample: the whole topic is checked by a person.
  IF p_decision = 'reject' AND v_sample THEN
    UPDATE question_bank_topic_table SET bank_topic_review = 'full' WHERE bank_topic_id = v_topic AND bank_topic_review = 'sample';
  END IF;
  -- The sample fully checked and clean: the topic's passed drafts are approved.
  UPDATE question_bank_topic_table t SET bank_topic_review = 'approved'
   WHERE t.bank_topic_id = v_topic AND t.bank_topic_review = 'sample'
     AND NOT EXISTS (SELECT 1 FROM question_bank_draft_table d WHERE d.bank_topic_id = v_topic AND d.bank_draft_sample AND d.bank_draft_review = 'waiting')
     AND EXISTS (SELECT 1 FROM question_bank_draft_table d WHERE d.bank_topic_id = v_topic AND d.bank_draft_sample);
  RETURN jsonb_build_object('status', 'Bank.ok', 'topic_review', (SELECT bank_topic_review FROM question_bank_topic_table WHERE bank_topic_id = v_topic));
END $f$;

REVOKE ALL ON FUNCTION public.bank_overview(), public.bank_review_queue(uuid, integer),
  public.bank_review_decide(uuid, text, text, jsonb, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bank_overview(), public.bank_review_queue(uuid, integer),
  public.bank_review_decide(uuid, text, text, jsonb, text, text) TO authenticated;

DO $t$ DECLARE v_admin uuid; v_t uuid; v_ids uuid[]; r jsonb; i int; v_anon boolean;
BEGIN
  SELECT users_id INTO v_admin FROM users_table WHERE public._is_examiner(users_id) LIMIT 1;
  IF v_admin IS NULL THEN RAISE EXCEPTION 'TEST no examiner to test with'; END IF;
  INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience) VALUES ('TEST topic', 'general', 'adults') RETURNING bank_topic_id INTO v_t;
  FOR i IN 1..60 LOOP
    INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_passed)
    VALUES (v_t, 'Test question number ' || i || '?', '[{"text":"a","correct":true},{"text":"b","correct":false},{"text":"c","correct":false},{"text":"d","correct":false}]', i % 5 <> 0);
  END LOOP;
  IF (SELECT count(*) FROM question_bank_draft_table WHERE bank_topic_id = v_t AND bank_draft_sample AND NOT bank_draft_passed) > 0 THEN RAISE EXCEPTION 'TEST a dropped draft was sampled'; END IF;
  -- make sure there are at least 2 samples
  UPDATE question_bank_draft_table SET bank_draft_sample = true WHERE bank_draft_id IN (SELECT bank_draft_id FROM question_bank_draft_table WHERE bank_topic_id = v_t AND bank_draft_passed LIMIT 2);
  PERFORM set_config('request.jwt.claims', json_build_object('sub', gen_random_uuid(), 'role', 'authenticated')::text, true);
  IF bank_overview()->>'status' <> 'Bank.not_allowed' THEN RAISE EXCEPTION 'TEST a non-examiner saw the bank'; END IF;
  PERFORM set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  r := bank_review_queue(v_t, 100);
  IF r->>'mode' <> 'sample' OR jsonb_array_length(r->'items') <> (SELECT count(*) FROM question_bank_draft_table WHERE bank_topic_id = v_t AND bank_draft_sample) THEN RAISE EXCEPTION 'TEST sample queue: %', r; END IF;
  SELECT array_agg(bank_draft_id) INTO v_ids FROM question_bank_draft_table WHERE bank_topic_id = v_t AND bank_draft_sample;
  -- a bad fix is refused; a good fix and approvals clear the sample: the topic is approved
  IF bank_review_decide(v_ids[1], 'fix', 'Too short', '[]')->>'status' <> 'Bank.bad_fix' THEN RAISE EXCEPTION 'TEST bad fix accepted'; END IF;
  r := bank_review_decide(v_ids[1], 'fix', 'A better test question?', '[{"text":"a","correct":true},{"text":"b","correct":false},{"text":"c","correct":false},{"text":"e","correct":false}]', NULL, 'A real reference');
  FOR i IN 2..array_length(v_ids, 1) LOOP r := bank_review_decide(v_ids[i], 'approve'); END LOOP;
  IF r->>'topic_review' <> 'approved' THEN RAISE EXCEPTION 'TEST clean sample did not approve the topic: %', r; END IF;
  -- a second topic: one rejection in the sample turns it to a full check, and the queue then holds every passed draft
  INSERT INTO question_bank_topic_table (bank_topic_name, bank_topic_group, bank_topic_audience) VALUES ('TEST topic 2', 'school', 'students') RETURNING bank_topic_id INTO v_t;
  FOR i IN 1..10 LOOP
    INSERT INTO question_bank_draft_table (bank_topic_id, bank_draft_question, bank_draft_options, bank_draft_passed)
    VALUES (v_t, 'Second topic question ' || i || '?', '[{"text":"a","correct":true},{"text":"b","correct":false},{"text":"c","correct":false},{"text":"d","correct":false}]', true);
  END LOOP;
  UPDATE question_bank_draft_table SET bank_draft_sample = (bank_draft_question = 'Second topic question 1?') WHERE bank_topic_id = v_t;
  r := bank_review_decide((SELECT bank_draft_id FROM question_bank_draft_table WHERE bank_topic_id = v_t AND bank_draft_sample), 'reject');
  IF r->>'topic_review' <> 'full' THEN RAISE EXCEPTION 'TEST rejection did not force a full check: %', r; END IF;
  IF jsonb_array_length(bank_review_queue(v_t, 100)->'items') <> 9 THEN RAISE EXCEPTION 'TEST full queue size'; END IF;
  SELECT has_table_privilege('authenticated', 'public.question_bank_draft_table', 'SELECT') INTO v_anon;
  IF v_anon THEN RAISE EXCEPTION 'TEST users can read the bank table directly'; END IF;
  RAISE EXCEPTION 'DRYRUN_OK sample drawn, review, approve on a clean sample, full check on a rejection';
END $t$;
ROLLBACK;
