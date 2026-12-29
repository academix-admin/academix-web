-- _tidy_01_testers: what the testers ran into (29 Dec 2026).
--   fetch_withdraw_profiles  says which accounts are in the person's own name, so the others are closed before they are picked.
--   get_quiz_result          says which topic a past game was on, so "Challenge a friend" opens that topic.
--   role_metrics             finds a person's questions by index instead of opening every question twice.
--   get_*_exists             "is this name taken" answered 403 since direct reads closed (_lock_01): they read as the owner now. They already
--                            take the person from the session, and answer only yes or no.
BEGIN;
CREATE INDEX IF NOT EXISTS questions_reviewed_by_gin ON public.questions_table USING gin (questions_reviewed_by);
CREATE OR REPLACE FUNCTION public.fetch_withdraw_profiles(p_locale text, p_method_id uuid, p_limit_by integer, p_after_profiles jsonb)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid;
    sortID TEXT;
  v_names text;
  v_rule boolean := public._withdraw_name_rule_on();
BEGIN
  -- [gate] server-authoritative identity via public.gate_check
  SELECT users_id INTO p_user_id FROM public.gate_check(NULL, p_locale);
    SELECT u.users_names INTO v_names FROM users_table u WHERE u.users_id = p_user_id;
    -- Extract sort ID from the passed JSONB object
    sortID := (p_after_profiles->>'sort_id')::TEXT;

    RETURN QUERY 
    SELECT jsonb_build_object(
      'payment_profile_id', ppt.payment_profile_id,
      'payment_method_id', ppt.payment_method_id,
      'payment_details', to_jsonb(pdt)  - 'payment_details_id',
      'users_id', ppt.users_id,
      -- [_tidy_01] a bank account in another name can't receive a withdrawal (_pay_04): say so before they pick it, not after.
      'own_name', (NOT v_rule OR coalesce(pm.payment_method_checker, '') <> 'PaymentMethod.bank_transfer' OR public._withdraw_name_ok(v_names, pdt.fullname)),
      'sort_created_id', ppt.sort_created_id
    )
    FROM payment_profile_table ppt 
    LEFT JOIN payment_details_table pdt ON pdt.payment_details_id = ppt.payment_details_id
    LEFT JOIN payment_method_table pm ON pm.payment_method_id = ppt.payment_method_id
    WHERE ppt.payment_profile_sell_active = TRUE
    AND ppt.payment_profile_receiver = FALSE
    AND ppt.users_id = p_user_id
    AND ppt.payment_method_id = p_method_id
    AND (sortID IS NULL 
    OR (ppt.sort_created_id)::TEXT > sortID::TEXT)
    ORDER BY (ppt.sort_created_id)::TEXT ASC
    LIMIT p_limit_by;

END;
$function$;

CREATE OR REPLACE FUNCTION public.get_quiz_result(p_locale text, p_pool_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  p_user_id uuid;
  p_country text;
  p_gender text;
  p_age text;
    result JSONB := '{"status": null, "members": [], "error": null, "called": "5500"}';
    quiz JSONB;
    question_total_count INT;
    v_topic uuid;
    members JSONB[];
BEGIN
  -- [gate] server-authoritative identity + demographics via public.gate_check
  SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age FROM public.gate_check(NULL, p_locale);
    -- Get pool status and job
    SELECT ct.challenge_question_count, pt.topics_id INTO question_total_count, v_topic
    FROM pools_table pt 
    LEFT JOIN challenge_table ct ON ct.challenge_id = pt.challenge_id
    WHERE pt.pools_id = p_pool_id AND pt.pools_completed_at IS NOT NULL;

    -- Check if count exist
    IF question_total_count IS NULL THEN
        result := jsonb_set(result, '{status}', '"Pool.not_available"');
        RETURN result;
    END IF;

    -- Get user's quiz data
    WITH user_data AS (
        SELECT 
            fm.pools_members_id,
            fm.users_id,
            fm.pools_members_rank,
            fm.pools_members_points,
            fm.pools_members_price,
            fm.pools_members_paid_amount,
            fm.pools_completed_question_tracker_size,
            fm.pools_completed_question_tracker_time,
            fm.pools_members_created_at,
            fm.pools_id,
            fm.sort_created_id,
            get_user_fields(
                fm.users_id,
                ARRAY['users_id', 'users_names', 'users_username', 'users_image', 'roles_id', 'roles_identity', 'roles_level'],
                p_locale,
                ARRAY['roles_table', 'roles_details'],
                ARRAY['roles_identity']
            ) as user_details
        FROM pools_members_table fm
        WHERE fm.users_id = p_user_id AND fm.pools_id = p_pool_id
    )
    SELECT
        jsonb_build_object(
            'pools_members_id', ud.pools_members_id,
            'pools_members_is_user', ud.users_id = p_user_id,
            'pools_members_rank', ud.pools_members_rank,
            'pools_members_points', ud.pools_members_points,
            'pools_members_price', ud.pools_members_price,
            'pools_members_paid_amount', ud.pools_members_paid_amount,
            'pools_completed_question_tracker_size', ud.pools_completed_question_tracker_size,
            'pools_completed_question_tracker_time', ud.pools_completed_question_tracker_time,
            'pools_members_created_at', ud.pools_members_created_at,
            'pools_id', ud.pools_id,
            'topics_id', v_topic,   -- [_tidy_01] so a friend can be sent the same topic
            'challenge_question_count', question_total_count,
            'sort_created_id', ud.sort_created_id,
            'users_details', ud.user_details
        ) INTO quiz
    FROM user_data ud;

    -- Get pool members
    SELECT array_agg(member) INTO members
    FROM fetch_pool_members(p_pool_id, p_locale, p_limit_by => 10, p_after_pool_members => NULL, p_for_ranking => TRUE) AS member;

    -- Build the result
    IF quiz IS NOT NULL THEN
        result := jsonb_set(result, '{quiz}', quiz);
    END IF;
    
    IF members IS NOT NULL THEN
        result := jsonb_set(result, '{members}', to_jsonb(members));
    END IF;
    
    result := jsonb_set(result, '{status}', '"Pool.success"');

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        -- Handle unexpected errors
        result := jsonb_set(result, '{status}', '"Pool.error"');
        result := jsonb_set(result, '{error}', to_jsonb('Error: ' || SQLERRM));
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.role_metrics(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  WITH me AS (SELECT ('$.* ? (@ == "' || p_user_id || '")')::jsonpath AS p
  ), answers AS (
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
    -- [_tidy_01] only the questions with this person's name on them, found by index: every one was opened before, twice, and the Roles page took 6 to 10 seconds.
    SELECT t.approval_status, true, false FROM questions_table t WHERE t.questions_created_by @? (SELECT p FROM me)
    UNION ALL
    SELECT NULL::jsonb, false, true FROM questions_table t WHERE t.questions_reviewed_by @? (SELECT p FROM me)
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

ALTER FUNCTION public.get_category_exists(text, uuid, boolean, text) SECURITY DEFINER;
ALTER FUNCTION public.get_topic_exists(text, uuid, uuid, boolean, text) SECURITY DEFINER;
ALTER FUNCTION public.get_question_exists(text, uuid, uuid, boolean, text) SECURITY DEFINER;
NOTIFY pgrst, 'reload schema';
COMMIT;
