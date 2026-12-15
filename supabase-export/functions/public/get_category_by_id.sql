-- schema:   public
-- function: get_category_by_id(p_locale text, p_category_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- added by academix-web/remediation/2026-12-15-route-by-id (applied 2026-12-15)

CREATE OR REPLACE FUNCTION public.get_category_by_id(p_locale text, p_category_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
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
        -- The lists' counts: neither topics_table nor questions_table has users_creator_id, so in
        -- fetch_categories/fetch_topics that name binds to the record's creator (the CTE column).
        -- The counts are therefore everything in it when the caller owns it, else 0. Written out
        -- here so the row is identical; see README "Found while writing this".
        'user_created_topic', (SELECT COUNT(topics_id) FROM topics_table
                               WHERE topic_category_id = tct.topic_category_id
                               AND who.creator_id = v_user_id),
        'user_created_question', (SELECT COUNT(questions_id) FROM questions_table
                                  WHERE topic_category_id = tct.topic_category_id
                                  AND who.creator_id = v_user_id),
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
    LEFT JOIN topic_settings_table tst ON tct.topic_category_id = tst.topic_category_id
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

REVOKE ALL ON FUNCTION public.get_category_by_id(text, uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_category_by_id(text, uuid) TO authenticated, service_role;
