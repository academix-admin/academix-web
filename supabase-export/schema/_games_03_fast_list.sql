-- _games_03_fast_list: the Games list took 11 to 15 seconds. For every topic it read every paid question (about nine small functions each)
-- to learn that there are at least a few this person may play. It now stops at the number a game needs. Search finds a topic as the
-- feed and practice do (_find_subjects, _search_02): nearly spelled, or in everyday words. Nothing about who may play what changes.
BEGIN;
-- The same people may call the new ones as could call the old.
CREATE TEMP TABLE _grants ON COMMIT DROP AS SELECT p.proname, a.grantee FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
 WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('get_accepted_questions', 'count_accepted_questions') AND a.privilege_type = 'EXECUTE';
DROP FUNCTION public.count_accepted_questions(uuid, uuid, text, text, text, text, text, boolean, text);
DROP FUNCTION public.get_accepted_questions(uuid, uuid, text, text, text, text, text, boolean, text);
CREATE OR REPLACE FUNCTION public.get_accepted_questions(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_age text, p_gender text, p_status text DEFAULT 'Approval.approved'::text, p_visible boolean DEFAULT true, p_tracker_status text DEFAULT 'Question.completed'::text, p_most integer DEFAULT NULL::integer)
 RETURNS SETOF questions_table
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
BEGIN
    IF NOT (coalesce(auth.jwt()->>'role','')='service_role' OR session_user IN ('service_role','postgres')) THEN
        p_user_id := auth.uid();
    END IF;
    IF p_user_id IS NULL THEN
        RAISE EXCEPTION 'not_authorized: unauthenticated' USING errcode='42501';
    END IF;
    RETURN QUERY
    SELECT qt.*
    FROM questions_table qt
 
    -- Materialize all translate()/decontrol() calls once per row
    -- using LATERAL. Each fires exactly once regardless of how many
    -- conditions reference the result.
    CROSS JOIN LATERAL (
        SELECT translation AS identity_translation
        FROM translate(qt.questions_identity, p_locale)
    ) tr_identity
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS creator_id
        FROM translate(qt.questions_created_by, p_locale)
    ) tr_creator
    CROSS JOIN LATERAL (
        SELECT translation::uuid AS reviewer_id
        FROM translate(qt.questions_reviewed_by, p_locale)
    ) tr_reviewer
    CROSS JOIN LATERAL (
        SELECT translation AS status_translation
        FROM translate(qt.approval_status, p_locale)
    ) tr_status
    CROSS JOIN LATERAL (
        SELECT value AS lang_ok
        FROM decontrol(qt.language_control, p_locale, p_locale)
    ) dc_lang
    CROSS JOIN LATERAL (
        SELECT value AS country_ok
        FROM decontrol(qt.country_control, p_country, p_locale)
    ) dc_country
    CROSS JOIN LATERAL (
        SELECT value AS gender_ok
        FROM decontrol(qt.gender_control, p_gender, p_locale)
    ) dc_gender
    CROSS JOIN LATERAL (
        SELECT value AS age_ok
        FROM decontrol(qt.age_control, p_age, p_locale)
    ) dc_age
 
    WHERE
        -- Index-friendly filter first — eliminates most rows before
        -- the lateral joins even execute for those rows.
        qt.topics_id       = p_topic_id
        AND qt.questions_visible = p_visible
        -- _quiz_04p: a practice question never goes into a paid game.
        AND qt.questions_bank = 'paid'
        -- _trust_02: not while paused by reports, never once pulled.
        AND qt.questions_suspended_at IS NULL
        AND qt.questions_pulled_at IS NULL
 
        -- Now filter on the pre-materialized values
        AND tr_identity.identity_translation IS NOT NULL
        AND tr_creator.creator_id  <> p_user_id
        AND tr_reviewer.reviewer_id <> p_user_id
        -- _translate_01: nor one they translated, or were shown to translate or check, in any language.
        AND NOT (qt.questions_id = ANY ((SELECT public._questions_seen(ARRAY[p_user_id], p_topic_id))::uuid[]))
        AND dc_lang.lang_ok       = true
        AND dc_country.country_ok = true
        AND dc_gender.gender_ok   = true
        AND dc_age.age_ok         = true
        AND tr_status.status_translation = p_status
 
        -- Tracker exclusion: user has not already completed this question
        AND NOT EXISTS (
            SELECT 1
            FROM question_tracker_table qtt
            JOIN pools_question_table pqt
                ON pqt.pools_question_id = qtt.pools_question_id
            WHERE pqt.questions_id                          = qt.questions_id
              AND qtt.users_id                              = p_user_id
              AND qtt.question_tracker_question_status      = p_tracker_status
        )
    LIMIT p_most;   -- _games_03: NULL is all of them
