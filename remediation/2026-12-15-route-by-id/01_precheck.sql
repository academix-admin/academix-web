-- =====================================================================================
-- READ-ONLY precheck for 02_migration.sql (route by id). SELECT statements only.
-- Run in the SQL editor right before 02 and keep the output. If anything differs from the
-- "expect" notes, stop and send it for review.
-- =====================================================================================

-- 1. The three lists the new functions copy their checks and row shape from. Expect one row each
--    with these body md5s (the supabase-export mirror the functions were written from). A
--    different md5 means a list changed since; the new function must be re-checked against it.
--      fetch_available_quizzes  4dfa9683f5116e7ca6c996a38a0e9903
--      fetch_categories         999c06512fe60947361d95e77ce9bfbb
--      fetch_topics             a33242d9341d6152f21172bc4e6731db
SELECT p.oid::regprocedure AS function, md5(p.prosrc) AS body_md5, p.prosecdef AS security_definer
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('fetch_categories', 'fetch_topics', 'fetch_available_quizzes')
ORDER BY 1;

-- 2. The helpers the new functions call (expect every column filled in) and the names they
--    create (expect new_function_names NULL).
SELECT to_regprocedure('public.gate_check(text,text,uuid,text,inet)')                AS gate_check,
       to_regprocedure('public.translate(jsonb,text,text[])')                         AS translate,
       to_regprocedure('public.decontrol(jsonb,text,text,text[],boolean)')            AS decontrol,
       to_regprocedure('public.build_control(jsonb,text,text[],boolean)')             AS build_control,
       to_regprocedure('public.get_user_fields(uuid,text[],text,text[],text[])')      AS get_user_fields,
       to_regprocedure('public.fetch_general_content_check(uuid,uuid,text,uuid,boolean,boolean,boolean,boolean,boolean,text)') AS general_check,
       to_regprocedure('public.get_quiz_content_check(uuid,uuid,text,boolean,boolean,boolean,boolean,boolean,text)')          AS quiz_check,
       to_regprocedure('public.get_quiz_available(uuid,uuid,text,text,text,text)')    AS quiz_available,
       to_regprocedure('public.get_pool_details(uuid,uuid,text,text,text,text)')      AS pool_details,
       (SELECT string_agg(proname, ', ') FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public'
           AND proname IN ('get_category_by_id', 'get_topic_by_id', 'get_quiz_topic_by_id')) AS new_function_names;

-- 3. topic_settings_table rows per category and per topic. The functions take the most recently
--    updated one if there are several (the lists would show the record twice). Expect max 1.
SELECT 'category' AS kind, max(c) AS max_settings_rows
FROM (SELECT count(*) c FROM public.topic_settings_table WHERE topic_category_id IS NOT NULL GROUP BY topic_category_id) x
UNION ALL
SELECT 'topic', max(c)
FROM (SELECT count(*) c FROM public.topic_settings_table WHERE topics_id IS NOT NULL GROUP BY topics_id) y;

-- 4. How much data the tests in 04 can use (counts only).
SELECT (SELECT count(*) FROM public.topic_category_table) AS categories,
       (SELECT count(*) FROM public.topics_table)         AS topics,
       (SELECT count(*) FROM public.pools_members_table)  AS pool_memberships;
