-- =====================================================================================
-- READ-ONLY precheck for 02_migration.sql (earned roles). SELECT statements only.
-- Run in the SQL editor right before 02 and KEEP THE OUTPUT. If anything differs from the
-- "expect" notes, stop and send it for review; 02's pre-assertions refuse most of these cases.
-- (ax_readonly cannot read application tables, so sections 3-7 need the SQL editor.)
-- =====================================================================================

-- 1. The three functions 02 replaces. Expect one row each, with these body md5s (the reviewed
--    mirror in supabase-export):
--      check_role_verification(uuid,uuid)  42b59c5b657043054378ac8c37b21a9d
--      fetch_roles(text)                   7a21a24cecac5f275df1383438cd75a3
--      fetch_user_activation_status(uuid)  113ad60c7e61f4d5be464632dc9c4512
--    Keep the acl column: CREATE OR REPLACE keeps grants, so it should read the same after 02.
SELECT p.oid::regprocedure AS function, p.prosecdef AS security_definer,
       pg_get_userbyid(p.proowner) AS owner, p.proconfig AS config, p.proacl::text AS acl,
       md5(p.prosrc) AS body_md5
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('check_role_verification', 'fetch_roles', 'fetch_user_activation_status')
ORDER BY 1;

-- 2. What 02 relies on, and names it will create. Expect: gate_check and translate present;
--    every new_* column NULL (nothing of that name exists yet).
SELECT to_regprocedure('public.gate_check(text,text,uuid,text,inet)') AS gate_check,
       to_regprocedure('public.translate(jsonb,text,text[])')         AS translate,
       to_regclass('public.role_requirements')                         AS new_role_requirements,
       to_regclass('public.role_grants')                               AS new_role_grants,
       to_regclass('public.role_requests')                             AS new_role_requests,
       to_regclass('public._earned_roles_migration')                   AS new_state_table,
       (SELECT string_agg(proname, ', ') FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public' AND proname IN ('role_metrics', 'role_rules_status', 'role_rules_met',
           'is_academix_staff', 'fetch_role_ladder_public', 'get_role_ladder', 'claim_role',
           'decide_role_request', 'staff_grant_role', 'role_grants_append_only')) AS new_function_names;

-- 3. The roles. Expect the ladder in ACADEMIX_PLAN Part II section 1, including Roles.translator,
--    and roles_id as the primary key (02 adds foreign keys to it).
SELECT roles_checker, roles_level, roles_is_public, roles_buy_in, roles_is_personal_entry
FROM public.roles_table ORDER BY roles_level;
SELECT conname, contype FROM pg_constraint
WHERE conrelid = 'public.roles_table'::regclass AND contype IN ('p', 'u');

-- 4. The buy-in switch. Expect one row, features_active true (02 sets it false and saves this
--    value for the rollback).
SELECT features_checker, features_active FROM public.features_table WHERE features_checker = 'Features.buy_in';

-- 5. Accounts by role and active flag (counts only). All dummy data, per the owner (2026-12-15).
SELECT rt.roles_checker, ut.users_active, count(*) AS accounts,
       count(*) FILTER (WHERE ut.transaction_id IS NOT NULL) AS with_buy_in_transaction
FROM public.users_table ut JOIN public.roles_table rt ON rt.roles_id = ut.roles_id
GROUP BY 1, 2 ORDER BY 1, 2;

-- 6. The values role_metrics counts. Expect Question.completed / Question.failed (plus any
--    still-ungraded status), and approval values of the Approval.* form.
SELECT question_tracker_question_status, count(*) FROM public.question_tracker_table GROUP BY 1 ORDER BY 1;
SELECT (SELECT je.value FROM jsonb_each_text(q.approval_status) je LIMIT 1) AS first_approval_value, count(*)
FROM public.questions_table q GROUP BY 1 ORDER BY 1;

-- 7. Other database code that calls the replaced functions. Expect assert_can_contribute,
--    fetch_user_activation_role and get_user_record (all keep working unchanged). Review any
--    other row.
SELECT p.oid::regprocedure AS caller
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname NOT IN ('check_role_verification', 'fetch_roles', 'fetch_user_activation_status')
  AND (p.prosrc ILIKE '%fetch_user_activation_status%' OR p.prosrc ILIKE '%check_role_verification%'
       OR p.prosrc ILIKE '%fetch_roles%')
ORDER BY 1;
