-- schema:   public
-- function: _guest_cleanup()
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public._guest_cleanup()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal', 'auth'
AS $function$
-- _try_01: what guests made more than 3 days ago and never moved to an account (still anonymous) goes:
-- their quizzes (with questions, options, plays, answers, comments) and their groups (with members).
-- Plays a guest made on other people's quizzes stay. Run daily by pg_cron.
DECLARE v_quizzes uuid[]; v_groups uuid[];
BEGIN
  SELECT COALESCE(array_agg(q.share_quiz_id), '{}') INTO v_quizzes
  FROM share_quiz_table q JOIN auth.users u ON u.id = q.share_quiz_owner
  WHERE u.is_anonymous AND q.share_quiz_created_at < now() - interval '3 days'
    AND NOT EXISTS (SELECT 1 FROM share_reward_table r WHERE r.share_quiz_id = q.share_quiz_id);
  SELECT COALESCE(array_agg(g.share_group_id), '{}') INTO v_groups
  FROM share_group_table g JOIN auth.users u ON u.id = g.share_group_owner
  WHERE u.is_anonymous AND g.share_group_created_at < now() - interval '3 days';
  -- quizzes in those groups go with them
  v_quizzes := v_quizzes || COALESCE((SELECT array_agg(share_quiz_id) FROM share_quiz_table
                                      WHERE share_group_id = ANY (v_groups) AND NOT (share_quiz_id = ANY (v_quizzes))
                                        AND NOT EXISTS (SELECT 1 FROM share_reward_table r WHERE r.share_quiz_id = share_quiz_table.share_quiz_id)), '{}');
  DELETE FROM share_answer_table WHERE share_attempt_id IN (SELECT share_attempt_id FROM share_attempt_table WHERE share_quiz_id = ANY (v_quizzes));
  DELETE FROM share_attempt_table WHERE share_quiz_id = ANY (v_quizzes);
  DELETE FROM share_comment_report_table WHERE share_comment_id IN (SELECT share_comment_id FROM share_comment_table WHERE share_quiz_id = ANY (v_quizzes));
  DELETE FROM share_comment_table WHERE share_quiz_id = ANY (v_quizzes);
  DELETE FROM share_option_table WHERE share_question_id IN (SELECT share_question_id FROM share_question_table WHERE share_quiz_id = ANY (v_quizzes));
  DELETE FROM share_question_table WHERE share_quiz_id = ANY (v_quizzes);
  DELETE FROM share_quiz_table WHERE share_quiz_id = ANY (v_quizzes);
  UPDATE share_quiz_table SET share_group_id = NULL WHERE share_group_id = ANY (v_groups);
  DELETE FROM share_group_member_table WHERE share_group_id = ANY (v_groups);
  DELETE FROM share_group_table WHERE share_group_id = ANY (v_groups);
  RETURN jsonb_build_object('quizzes', cardinality(v_quizzes), 'groups', cardinality(v_groups));
END;
$function$;