END;
$function$;

CREATE OR REPLACE FUNCTION public.count_accepted_questions(p_user_id uuid, p_topic_id uuid, p_locale text, p_country text, p_age text, p_gender text, p_status text DEFAULT 'Approval.approved'::text, p_visible boolean DEFAULT true, p_tracker_status text DEFAULT 'Question.completed'::text, p_most integer DEFAULT NULL::integer)
 RETURNS integer
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
    SELECT COUNT(*)::integer
    FROM get_accepted_questions(
        p_user_id, p_topic_id, p_locale, p_country, p_age, p_gender,
        p_status, p_visible, p_tracker_status, p_most
    );
$function$;
DO $g$ DECLARE r record; BEGIN
  FOR r IN SELECT p.oid::regprocedure AS f, p.proname FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('get_accepted_questions', 'count_accepted_questions') LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM public, anon, authenticated, service_role', r.f);
    EXECUTE (SELECT string_agg(format('GRANT EXECUTE ON FUNCTION %s TO %s', r.f, CASE WHEN g.grantee = 0 THEN 'public' ELSE quote_ident(pg_get_userbyid(g.grantee)) END), '; ') FROM _grants g WHERE g.proname = r.proname);
  END LOOP; END $g$;

CREATE OR REPLACE FUNCTION public.get_quiz_available(p_owner_id uuid, topic_id uuid, p_locale text, p_country text, p_gender text, p_age text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    min_question_count integer;
    accepted_count     integer;
BEGIN
    IF p_owner_id IS NULL OR topic_id IS NULL THEN
        RAISE EXCEPTION 'Invalid input parameters: p_owner_id and topic_id cannot be NULL';
    END IF;
 
    -- Fast-path: user already has an active/open challenge for this topic
    IF EXISTS (
        SELECT 1
        FROM pools_table p
        JOIN pools_members_table pmt
            ON pmt.pools_id = p.pools_id
        WHERE p.topics_id  = topic_id
          AND p.pools_status IN ('Pools.active', 'Pools.open')
          AND pmt.users_id = p_owner_id
    ) THEN
        RETURN false;
    END IF;
 
    -- Single aggregate instead of a row-by-row loop + array + ANY()
    SELECT MIN(challenge_question_count)
    INTO min_question_count
    FROM challenge_table;
 
    -- If no challenges exist at all, no quiz is available
    IF min_question_count IS NULL THEN
        RETURN false;
    END IF;
 
    -- Count accepted questions using the optimized helper
    accepted_count := count_accepted_questions(
        p_owner_id, topic_id, p_locale, p_country, p_age, p_gender,
        p_most => min_question_count   -- _games_03: enough is enough
    );
 
    RETURN accepted_count >= min_question_count;
END;
$function$;

-- The practice topics' names are public; what they are matched on stays inside.
CREATE FUNCTION public.find_topics(p_text text) RETURNS TABLE (topics_id uuid) LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public' AS $f$ SELECT s.topics_id FROM _find_subjects(p_text) s WHERE s.topics_id IS NOT NULL $f$;
REVOKE ALL ON FUNCTION public.find_topics(text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.find_topics(text) TO authenticated, service_role;
CREATE OR REPLACE FUNCTION public.fetch_available_quizzes(p_locale text, p_type text, p_limit_by integer, p_after_quiz_topics jsonb, p_search_key text DEFAULT NULL::text)
 RETURNS SETOF jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions', 'personal'
AS $function$
DECLARE
    p_user_id uuid;
    p_country text;
    p_gender text;
    p_age text;
    sortID    TEXT;
    direction TEXT;
BEGIN

  -- [gate] identity + demographics via public.gate_check
  SELECT users_id, country, gender, age INTO p_user_id, p_country, p_gender, p_age
    FROM public.gate_check(NULL, p_locale);
    sortID    := (p_after_quiz_topics->>'sort_id')::TEXT;
    direction := (p_after_quiz_topics->>'direction')::TEXT;

    RETURN QUERY
    WITH
    followed_creators AS (
        SELECT users_creator_id
        FROM users_followers_table
        WHERE users_id = p_user_id
    ),
    personalized_topic_ids AS (
        SELECT topics_id
        FROM personalized_table
        WHERE users_id = p_user_id
    ),

    cheap_candidates AS NOT MATERIALIZED (
        SELECT
            tt.*,
            cr.creator_id,
            t_identity.translation AS translated_identity,        -- ← moved here
            (fc.users_creator_id IS NOT NULL) AS creator_is_followed,
            (pt.topics_id IS NOT NULL)        AS topic_is_personalised
        FROM topics_table tt

        CROSS JOIN LATERAL (
            SELECT translation::uuid AS creator_id
            FROM translate(tt.topics_created_by, p_locale)
        ) cr

        CROSS JOIN LATERAL translate(tt.topics_identity, p_locale) AS t_identity  -- ← moved here

        LEFT JOIN followed_creators      fc ON fc.users_creator_id = cr.creator_id
        LEFT JOIN personalized_topic_ids pt ON pt.topics_id        = tt.topics_id

        WHERE
            (sortID IS NULL OR (
                (direction = 'oldest' AND tt.sort_updated_id::TEXT < sortID)
                OR (direction = 'latest' AND tt.sort_updated_id::TEXT > sortID)
            ))
            AND (p_type <> 'creator'      OR fc.users_creator_id IS NOT NULL)
            AND (p_type =  'creator'      OR fc.users_creator_id IS NULL)
            AND (p_type <> 'public'       OR pt.topics_id IS NULL)
            AND (p_type <> 'personalized' OR pt.topics_id IS NOT NULL)
            AND (                                                   -- ← search filter applied early
                p_search_key IS NULL
                OR t_identity.translation ILIKE '%' || p_search_key || '%'
                OR tt.topics_id IN (SELECT m.topics_id FROM public.find_topics(p_search_key) m)   -- _games_03
            )

        ORDER BY
            CASE
                WHEN direction = 'latest' THEN tt.sort_updated_id::TEXT
                ELSE NULL
            END ASC NULLS LAST,
            CASE
                WHEN direction = 'oldest' OR direction IS NULL THEN tt.sort_updated_id::TEXT
                ELSE NULL
            END DESC NULLS LAST
    ),

    enriched_candidates AS NOT MATERIALIZED (
        SELECT
            cc.*,
            t_status.translation AS status,
            d_lang.value         AS lang_value,
            d_country.value      AS country_value,
            d_gender.value       AS gender_value,
            d_age.value          AS age_value
        FROM cheap_candidates cc

        CROSS JOIN LATERAL translate(cc.approval_status,  p_locale)            AS t_status
        CROSS JOIN LATERAL decontrol(cc.language_control, p_locale,  p_locale) AS d_lang
        CROSS JOIN LATERAL decontrol(cc.country_control,  p_country, p_locale) AS d_country
        CROSS JOIN LATERAL decontrol(cc.gender_control,   p_gender,  p_locale) AS d_gender
        CROSS JOIN LATERAL decontrol(cc.age_control,      p_age,     p_locale) AS d_age
    ),

    filtered_topics AS (
        SELECT ec.*
        FROM enriched_candidates ec
        WHERE
            (SELECT * FROM get_quiz_content_check(
                ec.creator_id,
                p_user_id,
                ec.translated_identity,
                ec.lang_value,
                ec.country_value,
                ec.gender_value,
                ec.age_value,
                ec.topics_visible,
                ec.status
            )) = true
            AND (SELECT * FROM get_quiz_available(
                p_user_id, ec.topics_id, p_locale, p_country, p_gender, p_age
            )) = true

        LIMIT p_limit_by
    )

    SELECT jsonb_build_object(
        'topics_id',             ft.topics_id,
        'topics_created_at',     ft.topics_created_at,
        'topics_updated_at',     ft.topics_updated_at,
        'sort_created_id',       ft.sort_created_id,
        'sort_updated_id',       ft.sort_updated_id,
        'topics_identity',       ft.translated_identity,
        'topics_image',          ft.topics_image,
        'pools_details',         get_pool_details(p_user_id, ft.topics_id, p_locale, p_country, p_gender, p_age),
        'creator_details',       get_user_fields(ft.creator_id, ARRAY['users_id', 'users_names', 'users_username', 'users_image']),
        'creator_is_followed',   ft.creator_is_followed,
        'topic_is_personalised', ft.topic_is_personalised
    )
    FROM filtered_topics ft;
END;
$function$;
NOTIFY pgrst, 'reload schema';
COMMIT;
