-- _topic_01: adding a topic or a category (owner, 26 Dec 2026: the data entry pages).
--   1. A new topic was saved as 'Aprroval.open'. Reviewers list 'Approval.open', so none ever reached one, and its writer's
--      work page counted it as sent back. The word is right, and the topics saved with the wrong one are put right.
--   2. Changing a topic, category or question took any id: a creator could rename another person's and put their own name on it.
--      Now only your own words, or a language it is not in yet.
--   3. Your own topics and categories left your list after 7 days: that part needed a settings row nothing makes. The settings
--      are now also only yours (a second person's row would have shown the topic twice).
--   4. Pictures: the writer's own stored picture (_media_01), and as they were once approved. Same rule as _media_02.
--   5. The three submit functions are the content services' only (they run the name past the checker first); a browser could
--      call them straight and skip it.
-- No signature changes.
BEGIN;
CREATE OR REPLACE FUNCTION public.submit_topic_content(p_locale text, p_country_control jsonb[], p_language_control jsonb[], p_gender_control jsonb[], p_age_control jsonb[], p_category_id uuid, p_user_id uuid, p_public boolean, p_topic_text text, p_topics_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  result JSONB := '{"status": null, "error": null, "topics_details": null}';
  group_id UUID;
  topics_details JSONB;
  is_update BOOLEAN := FALSE;
  age_control_json JSONB;
  language_control_json JSONB;
  gender_control_json JSONB;
  country_control_json JSONB;
BEGIN
  -- [idor-guard] a JWT caller acts as their own id; ONLY a genuine service-role caller (the Lambda,
  -- authorizer-verified id) may supply p_user_id directly — checked via session_user/JWT role, not
  -- just "auth.uid() happens to be null" (also true for an anonymous PostgREST caller, who could
  -- previously pass ANY p_user_id and forge content as them).
  IF NOT (coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres')) THEN
    p_user_id := auth.uid();
  END IF;
  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode = '42501';
  END IF;
  -- Server-authoritative role gate: only a creator+ role may author.
  PERFORM public.assert_can_contribute(p_user_id, 'public');

    -- ---------------------------------------------------------------
    -- UPDATE MODE VALIDATION
    -- ---------------------------------------------------------------
    IF p_topics_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM topics_table WHERE topics_id = p_topics_id
        ) THEN
            result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
            result := jsonb_set(result, '{error}', '"Topic not found for the provided p_topics_id"', false);
            RETURN result;
        END IF;

        -- _topic_01: only what you wrote in this language yourself, or a language it is not in yet (a translation).
        IF EXISTS (
            SELECT 1 FROM topics_table
            WHERE topics_id = p_topics_id AND topics_identity ? p_locale AND (topics_created_by ->> p_locale) IS DISTINCT FROM p_user_id::text
        ) THEN
            result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
            result := jsonb_set(result, '{error}', '"not_yours"', false);
            RETURN result;
        END IF;

        is_update := TRUE;
    END IF;


    -- Generate control JSON objects
    age_control_json      := save_control_details('Control.age',      p_age_control,      p_locale);
    language_control_json := save_control_details('Control.language', p_language_control, p_locale);
    gender_control_json   := save_control_details('Control.gender',   p_gender_control,   p_locale);
    country_control_json  := save_control_details('Control.country',  p_country_control,  p_locale);

    IF is_update THEN
        -- ---------------------------------------------------------------
        -- UPDATE MODE: merge new locale into existing topics_identity
        -- ---------------------------------------------------------------
        UPDATE topics_table
        SET
            topics_identity   = topics_identity   || jsonb_build_object(p_locale, p_topic_text),
            topics_created_by = topics_created_by || jsonb_build_object(p_locale, p_user_id),
            approval_status = approval_status || jsonb_build_object(p_locale, 'Approval.open'),
            age_control       = age_control       || age_control_json,
            language_control  = language_control  || language_control_json,
            gender_control    = gender_control    || gender_control_json,
            country_control   = country_control   || country_control_json,
            topics_updated_at = NOW()
        WHERE topics_id = p_topics_id
        RETURNING
            jsonb_build_object(
                'topics_id',             topics_id,
                'topics_image',          topics_image,
                'topics_created_at',     topics_created_at,
                'topics_updated_at',     topics_updated_at,
                'sort_created_id',       sort_created_id,
                'sort_updated_id',       sort_updated_id,
                'topics_identity',       (SELECT translation FROM translate(topics_identity,  p_locale)),
                'approval',                  (SELECT translation FROM translate(approval_status, p_locale)),
                'reviewer_id',           (SELECT translation FROM translate(topics_reviewed_by, p_locale)),
                'topic_category_id',     topic_category_id,
                'user_created_question', 0,
                'general_questions',     0,
                'topic_settings', jsonb_build_object(
                    'is_favourite',        FALSE,
                    'is_recents',          FALSE,
                    'settings_updated_at', NULL
                ),
                'creator_details',    get_user_fields(p_user_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                'age_control',        (SELECT jsonb_agg(control) FROM build_control(topics_table.age_control,      p_locale) AS control),
                'country_control',    (SELECT jsonb_agg(control) FROM build_control(topics_table.country_control,  p_locale) AS control),
                'language_control',   (SELECT jsonb_agg(control) FROM build_control(topics_table.language_control, p_locale) AS control),
                'gender_control',     (SELECT jsonb_agg(control) FROM build_control(topics_table.gender_control,   p_locale) AS control)
            ) INTO topics_details;

    ELSE
        -- ---------------------------------------------------------------
        -- INSERT MODE: create a brand-new topic
        -- ---------------------------------------------------------------
        INSERT INTO topics_table (
            topics_identity,
            topics_created_by,
            topics_reviewed_by,
            topic_category_id,
            age_control,
            language_control,
            gender_control,
            country_control,
            topics_visible,
            approval_status
        )
        VALUES (
            jsonb_build_object(p_locale, p_topic_text),
            jsonb_build_object(p_locale, p_user_id),
            '{}'::jsonb,
            p_category_id,
            age_control_json,
            language_control_json,
            gender_control_json,
            country_control_json,
            p_public,
            jsonb_build_object(p_locale, 'Approval.open')
        )
        RETURNING
            jsonb_build_object(
                'topics_id',             topics_id,
                'topics_image',          topics_image,
                'topics_created_at',     topics_created_at,
                'topics_updated_at',     topics_updated_at,
                'sort_created_id',       sort_created_id,
                'sort_updated_id',       sort_updated_id,
                'topics_identity',       (SELECT translation FROM translate(topics_identity,    p_locale)),
                'approval',                  (SELECT translation FROM translate(approval_status, p_locale)),
                'reviewer_id',           (SELECT translation FROM translate(topics_reviewed_by, p_locale)),
                'topic_category_id',     topic_category_id,
                'user_created_question', 0,
                'general_questions',     0,
                'topic_settings', jsonb_build_object(
                    'is_favourite',        FALSE,
                    'is_recents',          FALSE,
                    'settings_updated_at', NULL
                ),
                'creator_details',    get_user_fields(p_user_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                'age_control',        (SELECT jsonb_agg(control) FROM build_control(age_control,      p_locale) AS control),
                'country_control',    (SELECT jsonb_agg(control) FROM build_control(country_control,  p_locale) AS control),
                'language_control',   (SELECT jsonb_agg(control) FROM build_control(language_control, p_locale) AS control),
                'gender_control',     (SELECT jsonb_agg(control) FROM build_control(gender_control,   p_locale) AS control)
            ) INTO topics_details;
    END IF;

    IF topics_details IS NULL THEN
        result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
        RETURN result;
    END IF;

    result := jsonb_set(result, '{status}', '"ContentSubmission.success"', false);
    result := jsonb_set(result, '{topics_details}', topics_details, false);

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_category_content(p_locale text, p_country_control jsonb[], p_language_control jsonb[], p_gender_control jsonb[], p_age_control jsonb[], p_user_id uuid, p_public boolean, p_topic_category_text text, p_topic_category_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  result JSONB := '{"status": null, "error": null, "category_details": null}';
  category_details JSONB;
  is_update BOOLEAN := FALSE;
  age_control_json JSONB;
  language_control_json JSONB;
  gender_control_json JSONB;
  country_control_json JSONB;
BEGIN
  -- [idor-guard] a JWT caller acts as their own id; ONLY a genuine service-role caller (the Lambda,
  -- authorizer-verified id) may supply p_user_id directly — checked via session_user/JWT role, not
  -- just "auth.uid() happens to be null" (also true for an anonymous PostgREST caller, who could
  -- previously pass ANY p_user_id and forge content as them).
  IF NOT (coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres')) THEN
    p_user_id := auth.uid();
  END IF;
  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode = '42501';
  END IF;
  -- Server-authoritative role gate: only a creator+ role may author.
  PERFORM public.assert_can_contribute(p_user_id, 'public');

    -- ---------------------------------------------------------------
    -- UPDATE MODE VALIDATION
    -- ---------------------------------------------------------------
    IF p_topic_category_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1 FROM topic_category_table WHERE topic_category_id = p_topic_category_id
        ) THEN
            result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
            result := jsonb_set(result, '{error}', '"Category not found for the provided p_topic_category_id"', false);
            RETURN result;
        END IF;

        -- _topic_01: only what you wrote in this language yourself, or a language it is not in yet (a translation).
        IF EXISTS (
            SELECT 1 FROM topic_category_table
            WHERE topic_category_id = p_topic_category_id AND topic_category_identity ? p_locale AND (topic_category_created_by ->> p_locale) IS DISTINCT FROM p_user_id::text
        ) THEN
            result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
            result := jsonb_set(result, '{error}', '"not_yours"', false);
            RETURN result;
        END IF;

        is_update := TRUE;
    END IF;


    -- Generate control JSON objects
    age_control_json      := save_control_details('Control.age',      p_age_control,      p_locale);
    language_control_json := save_control_details('Control.language', p_language_control, p_locale);
    gender_control_json   := save_control_details('Control.gender',   p_gender_control,   p_locale);
    country_control_json  := save_control_details('Control.country',  p_country_control,  p_locale);

    IF is_update THEN
        -- ---------------------------------------------------------------
        -- UPDATE MODE: merge new locale into existing identity
        -- ---------------------------------------------------------------
        UPDATE topic_category_table
        SET
            topic_category_identity = topic_category_identity || jsonb_build_object(p_locale, p_topic_category_text),
            topic_category_created_by = topic_category_created_by || jsonb_build_object(p_locale, p_user_id),
            approval_status = approval_status || jsonb_build_object(p_locale, 'Approval.open'),
            age_control              = age_control              || age_control_json,
            language_control         = language_control         || language_control_json,
            gender_control           = gender_control           || gender_control_json,
            country_control          = country_control          || country_control_json,
            topic_category_updated_at = NOW()
        WHERE topic_category_id = p_topic_category_id
        RETURNING
            jsonb_build_object(
                'topic_category_id',         topic_category_id,
                'topic_category_image',      topic_category_image,
                'topic_category_created_at', topic_category_created_at,
                'topic_category_updated_at', topic_category_updated_at,
                'topic_category_identity',   (SELECT translation FROM translate(topic_category_identity,   p_locale)),
                'sort_created_id',           sort_created_id,
                'sort_updated_id',           sort_updated_id,
                'reviewer_id',               (SELECT translation FROM translate(topic_category_reviewed_by, p_locale)),
                'approval',                  (SELECT translation FROM translate(approval_status, p_locale)),
                'user_created_topic',        0,
                'user_created_question',     0,
                'topic_settings', jsonb_build_object(
                    'is_favourite',        FALSE,
                    'is_recents',          FALSE,
                    'settings_updated_at', NULL
                ),
                'creator_details',    get_user_fields(p_user_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                'age_control',        (SELECT jsonb_agg(control) FROM build_control(topic_category_table.age_control,      p_locale) AS control),
                'country_control',    (SELECT jsonb_agg(control) FROM build_control(topic_category_table.country_control,  p_locale) AS control),
                'language_control',   (SELECT jsonb_agg(control) FROM build_control(topic_category_table.language_control, p_locale) AS control),
                'gender_control',     (SELECT jsonb_agg(control) FROM build_control(topic_category_table.gender_control,   p_locale) AS control)
            ) INTO category_details;

    ELSE
        -- ---------------------------------------------------------------
        -- INSERT MODE: create a brand-new category
        -- ---------------------------------------------------------------
        INSERT INTO topic_category_table (
            topic_category_identity,
            topic_category_created_by,
            topic_category_reviewed_by,
            age_control,
            language_control,
            gender_control,
            country_control,
            topic_category_visible,
            approval_status
        )
        VALUES (
            jsonb_build_object(p_locale, p_topic_category_text),
            jsonb_build_object(p_locale, p_user_id),
            '{}'::jsonb,
            age_control_json,
            language_control_json,
            gender_control_json,
            country_control_json,
            p_public,
            json_build_object(p_locale, 'Approval.open')
        )
        RETURNING
            jsonb_build_object(
                'topic_category_id',         topic_category_id,
                'topic_category_image',      topic_category_image,
                'topic_category_created_at', topic_category_created_at,
                'topic_category_updated_at', topic_category_updated_at,
                'topic_category_identity',   (SELECT translation FROM translate(topic_category_identity,   p_locale)),
                'sort_created_id',           sort_created_id,
                'sort_updated_id',           sort_updated_id,
                'reviewer_id',               (SELECT translation FROM translate(topic_category_reviewed_by, p_locale)),
                'approval',                  (SELECT translation FROM translate(approval_status, p_locale)),
                'user_created_topic',        0,
                'user_created_question',     0,
                'topic_settings', jsonb_build_object(
                    'is_favourite',        FALSE,
                    'is_recents',          FALSE,
                    'settings_updated_at', NULL
                ),
                'creator_details',    get_user_fields(p_user_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                'age_control',        (SELECT jsonb_agg(control) FROM build_control(age_control,      p_locale) AS control),
                'country_control',    (SELECT jsonb_agg(control) FROM build_control(country_control,  p_locale) AS control),
                'language_control',   (SELECT jsonb_agg(control) FROM build_control(language_control, p_locale) AS control),
                'gender_control',     (SELECT jsonb_agg(control) FROM build_control(gender_control,   p_locale) AS control)
            ) INTO category_details;
    END IF;

    IF category_details IS NULL THEN
        result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
        RETURN result;
    END IF;

    result := jsonb_set(result, '{status}', '"ContentSubmission.success"', false);
    result := jsonb_set(result, '{category_details}', category_details, false);

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_question_content(p_locale text, p_country_control jsonb[], p_language_control jsonb[], p_gender_control jsonb[], p_age_control jsonb[], p_topic_id uuid, p_time_id uuid, p_type_id uuid, p_user_id uuid, p_public boolean, p_question_text text, p_options jsonb[], p_questions_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
  result JSONB := '{"status": null, "error": null, "questions_details": null, "options_id_details": null}';
  group_id UUID;
  category_id UUID;
  question_id UUID;
  questions_details JSONB;
  options_id_details JSONB := '{}';
  option JSONB;
  saved_id UUID;
  i INT;
  id TEXT;
  identity_text TEXT;
  correct BOOLEAN;
  min NUMERIC;
  max NUMERIC;
  unit TEXT;
  age_control_json JSONB;
  language_control_json JSONB;
  gender_control_json JSONB;
  country_control_json JSONB;
  questions_identity_json JSONB;
  questions_created_by_json JSONB;
  questions_reviewed_by_json JSONB;
  is_update BOOLEAN := FALSE;

  -- Validation helpers
  provided_option_id UUID;
  bad_option_ids TEXT := '';
  missing_option_ids TEXT := '';
  actual_option_count INT;
BEGIN
    -- [idor-guard] a JWT caller acts as their own id; ONLY a genuine service-role caller (the Lambda,
    -- authorizer-verified id) may supply p_user_id directly — checked via session_user/JWT role, not
    -- just "auth.uid() happens to be null" (also true for an anonymous PostgREST caller, who could
    -- previously pass ANY p_user_id and forge content as them).
    IF NOT (coalesce(auth.jwt()->>'role', '') = 'service_role' OR session_user IN ('service_role', 'postgres')) THEN
      p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
      RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode = '42501';
    END IF;
    -- Server-authoritative role gate: only a creator+ role may author.
    PERFORM public.assert_can_contribute(p_user_id, 'public');

    -- ---------------------------------------------------------------
    -- UPDATE MODE VALIDATION
    -- ---------------------------------------------------------------
    IF p_questions_id IS NOT NULL THEN

        -- 1. Check the question itself exists
        IF NOT EXISTS (
            SELECT 1 FROM questions_table WHERE questions_id = p_questions_id
        ) THEN
            result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
            result := jsonb_set(result, '{error}', '"Question not found for the provided p_questions_id"', false);
            RETURN result;
        END IF;

        -- _topic_01: only what you wrote in this language yourself, or a language it is not in yet (a translation).
        IF EXISTS (
            SELECT 1 FROM questions_table
            WHERE questions_id = p_questions_id AND questions_identity ? p_locale AND (questions_created_by ->> p_locale) IS DISTINCT FROM p_user_id::text
        ) THEN
            result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
            result := jsonb_set(result, '{error}', '"not_yours"', false);
            RETURN result;
        END IF;

        -- 2. Every option in p_options must carry an options_id field
        IF p_options IS NOT NULL AND array_length(p_options, 1) > 0 THEN
            FOR i IN 1..array_length(p_options, 1) LOOP
                option := p_options[i];

                -- 2a. Reject any option that is missing the options_id field entirely
                IF (option->>'options_id') IS NULL THEN
                    result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
                    result := jsonb_set(result, '{error}',
                        to_jsonb('Option at index ' || i || ' is missing the required options_id field when p_questions_id is provided'),
                        false);
                    RETURN result;
                END IF;

                provided_option_id := (option->>'options_id')::UUID;

                -- 2b. Reject if the options_id does not exist in options_table
                --     AND is not linked to the given question
                IF NOT EXISTS (
                    SELECT 1 FROM options_table
                    WHERE options_id   = provided_option_id
                      AND questions_id = p_questions_id
                ) THEN
                    bad_option_ids := bad_option_ids || provided_option_id::TEXT || ', ';
                END IF;
            END LOOP;

            IF bad_option_ids <> '' THEN
                bad_option_ids := rtrim(bad_option_ids, ', ');
                result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
                result := jsonb_set(result, '{error}',
                    to_jsonb('The following options_id values do not exist or do not belong to question ' || p_questions_id::TEXT || ': ' || bad_option_ids),
                    false);
                RETURN result;
            END IF;

            -- 2c. The number of options provided must match the total options
            --     that actually belong to this question (no partial translations)
            SELECT COUNT(*) INTO actual_option_count
            FROM options_table
            WHERE questions_id = p_questions_id;

            IF array_length(p_options, 1) <> actual_option_count THEN
                result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
                result := jsonb_set(result, '{error}',
                    to_jsonb('Expected ' || actual_option_count || ' option(s) for this question but ' || array_length(p_options, 1) || ' were provided'),
                    false);
                RETURN result;
            END IF;
        END IF;

        is_update := TRUE;
        question_id := p_questions_id;
    END IF;


    -- Get category_id from topic
    SELECT tct.topic_category_id INTO category_id
    FROM topics_table tt
    LEFT JOIN topic_category_table tct ON tt.topic_category_id = tct.topic_category_id
    WHERE tt.topics_id = p_topic_id;

    -- Generate control JSON objects
    age_control_json      := save_control_details('Control.age',      p_age_control,      p_locale);
    language_control_json := save_control_details('Control.language', p_language_control, p_locale);
    gender_control_json   := save_control_details('Control.gender',   p_gender_control,   p_locale);
    country_control_json  := save_control_details('Control.country',  p_country_control,  p_locale);

    IF is_update THEN
        -- ---------------------------------------------------------------
        -- UPDATE MODE: merge new locale into existing JSONB fields
        -- ---------------------------------------------------------------
        UPDATE questions_table
        SET
            questions_identity   = questions_identity   || jsonb_build_object(p_locale, p_question_text),
            questions_created_by = questions_created_by || jsonb_build_object(p_locale, p_user_id),
            approval_status = approval_status || jsonb_build_object(p_locale, 'Approval.open'),
            age_control          = age_control          || age_control_json,
            language_control     = language_control     || language_control_json,
            gender_control       = gender_control       || gender_control_json,
            country_control      = country_control      || country_control_json,
            questions_updated_at = NOW()
        WHERE questions_id = p_questions_id
        RETURNING
            jsonb_build_object(
                'questions_id',         questions_id,
                'questions_image',      questions_image,
                'questions_created_at', questions_created_at,
                'questions_updated_at', questions_updated_at,
                'sort_created_id',      sort_created_id,
                'sort_updated_id',      sort_updated_id,
                'questions_text',       (SELECT * FROM reformat_text((SELECT translation FROM translate(questions_identity, p_locale)))),
                'approval',                  (SELECT translation FROM translate(approval_status, p_locale)),
                'reviewer_id',          (SELECT translation FROM translate(questions_reviewed_by, p_locale)),
                'topics_id',            topics_id,
                'option_simple_data',   0,
                'time_data', (
                    SELECT jsonb_build_object(
                        'question_time_id',    qtit.question_time_id,
                        'question_time_value', qtit.question_time_value
                    ) FROM question_time_table qtit
                    WHERE qtit.question_time_id = questions_table.question_time_id
                ),
                'type_data', (
                    SELECT jsonb_build_object(
                        'question_type_id',       qtt.question_type_id,
                        'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale))
                    ) FROM question_type_table qtt
                    WHERE qtt.question_type_id = questions_table.question_type_id
                ),
                'creator_details',    get_user_fields(p_user_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                'age_control',        (SELECT jsonb_agg(control) FROM build_control(questions_table.age_control,      p_locale) AS control),
                'country_control',    (SELECT jsonb_agg(control) FROM build_control(questions_table.country_control,  p_locale) AS control),
                'language_control',   (SELECT jsonb_agg(control) FROM build_control(questions_table.language_control, p_locale) AS control),
                'gender_control',     (SELECT jsonb_agg(control) FROM build_control(questions_table.gender_control,   p_locale) AS control)
            ) INTO questions_details;

    ELSE
        -- ---------------------------------------------------------------
        -- INSERT MODE: create a brand-new question
        -- ---------------------------------------------------------------
        questions_identity_json    := jsonb_build_object(p_locale, p_question_text);
        questions_created_by_json  := jsonb_build_object(p_locale, p_user_id);
        questions_reviewed_by_json := '{}'::jsonb;

        INSERT INTO questions_table (
            questions_identity,
            topics_id,
            topic_category_id,
            age_control,
            language_control,
            gender_control,
            country_control,
            questions_visible,
            approval_status,
            question_time_id,
            question_type_id,
            questions_created_by,
            questions_reviewed_by
        )
        VALUES (
            questions_identity_json,
            p_topic_id,
            category_id,
            age_control_json,
            language_control_json,
            gender_control_json,
            country_control_json,
            p_public,
            jsonb_build_object(p_locale, 'Approval.open'),
            p_time_id,
            p_type_id,
            questions_created_by_json,
            questions_reviewed_by_json
        )
        RETURNING
            jsonb_build_object(
                'questions_id',         questions_id,
                'questions_image',      questions_image,
                'questions_created_at', questions_created_at,
                'questions_updated_at', questions_updated_at,
                'sort_created_id',      sort_created_id,
                'sort_updated_id',      sort_updated_id,
                'questions_text',       (SELECT * FROM reformat_text((SELECT translation FROM translate(questions_identity, p_locale)))),
                'approval',                  (SELECT translation FROM translate(approval_status, p_locale)),
                'reviewer_id',          (SELECT translation FROM translate(questions_reviewed_by, p_locale)),
                'topics_id',            topics_id,
                'option_simple_data',   0,
                'time_data', (
                    SELECT jsonb_build_object(
                        'question_time_id',    qtit.question_time_id,
                        'question_time_value', qtit.question_time_value
                    ) FROM question_time_table qtit
                    WHERE qtit.question_time_id = questions_table.question_time_id
                ),
                'type_data', (
                    SELECT jsonb_build_object(
                        'question_type_id',       qtt.question_type_id,
                        'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, p_locale))
                    ) FROM question_type_table qtt
                    WHERE qtt.question_type_id = questions_table.question_type_id
                ),
                'creator_details',    get_user_fields(p_user_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
                'age_control',        (SELECT jsonb_agg(control) FROM build_control(questions_table.age_control,      p_locale) AS control),
                'country_control',    (SELECT jsonb_agg(control) FROM build_control(questions_table.country_control,  p_locale) AS control),
                'language_control',   (SELECT jsonb_agg(control) FROM build_control(questions_table.language_control, p_locale) AS control),
                'gender_control',     (SELECT jsonb_agg(control) FROM build_control(questions_table.gender_control,   p_locale) AS control)
            ), questions_id INTO questions_details, question_id;
    END IF;

    IF questions_details IS NULL THEN
        result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
        RETURN result;
    END IF;

    -- ---------------------------------------------------------------
    -- OPTIONS
    -- ---------------------------------------------------------------
    IF question_id IS NOT NULL AND p_options IS NOT NULL AND array_length(p_options, 1) > 0 THEN
        FOR i IN 1..array_length(p_options, 1) LOOP
            option        := p_options[i];
            id            := (option->>'id')::TEXT;
            identity_text := (option->>'option')::TEXT;
            correct       := (option->>'is_correct')::BOOLEAN;
            min           := (option->>'min')::NUMERIC;
            max           := (option->>'max')::NUMERIC;
            unit          := (option->>'unit')::TEXT;

            DECLARE
                options_identity_json JSONB;
                existing_option_id UUID;
            BEGIN
                IF is_update THEN
                    existing_option_id := (option->>'options_id')::UUID;

                    UPDATE options_table
                    SET options_identity = options_identity || jsonb_build_object(p_locale, identity_text)
                    WHERE options_id   = existing_option_id
                      AND questions_id = question_id
                    RETURNING options_id INTO saved_id;
                ELSE
                    options_identity_json := jsonb_build_object(p_locale, identity_text);

                    INSERT INTO options_table (
                        questions_id,
                        options_is_correct,
                        options_identity,
                        options_min,
                        options_max,
                        options_unit
                    ) VALUES (
                        question_id,
                        correct,
                        options_identity_json,
                        min,
                        max,
                        unit
                    ) RETURNING options_id INTO saved_id;
                END IF;

                IF saved_id IS NOT NULL THEN
                    options_id_details := jsonb_set(options_id_details, ARRAY[id], to_jsonb(saved_id::TEXT));
                END IF;
            END;
        END LOOP;
    END IF;

    -- Update option count
    questions_details := jsonb_set(
        questions_details,
        '{option_simple_data}',
        to_jsonb(COALESCE((SELECT count(*) FROM jsonb_object_keys(options_id_details)), 0)),
        false
    );

    result := jsonb_set(result, '{status}', '"ContentSubmission.success"', false);
    result := jsonb_set(result, '{questions_details}', questions_details, false);
    result := jsonb_set(result, '{options_id_details}', options_id_details, false);

    RETURN result;

EXCEPTION
    WHEN OTHERS THEN
        result := jsonb_set(result, '{error}', to_jsonb(SQLERRM), false);
        result := jsonb_set(result, '{status}', '"ContentSubmission.error"', false);
        RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_topic_image(p_locale text, p_topic_id uuid, p_image_path text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    update_count INTEGER;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN FALSE;
    END IF;

    -- _topic_01: only a picture this person stored themselves (it can never change after), or none.
    IF p_image_path IS NOT NULL AND NOT public.picture_is_mine(p_image_path) THEN
        RETURN FALSE;
    END IF;

    UPDATE topics_table
    SET topics_image = p_image_path
    WHERE topics_id = p_topic_id
      AND (SELECT translation::uuid FROM translate(topics_created_by, p_locale)) = v_user_id
      AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(approval_status) a WHERE a.value = 'Approval.approved');  -- what was checked stays

    GET DIAGNOSTICS update_count = ROW_COUNT;
    RETURN update_count > 0;
END;
$function$;

CREATE OR REPLACE FUNCTION public.update_category_image(p_locale text, p_category_id uuid, p_image_path text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id uuid := auth.uid();
    update_count INTEGER;
BEGIN
    IF v_user_id IS NULL THEN
        RETURN FALSE;
    END IF;

    -- _topic_01: only a picture this person stored themselves (it can never change after), or none.
    IF p_image_path IS NOT NULL AND NOT public.picture_is_mine(p_image_path) THEN
        RETURN FALSE;
    END IF;

    UPDATE topic_category_table
    SET topic_category_image = p_image_path
    WHERE topic_category_id = p_category_id
      AND (SELECT translation::uuid FROM translate(topic_category_created_by, p_locale)) = v_user_id
      AND NOT EXISTS (SELECT 1 FROM jsonb_each_text(approval_status) a WHERE a.value = 'Approval.approved');  -- what was checked stays

    GET DIAGNOSTICS update_count = ROW_COUNT;
    RETURN update_count > 0;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fetch_topics(p_locale text, p_limit_by integer, p_after_topics jsonb, p_type text, p_category_id uuid DEFAULT NULL::uuid, p_reviewer_tab text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    sortID TEXT;
    p_user_id uuid;
    p_country text;
    p_gender  text;
    p_age     text;
    v_own_locale text;
    v_locale text;
BEGIN
    -- [gate] server-authoritative identity + demographics (never client-sent), via gate_check.
    SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age
    FROM public.gate_check(NULL, p_locale);
    sortID := (p_after_topics->>'sort_id')::TEXT;

    -- "My own content" tabs (creator/reviewer/private/favourite/recent) must key off the CALLER'S
    -- own language, never the client-sent p_locale — see fetch_categories for the full rationale.
    IF p_type IN ('creator', 'reviewer', 'private', 'favourite', 'recent') THEN
        SELECT LOWER(COALESCE(
            CASE WHEN ut.translation_language_verified THEN tlt.language_code END,
            lt.language_code
        )) INTO v_own_locale
        FROM users_table ut
        LEFT JOIN language_table lt ON lt.language_id = ut.language_id
        LEFT JOIN language_table tlt ON tlt.language_id = ut.translation_language_id
        WHERE ut.users_id = p_user_id;
        v_locale := COALESCE(v_own_locale, p_locale);
    ELSE
        v_locale := p_locale;
    END IF;

    RETURN QUERY
    WITH filtered_topics AS (
        SELECT
            tt.topics_id,
            tt.topics_created_at,
            tt.topics_updated_at,
            tt.sort_created_id,
            tt.sort_updated_id,
            tt.topics_identity,
            tt.topic_category_id,
            tt.age_control,
            tt.country_control,
            tt.language_control,
            tt.gender_control,
            tt.topics_visible,
            tt.topics_image,
            tst.topic_is_favourite,
            tst.topic_is_recent,
            tst.topic_settings_updated_at,
            tst.sort_updated_id AS settings_sort_id,
            tt.approval_status,
            (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)) AS users_creator_id,
            (SELECT translation::uuid FROM translate(tt.topics_reviewed_by, v_locale)) AS users_reviewer_id
        FROM topics_table tt
        LEFT JOIN topic_settings_table tst ON tt.topics_id = tst.topics_id AND tst.users_id = p_user_id
        WHERE
            (SELECT * FROM fetch_general_content_check(
                (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)),
                p_user_id,
                (SELECT translation FROM translate(tt.topics_identity, v_locale)),
                (SELECT translation::uuid FROM translate(tt.topics_reviewed_by, v_locale)),
                (SELECT value FROM decontrol(tt.language_control, v_locale)),
                (SELECT value FROM decontrol(tt.country_control, p_country)),
                (SELECT value FROM decontrol(tt.gender_control, p_gender)),
                (SELECT value FROM decontrol(tt.age_control, p_age)),
                tt.topics_visible,
                (SELECT translation FROM translate(tt.approval_status, v_locale))
            )) = true

            AND (p_category_id = tt.topic_category_id::uuid OR p_type = 'reviewer')

            AND (p_type <> 'reviewer' OR (p_type = 'reviewer'
                AND p_reviewer_tab IS NOT NULL
                AND get_approval_checker(
                    p_user_id,
                    p_reviewer_tab,
                    (SELECT translation FROM translate(tt.approval_status, v_locale)),
                    (SELECT translation::uuid FROM translate(tt.topics_reviewed_by, v_locale))
                ) = true))

            AND (p_type <> 'creator' OR (p_type = 'creator'
                AND (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)) <> p_user_id))

            AND (p_type <> 'private' OR (p_type = 'private'
                AND (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)) = p_user_id
                AND (sortID IS NULL OR tt.sort_created_id::text < sortID::text)
                AND tst.topic_is_favourite IS NOT TRUE
                AND (tt.topics_updated_at::timestamptz <= NOW() - INTERVAL '7 days'
                    OR tt.topics_updated_at::timestamptz IS NULL)
            ))

            AND (p_type <> 'favourite' OR (p_type = 'favourite'
                AND (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)) = p_user_id
                AND tst.topic_is_favourite::boolean = true
                AND (sortID IS NULL OR tst.sort_updated_id::text < sortID::text)
            ))

            AND (p_type <> 'recent' OR (p_type = 'recent'
                AND (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)) = p_user_id
                AND tt.topics_updated_at::timestamptz IS NOT NULL
                AND tt.topics_updated_at::timestamptz > NOW() - INTERVAL '7 days'
                AND (sortID IS NULL OR tt.sort_updated_id::text < sortID::text)
            ))

            AND (p_type NOT IN ('creator', 'reviewer') OR (p_type IN ('creator', 'reviewer')
                AND (sortID IS NULL OR tt.sort_updated_id::text < sortID::text)
            ))

        ORDER BY
            CASE WHEN p_type IN ('reviewer', 'creator', 'recent') THEN tt.sort_updated_id::text ELSE NULL END DESC,
            CASE WHEN p_type = 'private' THEN tt.sort_created_id::text ELSE NULL END DESC,
            CASE WHEN p_type = 'favourite' THEN tst.sort_updated_id::text ELSE NULL END DESC
        LIMIT p_limit_by
    )
    SELECT
        jsonb_build_object(
            'topics_id', ft.topics_id,
            'topics_image', ft.topics_image,
            'topics_created_at', ft.topics_created_at,
            'topics_updated_at', ft.topics_updated_at,
            'sort_created_id', ft.sort_created_id,
            'sort_updated_id', ft.sort_updated_id,
            'topics_identity', (SELECT translation FROM translate(ft.topics_identity, v_locale)),
            'approval', (SELECT translation FROM translate(ft.approval_status, v_locale)),
            'reviewer_id', ft.users_reviewer_id,
            'topic_category_id', ft.topic_category_id,
            'user_created_question', (SELECT COUNT(cq.questions_id) FROM questions_table cq
                                  WHERE cq.topics_id = ft.topics_id
                                  AND (SELECT translation::uuid FROM translate(cq.questions_created_by, v_locale)) = p_user_id),
            'general_questions', (SELECT COUNT(questions_id) FROM questions_table
                                  WHERE topics_id = ft.topics_id),
            'topic_settings', jsonb_build_object(
                'is_favourite', ft.topic_is_favourite,
                'is_recents', ft.topic_is_recent,
                'settings_updated_at', ft.topic_settings_updated_at
            ),
            'creator_details', get_user_fields(
                ft.users_creator_id,
                ARRAY['users_id', 'users_names', 'users_username', 'users_image']
            ),
            'age_control', (SELECT jsonb_agg(control) FROM build_control(ft.age_control, v_locale) AS control),
            'country_control', (SELECT jsonb_agg(control) FROM build_control(ft.country_control, v_locale) AS control),
            'language_control', (SELECT jsonb_agg(control) FROM build_control(ft.language_control, v_locale) AS control),
            'gender_control', (SELECT jsonb_agg(control) FROM build_control(ft.gender_control, v_locale) AS control)
        )
    FROM filtered_topics ft;
END;
$function$;

CREATE OR REPLACE FUNCTION public.fetch_categories(p_locale text, p_type text, p_limit_by integer, p_after_categories jsonb, p_reviewer_tab text DEFAULT NULL::text, p_search_key text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    sortID TEXT;
    p_user_id uuid;
    p_country text;
    p_gender  text;
    p_age     text;
    v_own_locale text;
    v_locale text;
BEGIN
    -- [gate] server-authoritative identity + demographics (never client-sent), same as the money RPCs
    -- (fetch_user_top_up_wallet / get_active_quiz). Prevents spoofing country/gender/age to bypass gating.
    SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age
    FROM public.gate_check(NULL, p_locale);
    sortID := (p_after_categories->>'sort_id')::TEXT;

    -- "My own content" tabs (creator/reviewer/private/favourite/recent) must key off the CALLER'S
    -- own language, never the client-sent p_locale (their current display language) — otherwise
    -- switching display language makes a creator's/reviewer's own library silently disappear (their
    -- content is stored under their registered/translation locale, not whatever p_locale happens to
    -- be). Verified translators use their translation_language_id (the locale they submit INTO);
    -- everyone else uses their registered language_id. General/public browsing still uses p_locale
    -- (a viewer picking which language to read content in is a different, legitimate concern).
    IF p_type IN ('creator', 'reviewer', 'private', 'favourite', 'recent') THEN
        SELECT LOWER(COALESCE(
            CASE WHEN ut.translation_language_verified THEN tlt.language_code END,
            lt.language_code
        )) INTO v_own_locale
        FROM users_table ut
        LEFT JOIN language_table lt ON lt.language_id = ut.language_id
        LEFT JOIN language_table tlt ON tlt.language_id = ut.translation_language_id
        WHERE ut.users_id = p_user_id;
        v_locale := COALESCE(v_own_locale, p_locale);
    ELSE
        v_locale := p_locale;
    END IF;

    RETURN QUERY
    WITH filtered_categories AS (
        SELECT
            tct.topic_category_id,
            tct.topic_category_created_at,
            tct.topic_category_updated_at,
            tct.topic_category_identity,
            tct.topic_category_image,
            tct.sort_created_id AS tct_sort_created_id,
            tct.sort_updated_id AS tct_sort_updated_id,
            tct.language_control,
            tct.country_control,
            tct.gender_control,
            tct.age_control,
            tst.topic_is_favourite,
            tst.topic_is_recent,
            tst.topic_settings_updated_at,
            tst.sort_created_id AS tst_sort_created_id,
            tst.sort_updated_id AS tst_sort_updated_id,
            tct.approval_status,
            (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)) AS users_creator_id,
            (SELECT translation::uuid FROM translate(tct.topic_category_reviewed_by, v_locale)) AS users_reviewer_id
        FROM topic_category_table tct
        LEFT JOIN topic_settings_table tst ON tct.topic_category_id = tst.topic_category_id AND tst.users_id = p_user_id
        WHERE
        ((SELECT translation FROM translate(tct.topic_category_identity, v_locale)) IS NOT NULL)
            AND (p_search_key IS NULL OR p_search_key = '' OR
                 (SELECT translation FROM translate(tct.topic_category_identity, v_locale)) ILIKE '%' || p_search_key || '%')
            AND
            (SELECT * FROM fetch_general_content_check(
                (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)),
                p_user_id,
                'category'::TEXT,
                (SELECT translation::uuid FROM translate(tct.topic_category_reviewed_by, v_locale)),
                (SELECT value FROM decontrol(tct.language_control, v_locale, v_locale)),
                (SELECT value FROM decontrol(tct.country_control, p_country, v_locale)),
                (SELECT value FROM decontrol(tct.gender_control, p_gender, v_locale)),
                (SELECT value FROM decontrol(tct.age_control, p_age, v_locale)),
                tct.topic_category_visible,
                (SELECT translation FROM translate(tct.approval_status, v_locale))
            )) = true

            AND (p_type <> 'reviewer' OR (p_type = 'reviewer'
                AND p_reviewer_tab IS NOT NULL
                AND get_approval_checker(
                    p_user_id,
                    p_reviewer_tab,
                    (SELECT translation FROM translate(tct.approval_status, v_locale)),
                    (SELECT translation::uuid FROM translate(tct.topic_category_reviewed_by, v_locale))
                ) = true))

            AND (p_type <> 'creator' OR (p_type = 'creator'
                AND (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)) <> p_user_id))

            AND (p_type <> 'private' OR (p_type = 'private'
                AND (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)) = p_user_id
                AND (sortID IS NULL OR tct.sort_created_id::text < sortID::text)
                AND tst.topic_is_favourite IS NOT TRUE
                AND (tct.topic_category_updated_at::timestamptz <= NOW() - INTERVAL '7 days'
                    OR tct.topic_category_updated_at::timestamptz IS NULL)
            ))

            AND (p_type <> 'favourite' OR (p_type = 'favourite'
                AND (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)) = p_user_id
                AND tst.topic_is_favourite::boolean = true
                AND (sortID IS NULL OR tst.sort_updated_id::text < sortID::text)
            ))

            AND (p_type <> 'recent' OR (p_type = 'recent'
                AND (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)) = p_user_id
                AND tct.topic_category_updated_at::timestamptz IS NOT NULL
                AND tct.topic_category_updated_at::timestamptz > NOW() - INTERVAL '7 days'
                AND (sortID IS NULL OR tct.sort_updated_id::text < sortID::text)
            ))

            AND (p_type NOT IN ('creator', 'reviewer') OR (p_type IN ('creator', 'reviewer')
                AND (sortID IS NULL OR tct.sort_updated_id::text < sortID::text)
            ))

        ORDER BY
            CASE WHEN p_type IN ('reviewer', 'creator', 'recent') THEN tct.sort_updated_id::text ELSE NULL END DESC,
            CASE WHEN p_type = 'private' THEN tct.sort_created_id::text ELSE NULL END DESC,
            CASE WHEN p_type = 'favourite' THEN tst.sort_updated_id::text ELSE NULL END DESC
        LIMIT p_limit_by
    )
    SELECT
        jsonb_build_object(
            'topic_category_id', fc.topic_category_id,
            'topic_category_image', fc.topic_category_image,
            'topic_category_created_at', fc.topic_category_created_at,
            'topic_category_updated_at', fc.topic_category_updated_at,
            'topic_category_identity', (SELECT translation FROM translate(fc.topic_category_identity, v_locale)),
            'sort_created_id', fc.tct_sort_created_id,
            'sort_updated_id', fc.tct_sort_updated_id,
            'reviewer_id', fc.users_reviewer_id,
            'approval', (SELECT translation FROM translate(fc.approval_status, v_locale)),
            'user_created_topic', (SELECT COUNT(ct.topics_id) FROM topics_table ct
                               WHERE ct.topic_category_id = fc.topic_category_id
                               AND (SELECT translation::uuid FROM translate(ct.topics_created_by, v_locale)) = p_user_id),
            'user_created_question', (SELECT COUNT(cq.questions_id) FROM questions_table cq
                                  JOIN topics_table cqt ON cqt.topics_id = cq.topics_id
                                  WHERE cqt.topic_category_id = fc.topic_category_id
                                  AND (SELECT translation::uuid FROM translate(cq.questions_created_by, v_locale)) = p_user_id),
            'topic_settings', jsonb_build_object(
                'is_favourite', fc.topic_is_favourite,
                'is_recents', fc.topic_is_recent,
                'settings_updated_at', fc.topic_settings_updated_at
            ),
            'creator_details', get_user_fields(
                fc.users_creator_id,
                ARRAY['users_id', 'users_names', 'users_username', 'users_image']
            ),
            'age_control', (SELECT jsonb_agg(control) FROM build_control(fc.age_control, v_locale) AS control),
            'country_control', (SELECT jsonb_agg(control) FROM build_control(fc.country_control, v_locale) AS control),
            'language_control', (SELECT jsonb_agg(control) FROM build_control(fc.language_control, v_locale) AS control),
            'gender_control', (SELECT jsonb_agg(control) FROM build_control(fc.gender_control, v_locale) AS control)
        )
    FROM filtered_categories fc;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_topic_by_id(p_locale text, p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id    uuid;
    v_country    text;
    v_gender     text;
    v_age        text;
    v_own_locale text;
    v_locale     text;
    result       jsonb;
BEGIN
    IF p_topic_id IS NULL THEN
        RETURN NULL;
    END IF;

    -- [gate] server-authoritative identity + demographics (never client-sent).
    SELECT users_id, country, gender, age INTO v_user_id, v_country, v_gender, v_age
    FROM public.gate_check(NULL, p_locale);

    SELECT LOWER(COALESCE(
        CASE WHEN ut.translation_language_verified THEN tlt.language_code END,
        lt.language_code
    )) INTO v_own_locale
    FROM users_table ut
    LEFT JOIN language_table lt ON lt.language_id = ut.language_id
    LEFT JOIN language_table tlt ON tlt.language_id = ut.translation_language_id
    WHERE ut.users_id = v_user_id;
    v_locale := COALESCE(v_own_locale, p_locale);

    SELECT jsonb_build_object(
        'topics_id', tt.topics_id,
        'topics_image', tt.topics_image,
        'topics_created_at', tt.topics_created_at,
        'topics_updated_at', tt.topics_updated_at,
        'sort_created_id', tt.sort_created_id,
        'sort_updated_id', tt.sort_updated_id,
        'topics_identity', (SELECT translation FROM translate(tt.topics_identity, v_locale)),
        'approval', (SELECT translation FROM translate(tt.approval_status, v_locale)),
        'reviewer_id', who.reviewer_id,
        'topic_category_id', tt.topic_category_id,
        -- Counts of what the CALLER created in it. The creator lives in the *_created_by map
        -- ({locale: users_id}), read in the same language as the record itself. Questions are
        -- counted through their topic, whose category is authoritative.
        'user_created_question', (SELECT COUNT(cq.questions_id) FROM questions_table cq
                                  WHERE cq.topics_id = tt.topics_id
                                  AND (SELECT translation::uuid FROM translate(cq.questions_created_by, v_locale)) = v_user_id),
        'general_questions', (SELECT COUNT(questions_id) FROM questions_table
                              WHERE topics_id = tt.topics_id),
        'topic_settings', jsonb_build_object(
            'is_favourite', tst.topic_is_favourite,
            'is_recents', tst.topic_is_recent,
            'settings_updated_at', tst.topic_settings_updated_at
        ),
        'creator_details', get_user_fields(
            who.creator_id,
            ARRAY['users_id', 'users_names', 'users_username', 'users_image']
        ),
        'age_control', (SELECT jsonb_agg(control) FROM build_control(tt.age_control, v_locale) AS control),
        'country_control', (SELECT jsonb_agg(control) FROM build_control(tt.country_control, v_locale) AS control),
        'language_control', (SELECT jsonb_agg(control) FROM build_control(tt.language_control, v_locale) AS control),
        'gender_control', (SELECT jsonb_agg(control) FROM build_control(tt.gender_control, v_locale) AS control)
    )
    INTO result
    FROM topics_table tt
    LEFT JOIN topic_settings_table tst ON tt.topics_id = tst.topics_id AND tst.users_id = v_user_id
    CROSS JOIN LATERAL (
        SELECT
            (SELECT translation::uuid FROM translate(tt.topics_created_by, v_locale)) AS creator_id,
            (SELECT translation::uuid FROM translate(tt.topics_reviewed_by, v_locale)) AS reviewer_id
    ) who
    WHERE tt.topics_id = p_topic_id
      -- the same visibility check, with the same arguments, as fetch_topics
      AND (SELECT * FROM fetch_general_content_check(
            who.creator_id,
            v_user_id,
            (SELECT translation FROM translate(tt.topics_identity, v_locale)),
            who.reviewer_id,
            (SELECT value FROM decontrol(tt.language_control, v_locale)),
            (SELECT value FROM decontrol(tt.country_control, v_country)),
            (SELECT value FROM decontrol(tt.gender_control, v_gender)),
            (SELECT value FROM decontrol(tt.age_control, v_age)),
            tt.topics_visible,
            (SELECT translation FROM translate(tt.approval_status, v_locale))
          )) = true
    ORDER BY tst.topic_settings_updated_at DESC NULLS LAST
    LIMIT 1;

    RETURN result;
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_category_by_id(p_locale text, p_category_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    v_user_id    uuid;
    v_country    text;
    v_gender     text;
    v_age        text;
    v_own_locale text;
    v_locale     text;
    result       jsonb;
BEGIN
    IF p_category_id IS NULL THEN
        RETURN NULL;
    END IF;

    -- [gate] server-authoritative identity + demographics (never client-sent).
    SELECT users_id, country, gender, age INTO v_user_id, v_country, v_gender, v_age
    FROM public.gate_check(NULL, p_locale);

    SELECT LOWER(COALESCE(
        CASE WHEN ut.translation_language_verified THEN tlt.language_code END,
        lt.language_code
    )) INTO v_own_locale
    FROM users_table ut
    LEFT JOIN language_table lt ON lt.language_id = ut.language_id
    LEFT JOIN language_table tlt ON tlt.language_id = ut.translation_language_id
    WHERE ut.users_id = v_user_id;
    v_locale := COALESCE(v_own_locale, p_locale);

    SELECT jsonb_build_object(
        'topic_category_id', tct.topic_category_id,
        'topic_category_image', tct.topic_category_image,
        'topic_category_created_at', tct.topic_category_created_at,
        'topic_category_updated_at', tct.topic_category_updated_at,
        'topic_category_identity', (SELECT translation FROM translate(tct.topic_category_identity, v_locale)),
        'sort_created_id', tct.sort_created_id,
        'sort_updated_id', tct.sort_updated_id,
        'reviewer_id', who.reviewer_id,
        'approval', (SELECT translation FROM translate(tct.approval_status, v_locale)),
        -- Counts of what the CALLER created in it. The creator lives in the *_created_by map
        -- ({locale: users_id}), read in the same language as the record itself. Questions are
        -- counted through their topic, whose category is authoritative.
        'user_created_topic', (SELECT COUNT(ct.topics_id) FROM topics_table ct
                               WHERE ct.topic_category_id = tct.topic_category_id
                               AND (SELECT translation::uuid FROM translate(ct.topics_created_by, v_locale)) = v_user_id),
        'user_created_question', (SELECT COUNT(cq.questions_id) FROM questions_table cq
                                  JOIN topics_table cqt ON cqt.topics_id = cq.topics_id
                                  WHERE cqt.topic_category_id = tct.topic_category_id
                                  AND (SELECT translation::uuid FROM translate(cq.questions_created_by, v_locale)) = v_user_id),
        'topic_settings', jsonb_build_object(
            'is_favourite', tst.topic_is_favourite,
            'is_recents', tst.topic_is_recent,
            'settings_updated_at', tst.topic_settings_updated_at
        ),
        'creator_details', get_user_fields(
            who.creator_id,
            ARRAY['users_id', 'users_names', 'users_username', 'users_image']
        ),
        'age_control', (SELECT jsonb_agg(control) FROM build_control(tct.age_control, v_locale) AS control),
        'country_control', (SELECT jsonb_agg(control) FROM build_control(tct.country_control, v_locale) AS control),
        'language_control', (SELECT jsonb_agg(control) FROM build_control(tct.language_control, v_locale) AS control),
        'gender_control', (SELECT jsonb_agg(control) FROM build_control(tct.gender_control, v_locale) AS control)
    )
    INTO result
    FROM topic_category_table tct
    LEFT JOIN topic_settings_table tst ON tct.topic_category_id = tst.topic_category_id AND tst.users_id = v_user_id
    CROSS JOIN LATERAL (
        SELECT
            (SELECT translation::uuid FROM translate(tct.topic_category_created_by, v_locale)) AS creator_id,
            (SELECT translation::uuid FROM translate(tct.topic_category_reviewed_by, v_locale)) AS reviewer_id
    ) who
    WHERE tct.topic_category_id = p_category_id
      AND (SELECT translation FROM translate(tct.topic_category_identity, v_locale)) IS NOT NULL
      -- the same visibility check, with the same arguments, as fetch_categories
      AND (SELECT * FROM fetch_general_content_check(
            who.creator_id,
            v_user_id,
            'category'::TEXT,
            who.reviewer_id,
            (SELECT value FROM decontrol(tct.language_control, v_locale, v_locale)),
            (SELECT value FROM decontrol(tct.country_control, v_country, v_locale)),
            (SELECT value FROM decontrol(tct.gender_control, v_gender, v_locale)),
            (SELECT value FROM decontrol(tct.age_control, v_age, v_locale)),
            tct.topic_category_visible,
            (SELECT translation FROM translate(tct.approval_status, v_locale))
          )) = true
    ORDER BY tst.topic_settings_updated_at DESC NULLS LAST
    LIMIT 1;

    RETURN result;
END;
$function$;

UPDATE topics_table SET approval_status = (SELECT jsonb_object_agg(k, CASE WHEN v = 'Aprroval.open' THEN 'Approval.open' ELSE v END) FROM jsonb_each_text(approval_status) x(k, v))
 WHERE EXISTS (SELECT 1 FROM jsonb_each_text(approval_status) x(k, v) WHERE v = 'Aprroval.open');
REVOKE EXECUTE ON FUNCTION public.submit_topic_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, uuid, boolean, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.submit_topic_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, uuid, boolean, text, uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.submit_category_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, boolean, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.submit_category_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, boolean, text, uuid) TO service_role;
REVOKE EXECUTE ON FUNCTION public.submit_question_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, uuid, uuid, uuid, boolean, text, jsonb[], uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.submit_question_content(text, jsonb[], jsonb[], jsonb[], jsonb[], uuid, uuid, uuid, uuid, boolean, text, jsonb[], uuid) TO service_role;
COMMIT;
