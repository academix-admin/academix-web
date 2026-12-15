-- schema:   public
-- function: role_metrics(p_user_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- earned roles: remediation/2026-12-15-earned-roles

CREATE OR REPLACE FUNCTION public.role_metrics(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH answers AS (
    SELECT count(*) FILTER (WHERE q.question_tracker_question_status = 'Question.completed') AS completed,
           count(*) FILTER (WHERE q.question_tracker_question_status = 'Question.failed')    AS failed
    FROM question_tracker_table q WHERE q.users_id = p_user_id
  ), content AS (
    SELECT t.approval_status AS approval,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_created_by) je WHERE je.value = p_user_id::text) AS mine,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topic_category_reviewed_by) je WHERE je.value = p_user_id::text) AS reviewed
      FROM topic_category_table t
    UNION ALL
    SELECT t.approval_status,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_created_by) je WHERE je.value = p_user_id::text),
           EXISTS (SELECT 1 FROM jsonb_each_text(t.topics_reviewed_by) je WHERE je.value = p_user_id::text)
      FROM topics_table t
    UNION ALL
    SELECT t.approval_status,
           EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_created_by) je WHERE je.value = p_user_id::text),
           EXISTS (SELECT 1 FROM jsonb_each_text(t.questions_reviewed_by) je WHERE je.value = p_user_id::text)
      FROM questions_table t
  ), counted AS (
    SELECT count(*) FILTER (WHERE mine AND (SELECT je.value FROM jsonb_each_text(approval) je LIMIT 1) = 'Approval.approved') AS approved,
           count(*) FILTER (WHERE reviewed) AS reviewed
    FROM content
  )
  SELECT jsonb_build_object(
    'answers_completed',   a.completed,
    'answers_failed',      a.failed,
    'answer_accuracy_pct', CASE WHEN a.completed + a.failed = 0 THEN 0
                                ELSE floor(100.0 * a.completed / (a.completed + a.failed)) END,
    'content_approved',    c.approved,
    'content_reviewed',    c.reviewed)
  FROM answers a, counted c
$function$;
