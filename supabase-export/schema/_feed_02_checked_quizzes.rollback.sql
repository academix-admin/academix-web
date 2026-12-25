-- Back to _feed_01's three functions. Quizzes already posted stay.
BEGIN;
CREATE OR REPLACE FUNCTION public._feed_topic_of(p_subject text) RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO '' AS $f$
  SELECT CASE WHEN p_subject IN ('Physics', 'Chemistry', 'Biology', 'Health Education') THEN 'science' WHEN p_subject IN ('Mathematics', 'Further Mathematics') THEN 'maths'
    WHEN p_subject IN ('History', 'Government', 'Civic Education') THEN 'nigeria' WHEN p_subject IN ('Economics', 'Commerce', 'Financial Accounting', 'Marketing') THEN 'money'
    WHEN p_subject IN ('English Language', 'Literature in English') THEN 'words' WHEN p_subject = 'Computer Studies' THEN 'tech' WHEN p_subject = 'Agricultural Science' THEN 'nature'
    ELSE 'world' END $f$;
CREATE OR REPLACE FUNCTION public.feed_check_queue(p_topic text DEFAULT NULL, p_limit int DEFAULT 20) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Feed.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Feed.ok',
    'ready', (SELECT official IS NOT NULL FROM feed_setting_table),
    'live', (SELECT coalesce(jsonb_object_agg(feed_topic, n), '{}') FROM (SELECT feed_topic, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) x),
    'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.bank_draft_id, 'topic', x.k, 'subject', x.bank_topic_name, 'question', x.bank_draft_question, 'options', x.bank_draft_options, 'note', x.bank_draft_explanation))
      FROM (SELECT d.*, t.bank_topic_name, _feed_topic_of(t.bank_topic_name) AS k FROM question_bank_draft_table d JOIN question_bank_topic_table t USING (bank_topic_id)
             WHERE d.bank_draft_passed AND d.bank_draft_review = 'waiting' AND NOT d.bank_draft_sample AND d.bank_draft_feed IS NULL AND d.bank_draft_published_question_id IS NULL
               AND char_length(d.bank_draft_question) <= 110 AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(d.bank_draft_options) o WHERE char_length(o ->> 'text') > 40)
               AND (p_topic IS NULL OR _feed_topic_of(t.bank_topic_name) = p_topic)
             ORDER BY CASE d.bank_draft_difficulty WHEN 'easy' THEN 0 WHEN 'medium' THEN 1 ELSE 2 END, d.bank_draft_id LIMIT greatest(1, least(coalesce(p_limit, 20), 50))) x), '[]'));
END $f$;
CREATE OR REPLACE FUNCTION public.feed_check_decide(p_draft uuid, p_good boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $f$
DECLARE v_uid uuid := auth.uid(); v_owner uuid; t question_bank_topic_table; v_topic text; v_ids uuid[]; v_q jsonb; v jsonb; v_n int;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN jsonb_build_object('status', 'Feed.not_allowed'); END IF;
  SELECT official INTO v_owner FROM feed_setting_table;
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  UPDATE question_bank_draft_table SET bank_draft_feed = CASE WHEN p_good THEN 'good' ELSE 'no' END, bank_draft_reviewed_by = v_uid, bank_draft_reviewed_at = now()
   WHERE bank_draft_id = p_draft AND bank_draft_feed IS NULL AND bank_draft_passed AND bank_draft_review = 'waiting' AND NOT bank_draft_sample AND bank_draft_published_question_id IS NULL;
  IF NOT FOUND THEN RETURN jsonb_build_object('status', 'Feed.gone'); END IF;
  SELECT x.* INTO t FROM question_bank_topic_table x JOIN question_bank_draft_table d USING (bank_topic_id) WHERE d.bank_draft_id = p_draft FOR UPDATE OF x;
  SELECT array_agg(bank_draft_id), jsonb_agg(jsonb_build_object('body', bank_draft_question, 'note', left(bank_draft_explanation, 240),
           'options', (SELECT jsonb_agg(jsonb_build_object('body', o ->> 'text', 'correct', (o ->> 'correct')::boolean)) FROM jsonb_array_elements(bank_draft_options) o)))
    INTO v_ids, v_q FROM (SELECT * FROM question_bank_draft_table WHERE bank_topic_id = t.bank_topic_id AND bank_draft_feed = 'good' ORDER BY bank_draft_reviewed_at LIMIT 5) g;
  IF coalesce(cardinality(v_ids), 0) < 5 THEN RETURN jsonb_build_object('status', 'Feed.ok', 'good', coalesce(cardinality(v_ids), 0), 'posted', false); END IF;
  v_topic := _feed_topic_of(t.bank_topic_name);
  SELECT count(*) + 1 INTO v_n FROM feed_quiz_table f JOIN share_quiz_table s USING (share_quiz_id) WHERE f.maker = v_owner AND s.share_quiz_title LIKE t.bank_topic_name || ' %';
  v := _share_insert_quiz(v_owner, t.bank_topic_name || ' ' || v_n, v_q, 20, NULL, 5);
  PERFORM _feed_put((v ->> 'quiz_id')::uuid, v_owner, v_topic, v_topic, v_topic, 'en', NULL);
  UPDATE feed_quiz_table SET checked_at = now(), checked_by = v_uid WHERE share_quiz_id = (v ->> 'quiz_id')::uuid;
  UPDATE question_bank_draft_table SET bank_draft_feed = 'used' WHERE bank_draft_id = ANY (v_ids);
  RETURN jsonb_build_object('status', 'Feed.ok', 'good', 0, 'posted', true, 'quiz', v ->> 'quiz_id');
END $f$;
DROP FUNCTION public.feed_post_official(text, text, jsonb, text);
DROP FUNCTION public._feed_draft_free(public.question_bank_draft_table);
COMMIT;
