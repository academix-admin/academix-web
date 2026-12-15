-- schema:   public
-- function: get_quiz_topic_by_id(p_locale text, p_topic_id uuid)
-- generated from Supabase project iewqfmkngcgayxbbnpiz (read-only mirror)
-- added by academix-web/remediation/2026-12-15-route-by-id (applied 2026-12-15)

CREATE OR REPLACE FUNCTION public.get_quiz_topic_by_id(p_locale text, p_topic_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
AS $function$
DECLARE
    v_user_id uuid;
    v_country text;
    v_gender  text;
    v_age     text;
    result    jsonb;
BEGIN
    IF p_topic_id IS NULL THEN
        RETURN NULL;
    END IF;

    -- [gate] server-authoritative identity + demographics (never client-sent).
    SELECT users_id, country, gender, age INTO v_user_id, v_country, v_gender, v_age
    FROM public.gate_check(NULL, p_locale);
    IF v_user_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT jsonb_build_object(
        'topics_id',             tt.topics_id,
        'topics_created_at',     tt.topics_created_at,
        'topics_updated_at',     tt.topics_updated_at,
        'sort_created_id',       tt.sort_created_id,
        'sort_updated_id',       tt.sort_updated_id,
        'topics_identity',       t_identity.translation,
        'topics_image',          tt.topics_image,
        'pools_details',         get_pool_details(v_user_id, tt.topics_id, p_locale, v_country, v_gender, v_age),
        'creator_details',       get_user_fields(cr.creator_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
        'creator_is_followed',   EXISTS (SELECT 1 FROM users_followers_table
                                         WHERE users_id = v_user_id AND users_creator_id = cr.creator_id),
        'topic_is_personalised', EXISTS (SELECT 1 FROM personalized_table
                                         WHERE users_id = v_user_id AND topics_id = tt.topics_id)
    )
    INTO result
    FROM topics_table tt
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS creator_id FROM translate(tt.topics_created_by, p_locale)
    ) cr
    CROSS JOIN LATERAL translate(tt.topics_identity, p_locale) AS t_identity
    WHERE tt.topics_id = p_topic_id
      AND (
        EXISTS (
            SELECT 1
            FROM pools_table pt
            JOIN pools_members_table pm ON pm.pools_id = pt.pools_id
            WHERE pt.topics_id    = tt.topics_id
              AND pm.users_id     = v_user_id
              AND pt.pools_locale = p_locale
              AND pt.pools_status IN ('Pools.active', 'Pools.open', 'Pools.sealed')
        )
        OR (
            (SELECT * FROM get_quiz_content_check(
                cr.creator_id,
                v_user_id,
                t_identity.translation,
                (SELECT value FROM decontrol(tt.language_control, p_locale,  p_locale)),
                (SELECT value FROM decontrol(tt.country_control,  v_country, p_locale)),
                (SELECT value FROM decontrol(tt.gender_control,   v_gender,  p_locale)),
                (SELECT value FROM decontrol(tt.age_control,      v_age,     p_locale)),
                tt.topics_visible,
                (SELECT translation FROM translate(tt.approval_status, p_locale))
            )) = true
            AND (SELECT * FROM get_quiz_available(
                v_user_id, tt.topics_id, p_locale, v_country, v_gender, v_age
            )) = true
        )
      )
    LIMIT 1;

    RETURN result;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_quiz_topic_by_id(text, uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_quiz_topic_by_id(text, uuid) TO authenticated, service_role;
