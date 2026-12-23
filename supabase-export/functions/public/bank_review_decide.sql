-- schema:   public
-- function: bank_review_decide(p_draft uuid, p_decision text, p_question text, p_options jsonb, p_explanation text, p_source text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.bank_review_decide(p_draft uuid, p_decision text, p_question text DEFAULT NULL::text, p_options jsonb DEFAULT NULL::jsonb, p_explanation text DEFAULT NULL::text, p_source text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
END $function$;
