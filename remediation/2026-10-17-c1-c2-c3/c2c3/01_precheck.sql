-- =====================================================================================
-- READ-ONLY precheck for 02_migration.sql. Catalog reads only, so it runs as ax_readonly
-- (00_readonly_role.sql). Run it right before applying 02 and KEEP THE OUTPUT: it is the exact
-- before-state that 03_rollback.sql restores. If anything here differs from the "expect" notes,
-- stop and send it for review; 02's own pre-assertions will refuse most of these cases anyway.
-- =====================================================================================

-- 1. The four functions. Expect: one row each, security_definer = false,
--    config = {"search_path=public, extensions, personal"}, and for update_user_payment
--    body_md5 = 6542831f49169fa5270f6f9eb0a7c450 (the reviewed body).
SELECT p.oid::regprocedure AS function,
       p.prosecdef         AS security_definer,
       pg_get_userbyid(p.proowner) AS owner,
       p.proconfig         AS config,
       p.proacl::text      AS acl,
       md5(p.prosrc)       AS body_md5
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN ('create_redirect_consumer', 'fetch_redirect_links', 'consume_redirect', 'update_user_payment')
ORDER BY 1;

-- 2. The two redirect tables. Expect: rls_on true, rls_forced false, the same owner as the
--    functions above, and Supabase's default grants to anon/authenticated/service_role in acl.
SELECT c.relname, pg_get_userbyid(c.relowner) AS owner, c.relrowsecurity AS rls_on,
       c.relforcerowsecurity AS rls_forced, c.relacl::text AS acl
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public' AND c.relname IN ('redirect_consume_table', 'redirect_link_table')
ORDER BY 1;

-- 3. Their policies. Expect exactly what was read on 2026-10-17: two "Enable read access for all
--    users" (PERMISSIVE, public, true), one "Enable insert for authenticated users only", and the
--    restrictive ax_rpc_only_* trio on each table.
SELECT tablename, policyname, permissive, roles, cmd, qual, with_check
FROM pg_policies
WHERE schemaname = 'public' AND tablename IN ('redirect_consume_table', 'redirect_link_table')
ORDER BY 1, 2;

-- 4. Live call-site check inside the database: any OTHER function or view that calls the four
--    functions or touches the two tables. Expect: zero rows. Any row here must be reviewed
--    (Q37: an INVOKER caller would be stranded by the revokes).
SELECT 'function' AS kind, p.oid::regprocedure::text AS name, p.prosecdef AS security_definer
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('public', 'personal')
  AND p.proname NOT IN ('create_redirect_consumer', 'fetch_redirect_links', 'consume_redirect', 'update_user_payment')
  AND p.prosrc ~* '(create_redirect_consumer|fetch_redirect_links|consume_redirect|update_user_payment|redirect_consume_table|redirect_link_table)'
UNION ALL
SELECT 'view', c.oid::regclass::text, NULL
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('v', 'm') AND n.nspname IN ('public', 'personal')
  AND pg_get_viewdef(c.oid) ~* '(redirect_consume_table|redirect_link_table)'
UNION ALL
SELECT 'trigger', t.tgname || ' on ' || t.tgrelid::regclass::text, NULL
FROM pg_trigger t
WHERE NOT t.tgisinternal AND t.tgrelid IN ('public.redirect_consume_table'::regclass, 'public.redirect_link_table'::regclass);

-- 5. Scheduled jobs that might call update_user_payment directly (pg_cron). Expect: zero rows,
--    or an error if pg_cron isn't installed (fine; then there are none).
SELECT jobid, jobname, schedule FROM cron.job WHERE command ~* 'update_user_payment|consume_redirect';

-- 6. Effective privileges today (expect all true; 02 turns the client ones false).
SELECT has_table_privilege('anon', 'public.redirect_consume_table', 'SELECT')            AS anon_reads_consume,
       has_table_privilege('anon', 'public.redirect_link_table', 'SELECT')               AS anon_reads_links,
       has_function_privilege('authenticated',
         'public.update_user_payment(text,numeric,text,text,text,text,text,numeric)', 'EXECUTE') AS authenticated_runs_uup,
       has_function_privilege('anon', 'public.consume_redirect(uuid)', 'EXECUTE')         AS anon_runs_consume;
