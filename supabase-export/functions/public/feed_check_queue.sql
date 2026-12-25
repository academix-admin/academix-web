-- schema:   public
-- function: feed_check_queue(p_topic text, p_limit integer)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.feed_check_queue(p_topic text DEFAULT NULL::text, p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT _is_examiner(auth.uid()) THEN RETURN jsonb_build_object('status', 'Feed.not_allowed'); END IF;
  RETURN jsonb_build_object('status', 'Feed.ok',
    'ready', (SELECT official IS NOT NULL FROM feed_setting_table),
    'live', (SELECT coalesce(jsonb_object_agg(feed_topic, n), '{}') FROM (SELECT feed_topic, count(*) n FROM feed_quiz_table WHERE hidden_at IS NULL GROUP BY 1) x),
    'items', coalesce((SELECT jsonb_agg(jsonb_build_object('id', x.bank_draft_id, 'topic', x.k, 'subject', x.bank_topic_name, 'question', x.bank_draft_question, 'options', x.bank_draft_options, 'note', x.bank_draft_explanation))
      FROM (SELECT d.*, t.bank_topic_name, _feed_topic_of(t.bank_topic_name) AS k FROM question_bank_draft_table d JOIN question_bank_topic_table t USING (bank_topic_id)
             WHERE _feed_draft_free(d)
               AND char_length(d.bank_draft_question) <= 110 AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(d.bank_draft_options) o WHERE char_length(o ->> 'text') > 40)
               AND (p_topic IS NULL OR _feed_topic_of(t.bank_topic_name) = p_topic)
             ORDER BY CASE d.bank_draft_difficulty WHEN 'easy' THEN 0 WHEN 'medium' THEN 1 ELSE 2 END, d.bank_draft_id LIMIT greatest(1, least(coalesce(p_limit, 20), 50))) x), '[]'));
END $function$

