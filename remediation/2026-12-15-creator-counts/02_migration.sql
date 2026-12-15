-- =====================================================================================
-- Creator counts: read the creator from the *_created_by map (ACADEMIX_PLAN Part IV §6.1).
--
-- fetch_categories returns user_created_topic and user_created_question; fetch_topics returns
-- user_created_question. Both apps show them on the creator library's cards ("4 quizzes, 9
-- questions"). They compared `users_creator_id = <caller>`, but topics_table and questions_table
-- have no users_creator_id column: the creator is the *_created_by map, {locale: users_id}. So
-- Postgres bound the name to the list's own CTE column, the RECORD's creator, and every count read
-- "everything in it if you own it, else 0". On live (15 Dec 2026): 11 topics in 10 categories, and
-- 13 questions, were made by someone other than the category's owner; the owner saw them counted
-- as theirs and their makers saw 0.
--
-- Now: what the caller created in it, the creator read from the map in the record's language
-- (translate(<map>, v_locale), exactly how these functions read the record's own creator).
-- Questions are counted through their topic, whose category is authoritative (6 questions from
-- April 2025 carry a topic_category_id that disagrees with their topic's).
--
-- The by-id functions change the same way, so they keep returning the list's identical row, and
-- they get the lists' search_path. Nothing else in any function changes.
-- One transaction. Rollback: 03_rollback.sql restores all four exactly (original/).
-- =====================================================================================

BEGIN;

-- The four functions must be exactly the reviewed versions (original/).
DO $chk$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public.fetch_categories(text,text,integer,jsonb,text,text)', '999c06512fe60947361d95e77ce9bfbb'),
    ('public.fetch_topics(text,integer,jsonb,text,uuid,text)', 'a33242d9341d6152f21172bc4e6731db'),
    ('public.get_category_by_id(text,uuid)', '817c74050ab88eabe7002acdbd3b1ca0'),
    ('public.get_topic_by_id(text,uuid)', '0c9b9893f785cc3f881d3a385162fc09')
  ) v(f, md5) LOOP
    IF to_regprocedure(r.f) IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure(r.f)) <> r.md5 THEN
      RAISE EXCEPTION 'creator-counts pre-check: % is not the expected version (md5 %)', r.f, r.md5;
    END IF;
  END LOOP;
END
$chk$;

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
        LEFT JOIN topic_settings_table tst ON tct.topic_category_id = tst.topic_category_id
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
                AND tst.topic_is_favourite::boolean <> true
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
        LEFT JOIN topic_settings_table tst ON tt.topics_id = tst.topics_id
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
                AND tst.topic_is_favourite::boolean <> true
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

DO $chk$
DECLARE r record;
BEGIN
  FOR r IN SELECT * FROM (VALUES
    ('public.fetch_categories(text,text,integer,jsonb,text,text)', '7595e3bd1761717525bf1311f03cec90'),
    ('public.fetch_topics(text,integer,jsonb,text,uuid,text)', 'f6cf964002ea23430866220d9d9e60dd'),
    ('public.get_category_by_id(text,uuid)', '5268c9a00807d2c438fc9c782fbae6f2'),
    ('public.get_topic_by_id(text,uuid)', '7f625f7d2e6d0d42e613852ebdd0f9ed')
  ) v(f, md5) LOOP
    IF to_regprocedure(r.f) IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid = to_regprocedure(r.f)) <> r.md5 THEN
      RAISE EXCEPTION 'creator-counts post-check: % is not the expected version (md5 %)', r.f, r.md5;
    END IF;
  END LOOP;
END
$chk$;

DO $acl$
BEGIN
  -- CREATE OR REPLACE keeps grants; check the ones the clients rely on.
  IF NOT has_function_privilege('authenticated', 'public.fetch_categories(text,text,integer,jsonb,text,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.fetch_topics(text,integer,jsonb,text,uuid,text)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.get_category_by_id(text,uuid)', 'EXECUTE')
     OR NOT has_function_privilege('authenticated', 'public.get_topic_by_id(text,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.get_category_by_id(text,uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.get_topic_by_id(text,uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'creator-counts: grants changed';
  END IF;
  IF (SELECT count(*) FROM pg_proc WHERE oid IN ('public.fetch_categories(text,text,integer,jsonb,text,text)'::regprocedure,
        'public.fetch_topics(text,integer,jsonb,text,uuid,text)'::regprocedure,
        'public.get_category_by_id(text,uuid)'::regprocedure, 'public.get_topic_by_id(text,uuid)'::regprocedure)
        AND proconfig = ARRAY['search_path=public, extensions, personal']) <> 4 THEN
    RAISE EXCEPTION 'creator-counts: search_path is not set on all four';
  END IF;
END
$acl$;

COMMIT;
