-- _search_01: topics, questions and the free practice topics can be searched by name, and the practice topics come in pages.
-- Every new argument has a default, so what is live today keeps working unchanged.
BEGIN;
-- Whoever may call each of them today may call it afterwards: the grants are read before the drop and given back after.
CREATE TEMP TABLE _search_acl ON COMMIT DROP AS
SELECT p.proname, coalesce(r.rolname, 'PUBLIC') AS grantee
FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a LEFT JOIN pg_roles r ON r.oid = a.grantee
WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('fetch_topics', 'fetch_questions', 'practice_public_topics') AND a.privilege_type = 'EXECUTE';
DROP FUNCTION public.fetch_topics(text, integer, jsonb, text, uuid, text);
DROP FUNCTION public.fetch_questions(text, integer, jsonb, text, uuid, text);
DROP FUNCTION public.practice_public_topics(text);

CREATE OR REPLACE FUNCTION public.fetch_topics(p_locale text, p_limit_by integer, p_after_topics jsonb, p_type text, p_category_id uuid DEFAULT NULL::uuid, p_reviewer_tab text DEFAULT NULL::text, p_search_key text DEFAULT NULL::text)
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

            -- [_search_01] by name; the words are matched as typed, so % and _ mean themselves.
            AND (NULLIF(btrim(p_search_key), '') IS NULL
                OR strpos(lower((SELECT translation FROM translate(tt.topics_identity, v_locale))), lower(btrim(p_search_key))) > 0)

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
$function$;

CREATE OR REPLACE FUNCTION public.practice_public_topics(p_locale text, p_search_key text DEFAULT NULL::text, p_skip integer DEFAULT 0, p_limit_by integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
  -- [_search_01] pages of at most 50, most questions first; one more is read to know whether there are more.
  WITH named AS (
    SELECT t.topics_id FROM topics_table t
    WHERE t.topics_visible
      AND (NULLIF(btrim(p_search_key), '') IS NULL
        OR strpos(lower((SELECT translation FROM translate(t.topics_identity, p_locale))), lower(btrim(p_search_key))) > 0)
  ), counted AS (
    SELECT n.topics_id, count(*) AS n
    FROM named n
    CROSS JOIN LATERAL _practice_eligible(NULL, n.topics_id, p_locale) e
    JOIN questions_table qt ON qt.questions_id = e
    JOIN question_type_table qtt ON qtt.question_type_id = qt.question_type_id
    WHERE qtt.question_type_local_identity IN ('QuestionType.one_choice', 'QuestionType.true_false', 'QuestionType.multiple_choice', 'QuestionType.reverse')
    GROUP BY n.topics_id
    HAVING count(*) >= 3
  ), page AS (
    SELECT c.topics_id, c.n, row_number() OVER (ORDER BY c.n DESC, c.topics_id) AS at
    FROM counted c
    ORDER BY c.n DESC, c.topics_id
    OFFSET greatest(coalesce(p_skip, 0), 0)
    LIMIT least(greatest(coalesce(p_limit_by, 30), 1), 50) + 1
  ), numbered AS (
    SELECT p.*, row_number() OVER (ORDER BY p.at) AS k FROM page p
  )
  SELECT jsonb_build_object('status', 'Practice.topics',
    'topics', COALESCE(jsonb_agg(_practice_topic_json(x.topics_id, p_locale) || jsonb_build_object('questions', x.n) ORDER BY x.at)
                FILTER (WHERE x.k <= least(greatest(coalesce(p_limit_by, 30), 1), 50)), '[]'::jsonb),
    'more', count(*) > least(greatest(coalesce(p_limit_by, 30), 1), 50))
  FROM numbered x
$function$;

DO $$
DECLARE f record; g record;
BEGIN
  FOR f IN SELECT p.oid::regprocedure AS sig, p.proname FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('fetch_topics', 'fetch_questions', 'practice_public_topics') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f.sig);
    FOR g IN SELECT DISTINCT grantee FROM _search_acl WHERE proname = f.proname LOOP
      EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO %s', f.sig, CASE WHEN g.grantee = 'PUBLIC' THEN 'PUBLIC' ELSE quote_ident(g.grantee) END);
    END LOOP;
  END LOOP;
END $$;
NOTIFY pgrst, 'reload schema';
COMMIT;
