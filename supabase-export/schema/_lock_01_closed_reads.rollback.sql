-- Back to before _lock_01 (the tables are open to the public key again: only if something broke).
BEGIN;
DO $m$ DECLARE t text; BEGIN
  FOREACH t IN ARRAY ARRAY['achievements_progress_table', 'daily_streaks_table', 'giveback_table', 'media_operation_table', 'mission_progress_table', 'option_tracker_table', 'options_table', 'personalized_table', 'pools_members_table', 'pools_question_table', 'question_tracker_table', 'questions_table', 'redeem_code_table', 'redirect_consume_table', 'redirect_link_table', 'topics_table', 'user_engagement_progress_table', 'users_followers_table'] LOOP IF to_regclass('public.' || t) IS NULL THEN RAISE WARNING '_lock_01: no table %', t; CONTINUE; END IF; EXECUTE format('DROP POLICY IF EXISTS ax_rpc_only_select ON public.%I', t); END LOOP;
END $m$;
DROP POLICY IF EXISTS ax_private_rooms ON public.pools_table;
CREATE OR REPLACE FUNCTION public.enforce_request()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF public.is_guest() THEN
    IF NOT public.guest_allowed_path(current_setting('request.path', true)) THEN
      RAISE sqlstate 'PGRST' USING
        message = json_build_object('code', 'AX_GUEST_NOT_ALLOWED', 'message', 'Sign up to do this')::text,
        detail = json_build_object('status', 403, 'headers', json_build_object())::text;
    END IF;
    RETURN; -- guests have no PIN, so no idle lock
  END IF;
  PERFORM public.enforce_session();
  -- _consent_01 (D15): an account under 18 waits for a guardian; only the consent screen and the session work.
  IF public._consent_needed(auth.uid()) AND NOT public.consent_allowed_path(current_setting('request.path', true)) THEN
    RAISE sqlstate 'PGRST' USING
      message = json_build_object('code', 'AX_GUARDIAN_CONSENT', 'message', 'A parent or guardian needs to approve this account')::text,
      detail = json_build_object('status', 403, 'headers', json_build_object())::text;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_question_evaluation(p_question_id uuid, p_locale text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    result jsonb;
BEGIN
    SELECT jsonb_build_object(
        'questions_id',qt.questions_id,
        'questions_image',qt.questions_image,
        'topics_id',qt.topics_id,
        'approval_status', (SELECT translation FROM translate(qt.approval_status, p_locale)),
        'question_time_table', jsonb_build_object(
           'question_time_id',qtit.question_time_id,
          'question_time_value',qtit.question_time_value
        ),
        'question_type_table', jsonb_build_object(
            'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity,p_locale)),
            'question_type_id',qtt.question_type_id
        ),
        'options_table', (SELECT jsonb_agg(option) FROM get_option_evaluation(v_user_id, qt.questions_id, p_locale) AS option),
        'age_control', (SELECT jsonb_agg(control) FROM build_control(qt.age_control, p_locale) AS control),
        'country_control', (SELECT jsonb_agg(control) FROM build_control(qt.country_control, p_locale) AS control),
        'language_control', (SELECT jsonb_agg(control) FROM build_control(qt.language_control, p_locale) AS control),
        'gender_control', (SELECT jsonb_agg(control) FROM build_control(qt.gender_control, p_locale) AS control),
        'decision_translation',qt.questions_identity,
        -- _trust_01: what the reviewer checks the answer against (this language only, no fallback)
        'questions_explanation', NULLIF(btrim(COALESCE(qt.questions_explanation->>p_locale, '')), ''),
        'questions_source', NULLIF(btrim(COALESCE(qt.questions_source, '')), ''),
        'questions_identity', (SELECT translation FROM translate(qt.questions_identity, p_locale)) ,
        'users_table', get_user_fields((SELECT translation::uuid from translate(qt.questions_created_by, p_locale)) , ARRAY['users_id', 'users_names', 'users_username'])
    )
    INTO result
    FROM questions_table qt
    LEFT JOIN question_time_table qtit ON qt.question_time_id = qtit.question_time_id
    LEFT JOIN question_type_table qtt ON qt.question_type_id = qtt.question_type_id
    WHERE
        (
            (SELECT permission_checker((SELECT translation::uuid FROM translate(qt.questions_created_by,p_locale)), v_user_id)) = TRUE
            AND qt.questions_id = p_question_id
        );

    RETURN result;
END;
$function$;

DROP FUNCTION IF EXISTS public._in_pool(uuid); DROP FUNCTION IF EXISTS public._internal_path(text); DROP FUNCTION IF EXISTS public._may_see_answer(uuid, uuid);
NOTIFY pgrst, 'reload schema';
COMMIT;
