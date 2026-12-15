-- schema:   public
-- function: get_topic_by_id(p_locale text, p_topic_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- added by academix-web/remediation/2026-12-15-route-by-id (applied 2026-12-15)
-- creator counts read from the *_created_by map: academix-web/remediation/2026-12-15-creator-counts (applied 2026-12-15)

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
    LEFT JOIN topic_settings_table tst ON tt.topics_id = tst.topics_id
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

REVOKE ALL ON FUNCTION public.get_topic_by_id(text, uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_topic_by_id(text, uuid) TO authenticated, service_role;
