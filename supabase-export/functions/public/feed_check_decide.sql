-- schema:   public
-- function: feed_check_decide(p_draft uuid, p_good boolean)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_check_decide(p_draft uuid, p_good boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_uid uuid := auth.uid(); v_owner uuid; t question_bank_topic_table; v_topic text; v_ids uuid[]; v_q jsonb; v jsonb; v_n int;
BEGIN
  IF NOT _is_examiner(v_uid) THEN RETURN jsonb_build_object('status', 'Feed.not_allowed'); END IF;
  SELECT official INTO v_owner FROM feed_setting_table;
  IF v_owner IS NULL THEN RETURN jsonb_build_object('status', 'Feed.no_official'); END IF;
  UPDATE question_bank_draft_table d SET bank_draft_feed = CASE WHEN p_good THEN 'good' ELSE 'no' END, bank_draft_reviewed_by = v_uid, bank_draft_reviewed_at = now()
   WHERE bank_draft_id = p_draft AND _feed_draft_free(d);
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
END $function$

