-- schema:   public
-- function: bank_review_queue(p_topic uuid, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.bank_review_queue(p_topic uuid, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
END $function$

