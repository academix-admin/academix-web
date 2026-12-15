-- =====================================================================================
-- Route by id: three read-one-record functions (ACADEMIX_PLAN Part IV §6.1).
--
-- The Flutter app's routes now carry an id, not the record (RouteObjects / RouteRecord). When the
-- handed-over record is missing (deep link, notification tap, app restored after being killed),
-- the screen reads it from the database by id. These are the reads for the three routes that had
-- none:
--   get_category_by_id(p_locale, p_category_id)  -> one fetch_categories row, or NULL
--   get_topic_by_id(p_locale, p_topic_id)         -> one fetch_topics row, or NULL
--   get_quiz_topic_by_id(p_locale, p_topic_id)    -> one fetch_available_quizzes row, or NULL
--
-- The rule: an id can never open something its list would hide. Each function applies the same
-- visibility check as its list, with the same locale handling, and returns the same row shape, so
-- the clients parse it with the parser they already use for the list. Only the list-partitioning
-- filters (which tab, which page) are left out, because they decide where a record is listed, not
-- whether the caller may see it.
--
-- Identity always comes from the JWT through gate_check. No user id is taken from the client.
-- Additive only: three new functions; nothing existing is replaced. One transaction.
-- =====================================================================================

BEGIN;

-- ---- Pre-assertions --------------------------------------------------------------------------
DO $pre$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
             WHERE n.nspname = 'public'
               AND p.proname IN ('get_category_by_id', 'get_topic_by_id', 'get_quiz_topic_by_id')) THEN
    RAISE EXCEPTION 'route-by-id: a function of that name already exists (already applied?)';
  END IF;
  IF to_regprocedure('public.gate_check(text,text,uuid,text,inet)') IS NULL
     OR to_regprocedure('public.translate(jsonb,text,text[])') IS NULL
     OR to_regprocedure('public.decontrol(jsonb,text,text,text[],boolean)') IS NULL
     OR to_regprocedure('public.build_control(jsonb,text,text[],boolean)') IS NULL
     OR to_regprocedure('public.get_user_fields(uuid,text[],text,text[],text[])') IS NULL
     OR to_regprocedure('public.fetch_general_content_check(uuid,uuid,text,uuid,boolean,boolean,boolean,boolean,boolean,text)') IS NULL
     OR to_regprocedure('public.get_quiz_content_check(uuid,uuid,text,boolean,boolean,boolean,boolean,boolean,text)') IS NULL
     OR to_regprocedure('public.get_quiz_available(uuid,uuid,text,text,text,text)') IS NULL
     OR to_regprocedure('public.get_pool_details(uuid,uuid,text,text,text,text)') IS NULL THEN
    RAISE EXCEPTION 'route-by-id: a helper these functions call is missing or has another signature';
  END IF;
END
$pre$;

-- ---- get_category_by_id -----------------------------------------------------------------------
-- The creator and reviewer libraries' category, as fetch_categories returns it. Those tabs read
-- in the caller's own language (their verified translation language, else their registered one),
-- never the display language, so this does too.
CREATE FUNCTION public.get_category_by_id(p_locale text, p_category_id uuid)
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

-- ---- get_topic_by_id --------------------------------------------------------------------------
-- The creator and reviewer libraries' topic, as fetch_topics returns it (own-language reads, as
-- above).
CREATE FUNCTION public.get_topic_by_id(p_locale text, p_topic_id uuid)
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
        -- The lists' counts: neither topics_table nor questions_table has users_creator_id, so in
        -- fetch_categories/fetch_topics that name binds to the record's creator (the CTE column).
        -- The counts are therefore everything in it when the caller owns it, else 0. Written out
        -- here so the row is identical; see README "Found while writing this".
        'user_created_question', (SELECT COUNT(questions_id) FROM questions_table
                                  WHERE topics_id = tt.topics_id
                                  AND who.creator_id = v_user_id),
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

-- ---- get_quiz_topic_by_id ---------------------------------------------------------------------
-- A quiz as the student explore list returns it (fetch_available_quizzes / get_active_quiz row).
-- Visible when either:
--   - the caller is a member of one of its live pools (their active quiz; get_active_quiz shows
--     that without the content checks, and get_quiz_available is false for it), or
--   - the explore list would show it: get_quiz_content_check and get_quiz_available, with the
--     same arguments as fetch_available_quizzes.
-- pools_details comes from get_pool_details, exactly as in both lists.
CREATE FUNCTION public.get_quiz_topic_by_id(p_locale text, p_topic_id uuid)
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

-- ---- Grants: signed-in callers only, like the lists ----------------------------------------
REVOKE ALL ON FUNCTION public.get_category_by_id(text, uuid)   FROM public, anon;
REVOKE ALL ON FUNCTION public.get_topic_by_id(text, uuid)      FROM public, anon;
REVOKE ALL ON FUNCTION public.get_quiz_topic_by_id(text, uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_category_by_id(text, uuid)   TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_topic_by_id(text, uuid)      TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_quiz_topic_by_id(text, uuid) TO authenticated, service_role;

-- ---- Post-assertions ---------------------------------------------------------------------------
DO $post$
DECLARE
  f text;
BEGIN
  FOREACH f IN ARRAY ARRAY['public.get_category_by_id(text,uuid)', 'public.get_topic_by_id(text,uuid)',
                           'public.get_quiz_topic_by_id(text,uuid)'] LOOP
    IF to_regprocedure(f) IS NULL THEN
      RAISE EXCEPTION 'route-by-id: % was not created', f;
    END IF;
    IF has_function_privilege('anon', f, 'EXECUTE') THEN
      RAISE EXCEPTION 'route-by-id: anon can execute %', f;
    END IF;
    IF NOT has_function_privilege('authenticated', f, 'EXECUTE') THEN
      RAISE EXCEPTION 'route-by-id: authenticated cannot execute %', f;
    END IF;
    IF (SELECT prosecdef FROM pg_proc WHERE oid = to_regprocedure(f)) THEN
      RAISE EXCEPTION 'route-by-id: % must be SECURITY INVOKER, like the lists', f;
    END IF;
  END LOOP;
END
$post$;

COMMIT;
