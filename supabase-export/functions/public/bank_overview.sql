-- schema:   public
-- function: bank_overview()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.bank_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
END $function$;
