-- schema:   public
-- function: fetch_questions(p_locale text, p_limit_by integer, p_after_questions jsonb, p_type text, p_topic_id uuid, p_reviewer_tab text, p_search_key text)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)

CREATE OR REPLACE FUNCTION public.fetch_questions(p_locale text, p_limit_by integer, p_after_questions jsonb, p_type text, p_topic_id uuid DEFAULT NULL::uuid, p_reviewer_tab text DEFAULT NULL::text, p_search_key text DEFAULT NULL::text)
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
    sortID := (p_after_questions->>'sort_id')::TEXT;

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
    WITH filtered_questions AS (
        SELECT
            qt.questions_id,
            qt.questions_image,
            qt.questions_created_at,
            qt.questions_updated_at,
            qt.sort_created_id,
            qt.sort_updated_id,
            qt.questions_identity,
            qt.topics_id,
            qt.question_time_id,
            qt.question_type_id,
            qt.age_control,
            qt.country_control,
            qt.language_control,
            qt.gender_control,
            qt.approval_status,
            (SELECT translation::uuid FROM translate(qt.questions_created_by, v_locale)) AS users_creator_id,
            (SELECT translation::uuid FROM translate(qt.questions_reviewed_by, v_locale)) AS users_reviewer_id
        FROM questions_table qt
        WHERE
            (SELECT * FROM fetch_general_content_check(
                (SELECT translation::uuid FROM translate(qt.questions_created_by, v_locale)),
                p_user_id,
                (SELECT translation FROM translate(qt.questions_identity, v_locale)),
                (SELECT translation::uuid FROM translate(qt.questions_reviewed_by, v_locale)), -- ✅ Fixed: was qt.users_reviewer_id
                (SELECT value FROM decontrol(qt.language_control, v_locale)),
                (SELECT value FROM decontrol(qt.country_control, p_country)),
                (SELECT value FROM decontrol(qt.gender_control, p_gender)),
                (SELECT value FROM decontrol(qt.age_control, p_age)),
                qt.questions_visible,
                (SELECT translation FROM translate(qt.approval_status, v_locale))
            )) = true

            AND (p_topic_id = qt.topics_id::uuid OR p_type = 'reviewer')

            -- [_search_01] by the question's own words, as typed.
            AND (NULLIF(btrim(p_search_key), '') IS NULL
                OR strpos(lower((SELECT translation FROM translate(qt.questions_identity, v_locale))), lower(btrim(p_search_key))) > 0)

            AND (p_type <> 'reviewer' OR (p_type = 'reviewer'
                AND p_reviewer_tab IS NOT NULL
                AND get_approval_checker(
                    p_user_id,
                    p_reviewer_tab,
                    (SELECT translation FROM translate(qt.approval_status, v_locale)),
                    (SELECT translation::uuid FROM translate(qt.questions_reviewed_by, v_locale))
                ) = true))

            AND (p_type <> 'creator' OR (p_type = 'creator'
                AND (SELECT translation::uuid FROM translate(qt.questions_created_by, v_locale)) <> p_user_id))

            AND (p_type <> 'private' OR (p_type = 'private'
                AND (SELECT translation::uuid FROM translate(qt.questions_created_by, v_locale)) = p_user_id
                AND (sortID IS NULL OR qt.sort_created_id::text < sortID::text)
            ))

            AND (p_type NOT IN ('creator', 'reviewer') OR (p_type IN ('creator', 'reviewer')
                AND (sortID IS NULL OR qt.sort_updated_id::text < sortID::text)
            ))

        ORDER BY
            CASE WHEN p_type IN ('reviewer', 'creator') THEN qt.sort_updated_id::text ELSE NULL END DESC,
            CASE WHEN p_type = 'private' THEN qt.sort_created_id::text ELSE NULL END DESC
        LIMIT p_limit_by
    )
    SELECT
        jsonb_build_object(
            'questions_id', fq.questions_id,
            'questions_image', fq.questions_image,
            'questions_created_at', fq.questions_created_at,
            'questions_updated_at', fq.questions_updated_at,
            'sort_created_id', fq.sort_created_id,
            'sort_updated_id', fq.sort_updated_id,
            'questions_text', (SELECT * FROM reformat_text((SELECT translation FROM translate(fq.questions_identity, v_locale)))),
            'approval', (SELECT translation FROM translate(fq.approval_status, v_locale)),
            'reviewer_id', fq.users_reviewer_id,
            'topics_id', fq.topics_id,
            'option_simple_data', (SELECT COUNT(options) FROM get_all_question_options(p_user_id, fq.questions_id, v_locale) AS options),
            'time_data', jsonb_build_object(
                'question_time_id', qtit.question_time_id,
                'question_time_value', qtit.question_time_value
            ),
            'type_data', jsonb_build_object(
                'question_type_id', qtt.question_type_id,
                'question_type_identity', (SELECT translation FROM translate(qtt.question_type_identity, v_locale))
            ),
            'creator_details', get_user_fields(
                fq.users_creator_id, -- ✅ Fixed: was fq.users_id
                ARRAY['users_id', 'users_names', 'users_username', 'users_image']
            ),
            'age_control', (SELECT jsonb_agg(control) FROM build_control(fq.age_control, v_locale) AS control),
            'country_control', (SELECT jsonb_agg(control) FROM build_control(fq.country_control, v_locale) AS control),
            'language_control', (SELECT jsonb_agg(control) FROM build_control(fq.language_control, v_locale) AS control),
            'gender_control', (SELECT jsonb_agg(control) FROM build_control(fq.gender_control, v_locale) AS control)
        )
    FROM filtered_questions fq
    LEFT JOIN question_type_table qtt ON fq.question_type_id = qtt.question_type_id
    LEFT JOIN question_time_table qtit ON fq.question_time_id = qtit.question_time_id;
END;
$function$

