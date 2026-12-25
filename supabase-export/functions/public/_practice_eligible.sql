-- schema:   public
-- function: _practice_eligible(p_user uuid, p_topic uuid, p_locale text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._practice_eligible(p_user uuid, p_topic uuid, p_locale text)
 RETURNS SETOF uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  SELECT qt.questions_id
  FROM questions_table qt
  WHERE qt.topics_id = p_topic
    AND qt.questions_visible
    AND qt.questions_pulled_at IS NULL  -- _trust_02: a wrong answer leaves practice too
    AND EXISTS (SELECT 1 FROM options_table o WHERE o.questions_id = qt.questions_id)
    AND (SELECT translation FROM translate(qt.questions_identity, p_locale)) IS NOT NULL
    AND (SELECT translation FROM translate(qt.approval_status, p_locale)) = 'Approval.approved'
    AND COALESCE((SELECT value FROM decontrol(qt.language_control, p_locale, p_locale) LIMIT 1), false)
    AND (
      qt.questions_bank = 'practice'
      OR (p_user IS NOT NULL AND (
            (SELECT translation FROM translate(qt.questions_created_by, p_locale)) = p_user::text
         OR (SELECT translation FROM translate(qt.questions_reviewed_by, p_locale)) = p_user::text
         OR EXISTS (
              SELECT 1
              FROM question_tracker_table t
              JOIN pools_question_table pqt ON pqt.pools_question_id = t.pools_question_id
              JOIN pools_table pt ON pt.pools_id = pqt.pools_id
              WHERE pqt.questions_id = qt.questions_id
                AND t.users_id = p_user
                AND t.question_tracker_question_status = 'Question.completed'
                AND pt.pools_completed_at IS NOT NULL)))
    )
$function$

