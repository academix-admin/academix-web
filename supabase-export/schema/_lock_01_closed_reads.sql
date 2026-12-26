-- _lock_01: right answers, codes and people's activity are read through the server's functions only.
-- Found 26 Dec: with the public website key anyone could read options_table (the right answers), pools_question_table
-- (which questions a game holds), redeem codes, giveback passwords and private rooms' codes. No client reads these
-- tables directly (web, app, admin and the service-role Lambdas checked), so the rule the four money tables already
-- have (request.path must be a function call) is put on them too. Nothing is deleted; no function's grant changes.
BEGIN;
DO $m$ DECLARE t text; BEGIN
  FOREACH t IN ARRAY ARRAY['achievements_progress_table', 'daily_streaks_table', 'giveback_table', 'media_operation_table', 'mission_progress_table', 'option_tracker_table', 'options_table', 'personalized_table', 'pools_members_table', 'pools_question_table', 'question_tracker_table', 'questions_table', 'redeem_code_table', 'redirect_consume_table', 'redirect_link_table', 'topics_table', 'user_engagement_progress_table', 'users_followers_table'] LOOP
    IF to_regclass('public.' || t) IS NULL THEN RAISE WARNING '_lock_01: no table %', t; CONTINUE; END IF;
    EXECUTE format('DROP POLICY IF EXISTS ax_rpc_only_select ON public.%I', t);
    EXECUTE format('CREATE POLICY ax_rpc_only_select ON public.%I AS RESTRICTIVE FOR SELECT TO anon, authenticated USING ((current_setting(''request.path''::text, true) ~~ ''/rpc/%%''::text))', t);
  END LOOP;
END $m$;

-- A game's row is also read live by the players. A private one shows only to the people in it.
CREATE OR REPLACE FUNCTION public._in_pool(p_pools_id uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.pools_members_table m WHERE m.pools_id = p_pools_id AND m.users_id = auth.uid());
$$;
REVOKE ALL ON FUNCTION public._in_pool(uuid) FROM PUBLIC; GRANT EXECUTE ON FUNCTION public._in_pool(uuid) TO anon, authenticated, service_role;
DROP POLICY IF EXISTS ax_private_rooms ON public.pools_table;
CREATE POLICY ax_private_rooms ON public.pools_table AS RESTRICTIVE FOR SELECT TO anon, authenticated
  USING (COALESCE(current_setting('request.path', true), '') ~~ '/rpc/%' OR pools_auth = 'PoolAuth.public' OR public._in_pool(pools_id));

-- Called by other functions, triggers, jobs or the Lambdas (service role), never by a browser or the app.
CREATE OR REPLACE FUNCTION public._internal_path(p_path text) RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path TO '' AS $$
  SELECT COALESCE(p_path, '') ~ '%'            -- an escaped address is never sent by our clients
      OR COALESCE(p_path, '') ~ '^/rpc/_'
      OR COALESCE(p_path, '') = ANY (SELECT '/rpc/' || n FROM unnest(ARRAY['activate_user_account', 'calibrate_wallet_floats', 'calibrate_wallet_settlement_rates', 'cancel_pool_quiz', 'commit_quiz_pool_entry', 'complete_pool_quiz', 'complete_pool_users_charge', 'create_giveback_code', 'create_or_get_wallet_profile', 'create_or_join_public_quiz_pool', 'create_user_redeem_code', 'delete_pool_quiz', 'end_pool_quiz', 'feed_set_official', 'gamify_pool_quiz', 'get_accepted_questions', 'get_all_question_options', 'get_method_country_code', 'get_option_evaluation', 'get_transaction_for_credit_retry', 'grade_pool_quiz', 'handle_referral_payment', 'handle_user_payment', 'ingest_ip_geo', 'leave_active_quiz_pool', 'log_security_event', 'migrate_payment_method_network', 'new_option', 'pay_pool_quiz', 'prepare_pools_questions', 'request_ip_geo', 'reward_pool_quiz', 'set_transaction_retry_hash', 'settle_pool_quiz', 'start_pools_quiz', 'update_pool_status', 'update_user_payment', 'write_bonus_ledger_entry', 'write_cashout_ledger_entry', 'write_deposit_ledger_entry', 'write_giveback_ledger_entry', 'write_quiz_ledger_entry', 'write_wallet_ledger_entry']) n);
$$;
REVOKE ALL ON FUNCTION public._internal_path(text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.enforce_request()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  -- _lock_01: functions that only the server calls are not for a browser, whatever they are granted.
  IF COALESCE(NULLIF(current_setting('request.jwt.claims', true), '')::jsonb->>'role', 'anon') <> 'service_role'
     AND public._internal_path(current_setting('request.path', true)) THEN
    RAISE sqlstate 'PGRST' USING
      message = json_build_object('code', 'AX_INTERNAL', 'message', 'Not available')::text,
      detail = json_build_object('status', 403, 'headers', json_build_object())::text;
  END IF;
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

CREATE OR REPLACE FUNCTION public._may_see_answer(p_question uuid, p_user uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO '' AS $$
  SELECT EXISTS (SELECT 1 FROM public.questions_table q, jsonb_each_text(q.questions_created_by) c WHERE q.questions_id = p_question AND c.value = p_user::text)
      OR EXISTS (SELECT 1 FROM public.users_table u JOIN public.roles_table r ON r.roles_id = u.roles_id WHERE u.users_id = p_user AND r.roles_checker IN ('Roles.reviewer', 'Roles.academix_reviewer'));
$$;
REVOKE ALL ON FUNCTION public._may_see_answer(uuid, uuid) FROM PUBLIC, anon; GRANT EXECUTE ON FUNCTION public._may_see_answer(uuid, uuid) TO authenticated, service_role;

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
            AND public._may_see_answer(qt.questions_id, v_user_id)  -- _lock_01: its writer or a reviewer
        );

    RETURN result;
END;
$function$;

NOTIFY pgrst, 'reload schema';
COMMIT;
