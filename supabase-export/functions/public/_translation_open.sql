-- schema:   public
-- function: _translation_open(p_kind text, p_id uuid, p_from text, p_into text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._translation_open(p_kind text, p_id uuid, p_from text, p_into text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
  SELECT CASE p_kind
    WHEN 'question' THEN EXISTS (SELECT 1 FROM questions_table q WHERE q.questions_id = p_id AND q.approval_status ->> p_from = 'Approval.approved' AND q.questions_identity ? p_from AND NOT q.questions_identity ? p_into
        AND q.questions_visible AND q.visibility = 'public' AND q.questions_pulled_at IS NULL AND q.questions_suspended_at IS NULL AND (SELECT value FROM decontrol(q.language_control, p_into, p_from)) IS DISTINCT FROM false)
    WHEN 'topic' THEN EXISTS (SELECT 1 FROM topics_table t WHERE t.topics_id = p_id AND t.approval_status ->> p_from = 'Approval.approved' AND t.topics_identity ? p_from AND NOT t.topics_identity ? p_into AND t.topics_visible)
    ELSE EXISTS (SELECT 1 FROM topic_category_table c WHERE c.topic_category_id = p_id AND c.approval_status ->> p_from = 'Approval.approved' AND c.topic_category_identity ? p_from AND NOT c.topic_category_identity ? p_into AND c.topic_category_visible)
  END;
$function$

